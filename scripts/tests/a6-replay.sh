#!/usr/bin/env bash
# A6 replay gate: deterministic match, first-divergence diff, skip policy and
# evidence integrity failures through `rhetsim-test run --replay`.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${A6_INSTANCE:-riscv-virt}"
while [ $# -gt 0 ]; do
    case "$1" in
        --instance) INSTANCE="$2"; shift 2 ;;
        --instance=*) INSTANCE="${1#*=}"; shift ;;
        --help|-h)
            echo "usage: $0 [--instance NAME]"
            exit 0
            ;;
        *) die "unknown argument: $1" ;;
    esac
done

validate_instance_name "$INSTANCE"
ws="$(instance_workspace "$INSTANCE")"
require_dir "$ws"
if [ -e "$ws/src/rhetsim/.git" ]; then
    src="$ws/src/rhetsim"
else
    src="${RHETSIM_SRC:-$REPOS_DIR/rhetsim}"
fi
require_dir "$src"
require_file "$src/Cargo.toml"
require_cmd python3
require_cmd cargo
export CARGO_TARGET_DIR="${RHETSIM_A6_CARGO_TARGET:-$src/target}"
cli_bin="${RHETSIM_CLI:-${RHETSIM_CLI_BIN:-$CARGO_TARGET_DIR/debug/rhetsim}}"
test_bin="${RHETSIM_TEST:-${RHETSIM_TEST_BIN:-$CARGO_TARGET_DIR/debug/rhetsim-test}}"
if [ ! -x "$cli_bin" ] || [ ! -x "$test_bin" ]; then
    if [ "${RHETSIM_A6_NO_BUILD:-0}" = "1" ]; then
        die "missing rhetsim CLI binaries ($cli_bin, $test_bin)"
    fi
    log "building rhetsim and rhetsim-test for the A6 replay gate"
    cargo build --manifest-path "$src/Cargo.toml" -p rhetsim-cli --bins
    cargo build --manifest-path "$src/Cargo.toml" -p rhetsim-test --bin rhetsim-test
fi
require_file "$cli_bin"
require_file "$test_bin"

report_dir="$ws/logs/a6-replay"
rm -rf "$report_dir"
mkdir -p "$report_dir"

cat > "$report_dir/scenario.toml" <<'EOF'
name = "a6-replay"

[[units]]
id = "dram0"
kind = "rhetsim-mem-dram"

[units.config]
base = 2147483648
size = 1048576

[[units]]
id = "npu0"
kind = "rhetsim-npu-selfdef"

[units.config]
base = 268435456
EOF

sed 's/name = "a6-replay"/name = "a6-replay-other"/' \
    "$report_dir/scenario.toml" > "$report_dir/other.toml"

baseline_dir="$report_dir/baseline"
printf 'shutdown\n' | "$cli_bin" run "$report_dir/scenario.toml" \
    --monitor stdio --monitor-json --run-dir "$baseline_dir" \
    --seed 7 --checker warn --quantum 100 \
    > "$report_dir/baseline.stdout" 2> "$report_dir/baseline.stderr" \
    || die "baseline session failed; see $report_dir/baseline.stderr"

python3 "$ROOT/scripts/lib/check_a6_bundle.py" "$baseline_dir" \
    --expect complete --manifest a6-replay

python3 - "$baseline_dir" "$report_dir" <<'PY'
import hashlib
import json
import pathlib
import sys

baseline = pathlib.Path(sys.argv[1])
report_dir = pathlib.Path(sys.argv[2])


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def sha256_prefixed(data):
    return "sha256:" + hashlib.sha256(data).hexdigest()


def rehash_evidence(document):
    body = {
        key: value
        for key, value in document.items()
        if key not in ("digest", "digest_alg", "observed")
    }
    document["digest"] = sha256_prefixed(canonical(body).encode("utf-8"))


def write_evidence(path, document):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(document, indent=2, sort_keys=True) + "\n", encoding="utf-8")


evidence = json.loads((baseline / "evidence.json").read_text(encoding="utf-8"))
timeline_lines = (baseline / "timeline.jsonl").read_text(encoding="utf-8").splitlines()
header = json.loads(timeline_lines[0])
events = [json.loads(line) for line in timeline_lines[1:] if line.strip()]

# Split evidence: change one canonical event detail, keep all digests valid so
# replay reaches the canonical timeline comparison and reports the first diff.
split_events = [dict(event) for event in events]
target = next(
    (event for event in split_events if event.get("kind") == "session.start"),
    split_events[0],
)
target["detail"] = target["detail"] + " (split)"
canonical_events = [event for event in split_events if not event.get("observed", False)]
canonical_events.sort(key=lambda event: (event.get("step", 0), event.get("seq", event["id"])))
material = f"seed={header['seed']}\n"
for event in canonical_events:
    material += canonical(event) + "\n"
timeline_digest = sha256_prefixed(material.encode("utf-8"))
header["canonical_digest"] = timeline_digest
timeline_bytes = (
    "\n".join([canonical(header), *(canonical(event) for event in split_events)]) + "\n"
).encode("utf-8")
split_dir = report_dir / "split"
split_dir.mkdir(parents=True, exist_ok=True)
for name in ("checker.json", "metrics.json", "report.md"):
    (split_dir / name).write_bytes((baseline / name).read_bytes())
logs_src = baseline / "logs"
if logs_src.is_dir():
    import shutil
    shutil.copytree(logs_src, split_dir / "logs", dirs_exist_ok=True)
(split_dir / "timeline.jsonl").write_bytes(timeline_bytes)
split_evidence = json.loads(json.dumps(evidence))
split_evidence["timeline"]["digest"] = timeline_digest
timeline_canonical_bytes = material.encode("utf-8")
for artifact in split_evidence["artifacts"]:
    if artifact["path"] == "timeline.jsonl":
        artifact["bytes"] = len(timeline_canonical_bytes)
        artifact["sha256"] = sha256_prefixed(timeline_canonical_bytes)
for artifact in split_evidence.get("observed", {}).get("artifacts", []):
    if artifact["path"] == "timeline.jsonl":
        artifact["bytes"] = len(timeline_bytes)
        artifact["sha256"] = sha256_prefixed(timeline_bytes)
rehash_evidence(split_evidence)
write_evidence(split_dir / "evidence.json", split_evidence)

# Partial evidence (complete=false) and non-replayable evidence.
partial = json.loads(json.dumps(evidence))
partial["complete"] = False
partial["session"]["exit_status"] = "partial"
rehash_evidence(partial)
write_evidence(report_dir / "partial" / "evidence.json", partial)

non_replayable = json.loads(json.dumps(evidence))
non_replayable["replayable"] = False
rehash_evidence(non_replayable)
write_evidence(report_dir / "non-replayable" / "evidence.json", non_replayable)

# Tampered evidence keeps the recorded digest.
tampered = json.loads(json.dumps(evidence))
tampered["manifest"]["name"] = "tampered"
write_evidence(report_dir / "tampered" / "evidence.json", tampered)

print(f"a6-replay: prepared split evidence (timeline {timeline_digest})")
PY

run_replay() {
    local name="$1" evidence="$2"
    shift 2
    set +e
    "$test_bin" run "$report_dir/scenario.toml" --replay "$evidence" \
        --report-json "$report_dir/$name.json" \
        --report-md "$report_dir/$name.md" "$@" \
        > "$report_dir/$name.stdout" 2> "$report_dir/$name.stderr"
    local rc=$?
    set -e
    printf '%s\n' "$rc" > "$report_dir/$name.rc"
}

# 1. Deterministic match.
run_replay match "$baseline_dir/evidence.json"
[ "$(cat "$report_dir/match.rc")" -eq 0 ] || {
    cat "$report_dir/match.stderr" >&2
    die "replay match failed (exit $(cat "$report_dir/match.rc"))"
}
grep -q "replay: matched" "$report_dir/match.stdout" \
    || die "replay match did not report matched"
python3 "$ROOT/scripts/lib/check_a6_replay.py" "$report_dir/match.json" \
    --expect matched --md "$report_dir/match.md"

# 2. Canonical timeline first divergence.
run_replay split "$report_dir/split/evidence.json"
[ "$(cat "$report_dir/split.rc")" -eq 1 ] || {
    cat "$report_dir/split.stderr" >&2
    die "split replay expected exit 1, got $(cat "$report_dir/split.rc")"
}
grep -q "replay: mismatch" "$report_dir/split.stdout" \
    || die "split replay did not report mismatch"
grep -q "field 'detail' differs" "$report_dir/split.stderr" \
    || die "split replay stderr missing first-divergence detail"
python3 "$ROOT/scripts/lib/check_a6_replay.py" "$report_dir/split.json" \
    --expect mismatch --divergence-kind timeline_event --field detail \
    --md "$report_dir/split.md"

# 3. Manifest input mismatch (validated before rerunning the platform).
set +e
"$test_bin" run "$report_dir/other.toml" --replay "$baseline_dir/evidence.json" \
    --report-json "$report_dir/manifest_mismatch.json" \
    --report-md "$report_dir/manifest_mismatch.md" \
    > "$report_dir/manifest_mismatch.stdout" 2> "$report_dir/manifest_mismatch.stderr"
rc=$?
set -e
printf '%s\n' "$rc" > "$report_dir/manifest_mismatch.rc"
[ "$rc" -eq 1 ] || {
    cat "$report_dir/manifest_mismatch.stderr" >&2
    die "manifest mismatch expected exit 1, got $rc"
}
grep -q "manifest_digest" "$report_dir/manifest_mismatch.stderr" \
    || die "manifest mismatch stderr missing manifest_digest"
python3 "$ROOT/scripts/lib/check_a6_replay.py" "$report_dir/manifest_mismatch.json" \
    --expect mismatch --divergence-kind replay_input --field manifest_digest \
    --md "$report_dir/manifest_mismatch.md"

# 4. Partial evidence is skipped (exit 3).
run_replay partial "$report_dir/partial/evidence.json"
[ "$(cat "$report_dir/partial.rc")" -eq 3 ] || {
    cat "$report_dir/partial.stderr" >&2
    die "partial replay expected exit 3, got $(cat "$report_dir/partial.rc")"
}
grep -q "complete=false" "$report_dir/partial.stderr" \
    || die "partial replay stderr missing complete=false"
python3 "$ROOT/scripts/lib/check_a6_replay.py" "$report_dir/partial.json" \
    --expect skipped --reason-contains complete=false --md "$report_dir/partial.md"

# 5. Non-replayable evidence is skipped (exit 3).
run_replay non_replayable "$report_dir/non-replayable/evidence.json"
[ "$(cat "$report_dir/non_replayable.rc")" -eq 3 ] || {
    cat "$report_dir/non_replayable.stderr" >&2
    die "non-replayable replay expected exit 3, got $(cat "$report_dir/non_replayable.rc")"
}
grep -q "replayable=false" "$report_dir/non_replayable.stderr" \
    || die "non-replayable replay stderr missing replayable=false"
python3 "$ROOT/scripts/lib/check_a6_replay.py" "$report_dir/non_replayable.json" \
    --expect skipped --reason-contains replayable=false --md "$report_dir/non_replayable.md"

# 6. Tampered evidence is rejected with an integrity error (exit 1).
run_replay tampered "$report_dir/tampered/evidence.json"
[ "$(cat "$report_dir/tampered.rc")" -eq 1 ] || {
    cat "$report_dir/tampered.stderr" >&2
    die "tampered replay expected exit 1, got $(cat "$report_dir/tampered.rc")"
}
grep -q "evidence canonical digest mismatch" "$report_dir/tampered.stderr" \
    || die "tampered replay stderr missing integrity error"

log "A6 replay gate passed (match, timeline diff, input diff, skip, integrity)"
