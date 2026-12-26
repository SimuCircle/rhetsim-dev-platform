#!/usr/bin/env python3
"""Validate an A6 evidence bundle (schema v1).

Checks canonical SHA-256 digests for evidence.json, timeline.jsonl,
metrics.json, checker.json, artifact hashes, complete/replayable flags and the
consistency of the embedded summaries. Used by the A6 evidence/replay/
multi-instance gates and a6-closeout.

Usage:
  check_a6_bundle.py <run-dir> [--expect complete|partial|non-replayable]
                                [--manifest NAME]
"""
import argparse
import hashlib
import json
import pathlib
import re
import sys


def fail(message):
    print(f"a6-bundle: {message}", file=sys.stderr)
    raise SystemExit(1)


def check(condition, message):
    if not condition:
        fail(message)


def canonical_json(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def sha256_prefixed(data):
    if isinstance(data, str):
        data = data.encode("utf-8")
    return "sha256:" + hashlib.sha256(data).hexdigest()


def check_sha(value, label):
    check(
        isinstance(value, str) and re.fullmatch(r"sha256:[0-9a-f]{64}", value),
        f"{label} is not a sha256 digest: {value!r}",
    )


def evidence_digest(document):
    body = {
        key: value
        for key, value in document.items()
        if key not in ("digest", "digest_alg", "observed")
    }
    return sha256_prefixed(canonical_json(body))


def canonical_timeline(seed, events):
    material = f"seed={seed}\n"
    for event in sorted(events, key=lambda item: (item["step"], item["seq"])):
        material += canonical_json(event) + "\n"
    return material


def parse_timeline_event(value):
    check(isinstance(value, dict), "timeline event is not an object")
    event_id = value.get("id")
    check(isinstance(event_id, int), f"timeline event missing numeric id: {value!r}")
    seq = value.get("seq", event_id)
    check(isinstance(seq, int), "timeline event seq is not numeric")
    step = value.get("step", 0)
    check(isinstance(step, int), "timeline event step is not numeric")
    time_ns = value.get("time_ns", 0)
    check(isinstance(time_ns, int), "timeline event time_ns is not numeric")
    domain_time_ns = value.get("domain_time_ns", time_ns)
    check(isinstance(domain_time_ns, int), "timeline event domain_time_ns is not numeric")
    cause = value.get("cause")
    if cause is None:
        cause = value.get("parent_id")
    check(cause is None or isinstance(cause, int), "timeline event cause is invalid")
    correlation_id = value.get("correlation_id")
    check(correlation_id is None or isinstance(correlation_id, str), "bad correlation_id")
    domain = value.get("domain", "")
    kind = value.get("kind", "")
    detail = value.get("detail", "")
    check(isinstance(domain, str), "timeline event domain is not a string")
    check(isinstance(kind, str), "timeline event kind is not a string")
    check(isinstance(detail, str), "timeline event detail is not a string")
    observed = value.get("observed", False)
    check(isinstance(observed, bool), "timeline event observed flag is not bool")
    # Mirrors ReplayEvent::to_value in rhetsim-control.
    return {
        "cause": cause,
        "correlation_id": correlation_id,
        "detail": detail,
        "domain": domain,
        "domain_time_ns": domain_time_ns,
        "id": event_id,
        "kind": kind,
        "observed": observed,
        "parent_id": cause,
        "seq": seq,
        "step": step,
        "time_ns": time_ns,
    }


def canonical_metrics_projection(document):
    units = document.get("units")
    check(isinstance(units, list), "metrics.json units is not a list")
    projected_units = []
    for unit in units:
        check(isinstance(unit, dict), "metrics unit is not an object")
        projected = dict(unit)
        samples = unit.get("samples", [])
        check(isinstance(samples, list), "metrics unit samples is not a list")
        projected["samples"] = [
            sample
            for sample in samples
            if not (isinstance(sample, dict) and sample.get("canonical") is False)
        ]
        projected_units.append(projected)
    aggregate = document.get("aggregate")
    check(isinstance(aggregate, list), "metrics.json aggregate is not a list")
    projected_aggregate = [
        entry
        for entry in aggregate
        if not (isinstance(entry, dict) and entry.get("canonical") is False)
    ]
    return {
        "schema_version": document.get("schema_version"),
        "units": projected_units,
        "aggregate": projected_aggregate,
    }


def verify_bundle(run_dir, expect, manifest_name):
    evidence_path = run_dir / "evidence.json"
    check(evidence_path.is_file(), f"missing {evidence_path}")
    document = json.loads(evidence_path.read_text(encoding="utf-8"))
    check(isinstance(document, dict), "evidence.json is not an object")
    check(document.get("schema_version") == 1, "evidence schema_version is not 1")
    check(document.get("digest_alg") == "sha256", "evidence digest_alg is not sha256")
    check_sha(document.get("digest"), "evidence digest")
    computed = evidence_digest(document)
    check(
        computed == document.get("digest"),
        f"evidence canonical digest mismatch: recorded {document.get('digest')}, computed {computed}",
    )

    complete = document.get("complete")
    replayable = document.get("replayable")
    check(isinstance(complete, bool), "evidence complete is not bool")
    check(isinstance(replayable, bool), "evidence replayable is not bool")
    if expect == "complete":
        check(complete is True, "evidence complete must be true")
        check(replayable is True, "evidence replayable must be true")
    elif expect == "partial":
        check(complete is False, "partial evidence must have complete=false")
    elif expect == "non-replayable":
        check(complete is True, "non-replayable evidence should still be complete")
        check(replayable is False, "evidence replayable must be false")

    manifest = document.get("manifest")
    check(isinstance(manifest, dict), "evidence manifest is missing")
    check(isinstance(manifest.get("name"), str) and manifest["name"], "manifest name is empty")
    if manifest_name is not None:
        check(
            manifest["name"] == manifest_name,
            f"manifest name {manifest['name']!r} != expected {manifest_name!r}",
        )
    if manifest.get("digest") is not None:
        check_sha(manifest["digest"], "manifest digest")

    replay = document.get("replay")
    check(isinstance(replay, dict), "evidence replay metadata is missing")
    check(isinstance(replay.get("seed"), int), "replay seed is not an integer")
    check(replay.get("backend") == "platform", f"unexpected replay backend {replay.get('backend')!r}")
    check(isinstance(replay.get("component_pins"), dict), "component_pins is not an object")
    check(isinstance(replay.get("env"), dict), "env is not an object")
    mode = replay.get("checker_mode")
    check(mode is None or mode in ("off", "warn", "fail"), f"invalid checker mode {mode!r}")

    session = document.get("session")
    check(isinstance(session, dict), "evidence session is missing")
    check(isinstance(session.get("steps"), int), "session steps is not an integer")
    check(isinstance(session.get("command_count"), int), "session command_count is not int")
    check(isinstance(session.get("event_count"), int), "session event_count is not int")
    check(isinstance(session.get("exit_code"), int), "session exit_code is not int")
    if expect != "partial":
        check(session.get("exit_status") == "ok", "complete evidence must exit ok")
        check(session.get("exit_code") == 0, "complete evidence must have exit_code 0")
        check(session.get("state") == "destroyed", "complete evidence state must be destroyed")

    observed = document.get("observed")
    check(isinstance(observed, dict), "evidence observed block is missing")
    check(isinstance(observed.get("host"), dict), "observed.host is missing")
    check(isinstance(observed.get("started_at_unix_ns"), int), "observed start time is missing")
    check(isinstance(observed.get("ended_at_unix_ns"), int), "observed end time is missing")
    check(isinstance(observed.get("elapsed_host_ns"), int), "observed elapsed time is missing")
    observed_artifacts = {}
    for entry in observed.get("artifacts", []):
        check(isinstance(entry, dict), "observed artifact is not an object")
        path = entry.get("path")
        check(isinstance(path, str) and path, "observed artifact path is invalid")
        check(not path.startswith("/"), f"observed artifact path is absolute: {path}")
        check(".." not in pathlib.PurePosixPath(path).parts,
              f"observed artifact path escapes run dir: {path}")
        check(path not in observed_artifacts, f"duplicate observed artifact {path}")
        check(isinstance(entry.get("bytes"), int) and entry["bytes"] >= 0,
              f"observed artifact bytes is not int: {path}")
        check_sha(entry.get("sha256"), f"observed artifact {path}")
        observed_artifacts[path] = entry

    # --- artifacts and on-disk files -------------------------------------
    artifacts = document.get("artifacts")
    check(isinstance(artifacts, list) and artifacts, "evidence artifacts list is empty")
    artifact_by_path = {}
    paths = []
    for entry in artifacts:
        check(isinstance(entry, dict), "artifact record is not an object")
        path = entry.get("path")
        check(isinstance(path, str) and path, "artifact path is invalid")
        check(not path.startswith("/"), f"artifact path is absolute: {path}")
        check(".." not in pathlib.PurePosixPath(path).parts, f"artifact path escapes run dir: {path}")
        check(path not in artifact_by_path, f"duplicate artifact {path}")
        check(isinstance(entry.get("bytes"), int) and entry["bytes"] >= 0, f"bad artifact bytes for {path}")
        check_sha(entry.get("sha256"), f"artifact {path}")
        artifact_by_path[path] = entry
        paths.append(path)
    check(paths == sorted(paths), "artifact records are not sorted by path")
    for required in ("checker.json", "metrics.json", "timeline.jsonl", "report.md"):
        check(required in artifact_by_path, f"evidence bundle missing artifact {required}")

    # Observed-only artifacts (for example logs/console.log) are recorded in
    # evidence.observed.artifacts rather than the canonical artifacts list;
    # verify their bytes/hashes and include them in the on-disk file set.
    observed_only = {
        path: entry for path, entry in observed_artifacts.items()
        if path not in artifact_by_path
    }
    for path, entry in sorted(observed_only.items()):
        actual_path = run_dir / path
        check(actual_path.is_file(), f"observed artifact missing on disk: {path}")
        actual = actual_path.read_bytes()
        check(
            entry["bytes"] == len(actual)
            and entry["sha256"] == sha256_prefixed(actual),
            f"observed artifact hash mismatch for {path}",
        )

    actual_files = []
    for path in sorted(run_dir.rglob("*")):
        if not path.is_file():
            continue
        relative = path.relative_to(run_dir).as_posix()
        if relative == "evidence.json" or relative.endswith(".tmp"):
            continue
        actual_files.append(relative)
    expected_files = sorted(set(artifact_by_path) | set(observed_artifacts))
    check(
        expected_files == actual_files,
        f"artifact list does not match run directory files: artifacts={expected_files} files={actual_files}",
    )

    # Timeline first, so the mixed-artifact canonical projection is available.
    timeline_path = run_dir / artifact_by_path["timeline.jsonl"].get("path", "timeline.jsonl")
    timeline_text = timeline_path.read_text(encoding="utf-8")
    lines = [line for line in timeline_text.splitlines() if line.strip()]
    check(lines, "timeline.jsonl is empty")
    header = json.loads(lines[0])
    check(isinstance(header, dict), "timeline header is not an object")
    check(header.get("timeline") == 1, "timeline header marker is not 1")
    check(header.get("schema_version") == 1, "timeline schema_version is not 1")
    check(header.get("digest_alg") == "sha256", "timeline digest_alg is not sha256")
    check(header.get("seed") == replay.get("seed"), "timeline seed does not match evidence seed")
    check_sha(header.get("canonical_digest"), "timeline canonical_digest")
    events = []
    raw_events = []
    for line in lines[1:]:
        value = json.loads(line)
        parsed = parse_timeline_event(value)
        events.append(parsed)
        raw_events.append(value)
    ordered = sorted(events, key=lambda item: (item["step"], item["seq"]))
    check(
        [(event["step"], event["seq"]) for event in events]
        == [(event["step"], event["seq"]) for event in ordered],
        "timeline events are not sorted by (step, seq)",
    )
    canonical_events = [event for event in events if not event["observed"]]
    observed_events = [event for event in events if event["observed"]]
    timeline_summary = document.get("timeline")
    check(isinstance(timeline_summary, dict), "evidence timeline summary is missing")
    check(timeline_summary.get("path") == "timeline.jsonl", "timeline summary path is not timeline.jsonl")
    check(timeline_summary.get("events") == len(events), "evidence timeline event count mismatch")
    check(timeline_summary.get("canonical") == len(canonical_events), "evidence timeline canonical count mismatch")
    check(timeline_summary.get("observed") == len(observed_events), "evidence timeline observed count mismatch")
    timeline_material = canonical_timeline(header["seed"], canonical_events)
    timeline_digest = sha256_prefixed(timeline_material)
    check(
        timeline_digest == header["canonical_digest"],
        f"timeline canonical digest mismatch: recorded {header['canonical_digest']}, computed {timeline_digest}",
    )
    check(timeline_summary.get("digest") == timeline_digest, "evidence timeline digest mismatch")
    check(
        header.get("digest_alg") == "sha256" and isinstance(header.get("digest"), str),
        "timeline header missing legacy digest",
    )
    check(
        any(event["correlation_id"] for event in canonical_events),
        "canonical timeline has no correlation_id events",
    )
    # Validate the timeline artifact hash (canonical projection when mixed).
    raw_timeline_bytes = timeline_text.encode("utf-8")
    raw_timeline_sha = sha256_prefixed(raw_timeline_bytes)
    if observed_events:
        material = f"seed={header['seed']}\n"
        for line in lines[1:]:
            value = json.loads(line)
            if value.get("observed") is True:
                continue
            material += canonical_json(value) + "\n"
        artifact_bytes = material.encode("utf-8")
        artifact_sha = sha256_prefixed(artifact_bytes)
        check(
            artifact_by_path["timeline.jsonl"]["bytes"] == len(artifact_bytes)
            and artifact_by_path["timeline.jsonl"]["sha256"] == artifact_sha,
            "timeline canonical artifact projection hash mismatch",
        )
        check("timeline.jsonl" in observed_artifacts, "mixed timeline missing observed artifact entry")
        entry = observed_artifacts["timeline.jsonl"]
        check(
            entry["bytes"] == len(raw_timeline_bytes) and entry["sha256"] == raw_timeline_sha,
            "timeline observed artifact hash mismatch",
        )
    else:
        check(
            artifact_by_path["timeline.jsonl"]["bytes"] == len(raw_timeline_bytes)
            and artifact_by_path["timeline.jsonl"]["sha256"] == raw_timeline_sha,
            "timeline artifact hash mismatch",
        )

    # --- metrics.json -----------------------------------------------------
    metrics_doc = json.loads((run_dir / "metrics.json").read_text(encoding="utf-8"))
    check(isinstance(metrics_doc, dict), "metrics.json is not an object")
    check(metrics_doc.get("schema_version") == 1, "metrics schema_version is not 1")
    check(metrics_doc.get("digest_alg") == "sha256", "metrics digest_alg is not sha256")
    check_sha(metrics_doc.get("digest"), "metrics digest")
    projection = canonical_metrics_projection(metrics_doc)
    projection_digest = sha256_prefixed(canonical_json(projection))
    check(
        metrics_doc["digest"] == projection_digest,
        f"metrics canonical digest mismatch: recorded {metrics_doc['digest']}, computed {projection_digest}",
    )
    units = metrics_doc["units"]
    unit_count = len(units)
    descriptor_count = sum(len(unit.get("descriptors", [])) for unit in units)
    canonical_samples = sum(
        1
        for unit in units
        for sample in unit.get("samples", [])
        if sample.get("canonical") is not False
    )
    observed_samples = sum(
        1
        for unit in units
        for sample in unit.get("samples", [])
        if sample.get("canonical") is False
    )
    check(metrics_doc.get("canonical_samples") == canonical_samples, "metrics canonical_samples mismatch")
    check(metrics_doc.get("observed_samples") == observed_samples, "metrics observed_samples mismatch")
    metrics_summary = document.get("metrics")
    check(isinstance(metrics_summary, dict), "evidence metrics summary is missing")
    check(metrics_summary.get("path") == "metrics.json", "metrics summary path mismatch")
    check(metrics_summary.get("digest") == projection_digest, "evidence metrics digest mismatch")
    check(metrics_summary.get("units") == unit_count, "evidence metrics unit count mismatch")
    check(metrics_summary.get("descriptors") == descriptor_count, "evidence metrics descriptor count mismatch")
    check(
        metrics_summary.get("canonical_samples") == canonical_samples,
        "evidence metrics canonical sample count mismatch",
    )
    check(
        metrics_summary.get("observed_samples") == observed_samples,
        "evidence metrics observed sample count mismatch",
    )
    metrics_bytes = (run_dir / "metrics.json").read_bytes()
    metrics_sha = sha256_prefixed(metrics_bytes)
    if observed_samples:
        canonical_text = canonical_json(projection)
        canonical_bytes = canonical_text.encode("utf-8")
        check(
            artifact_by_path["metrics.json"]["bytes"] == len(canonical_bytes)
            and artifact_by_path["metrics.json"]["sha256"] == sha256_prefixed(canonical_bytes),
            "metrics canonical artifact projection hash mismatch",
        )
        check("metrics.json" in observed_artifacts, "mixed metrics missing observed artifact entry")
    if "metrics.json" in observed_artifacts:
        entry = observed_artifacts["metrics.json"]
        check(
            entry["bytes"] == len(metrics_bytes) and entry["sha256"] == metrics_sha,
            "metrics observed artifact hash mismatch",
        )
    else:
        check(
            artifact_by_path["metrics.json"]["bytes"] == len(metrics_bytes)
            and artifact_by_path["metrics.json"]["sha256"] == metrics_sha,
            "metrics artifact hash mismatch",
        )

    # --- checker.json -----------------------------------------------------
    checker_doc = json.loads((run_dir / "checker.json").read_text(encoding="utf-8"))
    check(isinstance(checker_doc, dict), "checker.json is not an object")
    check(checker_doc.get("schema_version") == 1, "checker schema_version is not 1")
    check(checker_doc.get("digest_alg") == "sha256", "checker digest_alg is not sha256")
    check_sha(checker_doc.get("digest"), "checker digest")
    checker_body = {
        key: value for key, value in checker_doc.items() if key not in ("digest", "digest_alg")
    }
    checker_digest = sha256_prefixed(canonical_json(checker_body))
    check(
        checker_doc["digest"] == checker_digest,
        f"checker canonical digest mismatch: recorded {checker_doc['digest']}, computed {checker_digest}",
    )
    check(checker_doc.get("mode") in ("off", "warn", "fail"), "checker mode is invalid")
    check(checker_doc.get("mode") == mode, "checker mode differs from evidence replay metadata")
    check(isinstance(checker_doc.get("passed"), bool), "checker passed is not bool")
    check(isinstance(checker_doc.get("checked"), bool), "checker checked is not bool")
    violations = checker_doc.get("violations")
    check(isinstance(violations, list), "checker violations is not a list")
    summary = checker_doc.get("summary")
    check(isinstance(summary, dict), "checker summary is missing")
    check(summary.get("total") == len(violations), "checker summary total mismatch")
    checker_summary = document.get("checker")
    check(isinstance(checker_summary, dict), "evidence checker summary is missing")
    check(checker_summary.get("path") == "checker.json", "checker summary path mismatch")
    check(checker_summary.get("mode") == checker_doc["mode"], "evidence checker mode mismatch")
    check(checker_summary.get("status") == checker_doc.get("status"), "evidence checker status mismatch")
    check(checker_summary.get("passed") == checker_doc.get("passed"), "evidence checker passed mismatch")
    check(checker_summary.get("violations") == len(violations), "evidence checker violation count mismatch")
    check(checker_summary.get("summary") == summary, "evidence checker summary mismatch")
    if expect == "complete":
        check(checker_doc.get("passed") is True, "checker did not pass")
        check(checker_doc.get("status") == "passed", "checker status is not passed")
    checker_bytes = (run_dir / "checker.json").read_bytes()
    check(
        artifact_by_path["checker.json"]["bytes"] == len(checker_bytes)
        and artifact_by_path["checker.json"]["sha256"] == sha256_prefixed(checker_bytes),
        "checker artifact hash mismatch",
    )

    # --- report.md --------------------------------------------------------
    report_text = (run_dir / "report.md").read_text(encoding="utf-8")
    check(isinstance(manifest.get("name"), str) and manifest["name"] in report_text, "report missing manifest name")
    if manifest.get("digest"):
        check(manifest["digest"] in report_text, "report missing manifest digest")
    check(
        f"complete: {'true' if complete else 'false'}" in report_text,
        "report missing complete line",
    )
    check(
        f"replayable: {'true' if replayable else 'false'}" in report_text,
        "report missing replayable line",
    )
    check(f"checker: mode {checker_doc['mode']} status **{checker_doc['status']}**" in report_text,
          "report missing checker summary")
    check(timeline_digest in report_text, "report missing timeline digest")
    for path, entry in artifact_by_path.items():
        if path == "report.md":
            continue
        check(f"`{path}`" in report_text and entry["sha256"] in report_text,
              f"report missing artifact row for {path}")
    report_bytes = (run_dir / "report.md").read_bytes()
    check(
        artifact_by_path["report.md"]["bytes"] == len(report_bytes)
        and artifact_by_path["report.md"]["sha256"] == sha256_prefixed(report_bytes),
        "report.md artifact hash mismatch",
    )

    # --- remaining artifact hashes ---------------------------------------
    for path, entry in artifact_by_path.items():
        if path in ("timeline.jsonl", "metrics.json", "checker.json", "report.md"):
            continue
        actual = (run_dir / path).read_bytes()
        if path in observed_artifacts:
            observed_entry = observed_artifacts[path]
            check(
                observed_entry["bytes"] == len(actual)
                and observed_entry["sha256"] == sha256_prefixed(actual),
                f"observed artifact hash mismatch for {path}",
            )
        else:
            check(
                entry["bytes"] == len(actual) and entry["sha256"] == sha256_prefixed(actual),
                f"artifact hash mismatch for {path}",
            )

    print(
        f"a6-bundle: ok ({manifest['name']}: schema=1 complete={complete} "
        f"replayable={replayable} timeline={len(canonical_events)} canonical events, "
        f"metrics_units={unit_count}, artifacts={len(artifacts)})"
    )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("run_dir", type=pathlib.Path)
    parser.add_argument(
        "--expect",
        choices=("complete", "partial", "non-replayable"),
        default="complete",
    )
    parser.add_argument("--manifest")
    args = parser.parse_args()
    verify_bundle(args.run_dir, args.expect, args.manifest)


if __name__ == "__main__":
    main()
