#!/usr/bin/env bash
# A6 multi-instance gate: start the reference instance set, validate each
# evidence bundle, and prove duplicate component kinds stay independent.
#
# Reference instances default to riscv-virt, riscv-virt-advanced and
# canmv-k230. A missing instance workspace or platform manifest is reported as
# skipped and makes the gate partial (exit 3 unless --allow-partial). The boot
# table is stripped because these are deterministic platform monitor sessions,
# not firmware boots.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${A6_INSTANCE:-riscv-virt}"
ALLOW_PARTIAL=0
REFERENCE_INSTANCES="${A6_REFERENCE_INSTANCES:-riscv-virt riscv-virt-advanced canmv-k230}"
while [ $# -gt 0 ]; do
    case "$1" in
        --instance) INSTANCE="$2"; shift 2 ;;
        --instance=*) INSTANCE="${1#*=}"; shift ;;
        --reference-instances) REFERENCE_INSTANCES="$2"; shift 2 ;;
        --reference-instances=*) REFERENCE_INSTANCES="${1#*=}"; shift ;;
        --allow-partial) ALLOW_PARTIAL=1; shift ;;
        --help|-h)
            echo "usage: $0 [--instance NAME] [--reference-instances \"A B C\"] [--allow-partial]"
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
cli_bin="${RHETSIM_CLI:-${RHETSIM_CLI_BIN:-$CARGO_TARGET_DIR/debug/rhetsim-cli}}"
if [ ! -x "$cli_bin" ]; then
    if [ "${RHETSIM_A6_NO_BUILD:-0}" = "1" ]; then
        die "missing rhetsim-cli binary: $cli_bin"
    fi
    log "building rhetsim-cli for the A6 multi-instance gate"
    cargo build --manifest-path "$src/Cargo.toml" -p rhetsim-cli --bins
fi
require_file "$cli_bin"

report_dir="$ws/logs/a6-multi-instance"
rm -rf "$report_dir"
mkdir -p "$report_dir/sessions"

partial=0
skipped=()
sock_dir="$(mktemp -d)"
trap 'rm -rf "$sock_dir"' EXIT

for ref in $REFERENCE_INSTANCES; do
    validate_instance_name "$ref"
    ref_ws="$(instance_workspace "$ref")"
    platform="$ref_ws/bin/platform.toml"
    if [ ! -d "$ref_ws" ] || [ ! -f "$platform" ]; then
        warn "SKIP reference instance $ref: missing $platform"
        skipped+=("$ref")
        partial=1
        continue
    fi
    stripped="$report_dir/sessions/$ref.toml"
    python3 - "$platform" "$stripped" <<'PY'
import pathlib
import sys

source = pathlib.Path(sys.argv[1])
target = pathlib.Path(sys.argv[2])
lines = source.read_text(encoding="utf-8").splitlines()
kept = []
skip = False
for line in lines:
    if line.strip() == "[boot]":
        skip = True
        continue
    if skip:
        if line.startswith("["):
            skip = False
        else:
            continue
    kept.append(line)
if not kept:
    raise SystemExit(f"a6-multi-instance: {source} produced an empty platform manifest")
target.write_text("\n".join(kept).rstrip("\n") + "\n", encoding="utf-8")
PY
    run_dir="$report_dir/sessions/$ref"
    log "starting reference instance $ref (platform session)"
    "$cli_bin" run "$stripped" \
        --dev-monitor "unix:$sock_dir/$ref.sock" --run-dir "$run_dir" \
        --seed 11 --checker warn --quantum 100 --run-time 100 \
        < /dev/null > "$report_dir/sessions/$ref.stdout" 2> "$report_dir/sessions/$ref.stderr" \
        || die "reference instance $ref failed to start; see $report_dir/sessions/$ref.stderr"
    python3 "$ROOT/scripts/lib/check_a6_bundle.py" "$run_dir" \
        --expect complete --manifest "$ref"
done

# Two NPU instances plus two DRAM instances in one scenario: same-kind units
# must stay independent in realization, metrics and topology evidence.
cat > "$report_dir/multi.toml" <<'EOF'
name = "a6-multi-instance"

[[units]]
id = "dram0"
kind = "rhetsim-mem-dram"

[units.config]
base = 2147483648
size = 1048576

[[units]]
id = "dram1"
kind = "rhetsim-mem-dram"

[units.config]
base = 2148532224
size = 1048576

[[units]]
id = "npu0"
kind = "rhetsim-accel-npu"

[units.config]
base = 268435456

[[units]]
id = "npu1"
kind = "rhetsim-accel-npu"

[units.config]
base = 268439552
EOF
multi_dir="$report_dir/multi"
"$cli_bin" run "$report_dir/multi.toml" \
    --dev-monitor "unix:$sock_dir/multi.sock" --run-dir "$multi_dir" \
    --seed 11 --checker warn --quantum 100 --run-time 100 \
    < /dev/null > "$report_dir/multi.stdout" 2> "$report_dir/multi.stderr" \
    || die "multi-unit scenario failed; see $report_dir/multi.stderr"
python3 "$ROOT/scripts/lib/check_a6_bundle.py" "$multi_dir" \
    --expect complete --manifest a6-multi-instance

python3 - "$multi_dir" <<'PY'
import json
import pathlib
import sys

run_dir = pathlib.Path(sys.argv[1])
metrics = json.loads((run_dir / "metrics.json").read_text(encoding="utf-8"))
ids = [unit["id"] for unit in metrics["units"]]
if len(ids) != len(set(ids)):
    raise SystemExit(f"a6-multi-instance: duplicate unit ids in metrics: {ids}")
for required in ("npu0", "npu1"):
    if required not in ids:
        raise SystemExit(f"a6-multi-instance: metrics missing {required}: {ids}")
events = [
    json.loads(line)
    for line in (run_dir / "timeline.jsonl").read_text(encoding="utf-8").splitlines()[1:]
    if line.strip()
]
topology = [
    event
    for event in events
    if event.get("kind") == "topology.platform"
]
if not topology or "units=2" not in topology[0].get("detail", ""):
    raise SystemExit(f"a6-multi-instance: topology does not report 2 component units: {topology!r}")
print(f"a6-multi-instance: duplicate-kind units independent (metrics units={ids})")
PY

if [ "$partial" -ne 0 ]; then
    if [ "$ALLOW_PARTIAL" -eq 1 ]; then
        warn "A6 multi-instance gate is partial: skipped ${skipped[*]}"
        exit 0
    fi
    warn "A6 multi-instance gate is partial: skipped ${skipped[*]}"
    exit 3
fi
log "A6 multi-instance gate passed (references: $REFERENCE_INSTANCES; duplicate-kind scenario)"
