#!/usr/bin/env python3
"""Validate a `rhetsim-test --replay` JSON report.

Usage:
  check_a6_replay.py <report.json> --expect matched|mismatch|skipped
      [--divergence-kind KIND] [--field FIELD] [--reason-contains TEXT] [--md PATH]
"""
import argparse
import json
import pathlib
import sys


def fail(message):
    print(f"a6-replay: {message}", file=sys.stderr)
    raise SystemExit(1)


def check(condition, message):
    if not condition:
        fail(message)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("report", type=pathlib.Path)
    parser.add_argument("--expect", required=True, choices=("matched", "mismatch", "skipped"))
    parser.add_argument("--divergence-kind")
    parser.add_argument("--field")
    parser.add_argument("--reason-contains")
    parser.add_argument("--md", type=pathlib.Path)
    args = parser.parse_args()
    check(args.report.is_file(), f"missing replay report {args.report}")
    report = json.loads(args.report.read_text(encoding="utf-8"))
    check(isinstance(report, dict), "replay report is not an object")
    replay = report.get("replay")
    check(isinstance(replay, dict), "replay report has no replay object")
    if args.expect == "matched":
        check(report.get("status") == "passed", f"report status {report.get('status')!r} != passed")
        check(report.get("exit_code") == 0, "matched report exit_code != 0")
        check(replay.get("status") == "matched", f"replay status {replay.get('status')!r} != matched")
        check(replay.get("matched") is True, "matched report replay.matched != true")
        check(replay.get("digest_match") is True, "replay digest_match != true")
        check(replay.get("timeline_match") is True, "replay timeline_match != true")
        check(replay.get("first_divergence") is None, "matched replay has a first_divergence")
        expected = replay.get("expected_digest")
        actual = replay.get("actual_digest")
        check(
            isinstance(expected, str) and expected.startswith("sha256:") and expected == actual,
            f"replay digest mismatch: expected {expected!r} actual {actual!r}",
        )
        check(
            replay.get("expected_timeline_digest")
            and replay.get("expected_timeline_digest") == replay.get("actual_timeline_digest"),
            "replay timeline digest mismatch",
        )
        events = replay.get("events", {})
        check(
            events.get("expected") == events.get("actual") and events.get("expected", 0) > 0,
            f"replay event counts mismatch: {events!r}",
        )
    elif args.expect == "mismatch":
        check(report.get("status") == "failed", f"report status {report.get('status')!r} != failed")
        check(report.get("exit_code") == 1, "mismatch report exit_code != 1")
        check(replay.get("status") == "mismatch", f"replay status {replay.get('status')!r} != mismatch")
        check(replay.get("matched") is False, "mismatch report replay.matched != false")
        diff = replay.get("first_divergence")
        check(isinstance(diff, dict), "mismatch report missing first_divergence")
        check(isinstance(diff.get("message"), str) and diff["message"], "first_divergence missing message")
        if args.divergence_kind:
            check(
                diff.get("kind") == args.divergence_kind,
                f"first_divergence kind {diff.get('kind')!r} != {args.divergence_kind!r}",
            )
        if args.field:
            check(
                diff.get("field") == args.field,
                f"first_divergence field {diff.get('field')!r} != {args.field!r}",
            )
        if diff.get("kind") == "timeline_event":
            check(isinstance(diff.get("index"), int) and diff["index"] >= 0, "missing divergence index")
            check(
                diff.get("expected") != diff.get("actual"),
                "timeline divergence expected/actual values are equal",
            )
    else:
        check(report.get("status") == "skipped", f"report status {report.get('status')!r} != skipped")
        check(report.get("exit_code") == 3, "skipped report exit_code != 3")
        check(replay.get("status") == "skipped", f"replay status {replay.get('status')!r} != skipped")
        check(replay.get("matched") is False, "skipped report replay.matched != false")
        reason = replay.get("reason")
        check(isinstance(reason, str) and reason, "skipped report missing replay.reason")
        if args.reason_contains:
            check(args.reason_contains in reason, f"reason missing {args.reason_contains!r}: {reason!r}")
    if args.md is not None:
        check(args.md.is_file(), f"missing replay markdown {args.md}")
        text = args.md.read_text(encoding="utf-8")
        check("## Replay" in text, f"{args.md.name} missing Replay section")
    print(
        f"a6-replay: ok ({args.report.name}: status={report['status']} "
        f"replay={replay['status']} exit_code={report['exit_code']})"
    )


if __name__ == "__main__":
    main()
