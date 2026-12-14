#!/usr/bin/env bash
# A6 evidence gate: schema v1 bundle, SHA-256 integrity and deterministic rerun.
#
# Produces a deterministic monitor session twice, validates both evidence
# bundles (schema, canonical digests, artifacts, timeline, metrics, checker)
# and compares the canonical evidence/timeline/metrics/checker digests.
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
cli_bin="${RHETSIM_CLI:-${RHETSIM_CLI_BIN:-$CARGO_TARGET_DIR/debug/rhetsim-cli}}"
if [ ! -x "$cli_bin" ]; then
    if [ "${RHETSIM_A6_NO_BUILD:-0}" = "1" ]; then
        die "missing rhetsim-cli binary: $cli_bin"
    fi
    log "building rhetsim-cli for the A6 evidence gate"
    cargo build --manifest-path "$src/Cargo.toml" -p rhetsim-cli --bins
fi
require_file "$cli_bin"

report_dir="$ws/logs/a6-evidence"
rm -rf "$report_dir"
mkdir -p "$report_dir"

cat > "$report_dir/scenario.toml" <<'EOF'
name = "a6-evidence"

[[units]]
id = "dram0"
kind = "rhetsim-mem-dram"

[units.config]
base = 2147483648
size = 1048576

[[units]]
id = "npu0"
kind = "rhetsim-accel-npu"

[units.config]
base = 268435456
EOF

sock_dir="$(mktemp -d)"
trap 'rm -rf "$sock_dir"' EXIT
run_baseline() {
    local name="$1"
    local run_dir="$report_dir/$name"
    local sock="$sock_dir/$name.sock"
    rm -rf "$run_dir" "$sock"
    # No stdio monitor/input: the dev monitor socket plus the deterministic
    # time limit shuts the session down after exactly one quantum.
    "$cli_bin" run "$report_dir/scenario.toml" \
        --dev-monitor "unix:$sock" --run-dir "$run_dir" \
        --seed 7 --checker warn --quantum 100 --run-time 100 \
        < /dev/null > "$report_dir/$name.stdout" 2> "$report_dir/$name.stderr" \
        || die "$name session failed; see $report_dir/$name.stderr"
}

run_baseline run1
run_baseline run2

python3 "$ROOT/scripts/lib/check_a6_bundle.py" "$report_dir/run1" \
    --expect complete --manifest a6-evidence
python3 "$ROOT/scripts/lib/check_a6_bundle.py" "$report_dir/run2" \
    --expect complete --manifest a6-evidence

python3 - "$report_dir" <<'PY'
import json
import pathlib
import sys

report_dir = pathlib.Path(sys.argv[1])
run1 = json.loads((report_dir / "run1" / "evidence.json").read_text())
run2 = json.loads((report_dir / "run2" / "evidence.json").read_text())


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def body(document):
    return canonical(
        {key: value for key, value in document.items() if key not in ("digest", "digest_alg", "observed")}
    )


if body(run1) != body(run2):
    raise SystemExit("a6-evidence: deterministic rerun changed canonical evidence body")
for field in ("manifest", "replay", "session", "commands", "artifacts", "metrics", "checker", "timeline"):
    if run1.get(field) != run2.get(field):
        raise SystemExit(f"a6-evidence: deterministic rerun changed {field}")
if run1["digest"] != run2["digest"]:
    raise SystemExit("a6-evidence: deterministic rerun changed canonical evidence digest")
if run1["timeline"]["digest"] != run2["timeline"]["digest"]:
    raise SystemExit("a6-evidence: deterministic rerun changed timeline digest")
if run1["metrics"]["digest"] != run2["metrics"]["digest"]:
    raise SystemExit("a6-evidence: deterministic rerun changed metrics digest")
if run1["observed"] == run2["observed"]:
    print("a6-evidence: note: observed host timestamps matched (same nanosecond?)")
print(
    f"a6-evidence: canonical rerun matched "
    f"(evidence {run1['digest']}, timeline {run1['timeline']['digest']}, "
    f"metrics {run1['metrics']['digest']}, events {run1['timeline']['canonical']})"
)
PY

log "A6 evidence gate passed (bundles: $report_dir/run1, $report_dir/run2)"
