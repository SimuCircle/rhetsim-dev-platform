#!/usr/bin/env bash
# 5A closeout: control-plane extraction gate.
#
# Runs the code/invariant gates, the control/CLI tests, the quick/manifest
# regressions and the compatibility checks, then writes
# <instance>/logs/5a-closeout/5a-closeout.{json,md}.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${CLOSEOUT_5A_INSTANCE:-riscv-virt}"
NO_BUILD=0
ALLOW_PARTIAL=0
SOURCE_REF=""
STEP_TIMEOUT="${CLOSEOUT_5A_STEP_TIMEOUT:-3600}"
while [ $# -gt 0 ]; do
    case "$1" in
        --instance) INSTANCE="$2"; shift 2 ;;
        --instance=*) INSTANCE="${1#*=}"; shift ;;
        --no-build) NO_BUILD=1; shift ;;
        --allow-partial) ALLOW_PARTIAL=1; shift ;;
        --source-ref) SOURCE_REF="$2"; shift 2 ;;
        --source-ref=*) SOURCE_REF="${1#*=}"; shift ;;
        --step-timeout) STEP_TIMEOUT="$2"; shift 2 ;;
        --step-timeout=*) STEP_TIMEOUT="${1#*=}"; shift ;;
        --help|-h)
            echo "usage: $0 [--instance NAME] [--no-build] [--allow-partial]"
            echo "          [--source-ref REF] [--step-timeout SEC]"
            exit 0
            ;;
        *) die "unknown argument: $1" ;;
    esac
done

validate_instance_name "$INSTANCE"
ws="$(instance_workspace "$INSTANCE")"
require_dir "$ws"

src="${RHETSIM_SRC:-$ROOT/workspace/instances/riscv-virt/src/rhetsim}"
require_dir "$src"
require_file "$src/Cargo.toml"
require_cmd cargo
require_cmd python3
export RHETSIM_SRC="$src"
export CARGO_TARGET_DIR="${RHETSIM_5A_CARGO_TARGET:-$src/target}"
export RHETSIM_RISCV_SOC_FIRMWARE="${RHETSIM_RISCV_SOC_FIRMWARE:-$ROOT/software/hetero/firmware/hetero.bin}"
if [ "$NO_BUILD" -eq 1 ] && [ -x "$src/target/debug/rhetsim-cli" ]; then
    export RHETSIM_CLI="$src/target/debug/rhetsim-cli"
fi

pin_ref="$(component_ref rhetsim)"
expected_ref="${SOURCE_REF:-$pin_ref}"

report_dir="$ws/logs/5a-closeout"
rm -rf "$report_dir"
mkdir -p "$report_dir"
steps_file="$report_dir/steps.tsv"
: > "$steps_file"

rhetsim_commit="$(git -C "$src" rev-parse HEAD 2>/dev/null || true)"
platform_commit="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || true)"
platform_dirty="$(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l)"

failed=0
partial=0
run_step() {
    local name="$1"
    shift
    log "closeout $name: $*"
    local start
    start="$(date +%s)"
    set +e
    timeout "$STEP_TIMEOUT" "$@" > "$report_dir/$name.log" 2>&1
    local rc=$?
    set -e
    local seconds=$(( $(date +%s) - start ))
    local status="passed"
    if [ "$rc" -ne 0 ]; then
        status="failed"
        failed=1
    fi
    printf '%s\t%s\t%s\n' "$name" "$status" "$seconds" >> "$steps_file"
    log "closeout $name: $status (${seconds}s, log $report_dir/$name.log)"
}

record_skipped() {
    local name="$1" reason="${2:-}"
    log "closeout $name: skipped${reason:+ ($reason)}"
    printf '%s\tskipped\t0\n' "$name" >> "$steps_file"
    partial=1
}

run_step status_check "$ROOT/run.sh" status check
run_step verify_lock "$ROOT/run.sh" verify-lock
run_step source_pin bash -c '
    head="$(git -C "$1" rev-parse HEAD)"
    expected="$(git -C "$1" rev-parse "$2")"
    if [ "$head" != "$expected" ]; then
        echo "source HEAD $head does not match the expected ref $2 ($expected)"
        exit 1
    fi
    dirty="$(git -C "$1" status --porcelain)"
    if [ -n "$dirty" ]; then
        echo "source worktree is dirty:"
        printf "%s\n" "$dirty"
        exit 1
    fi
' _ "$src" "$expected_ref"

run_step fmt cargo fmt --manifest-path "$src/Cargo.toml" --all -- --check
run_step clippy cargo clippy --manifest-path "$src/Cargo.toml" \
    -p rhetsim-core -p rhetsim-component -p rhetsim-manifest \
    -p rhetsim-runtime -p rhetsim-control -p rhetsim-cli \
    --all-targets --no-deps -- -D warnings
run_step invariants python3 "$ROOT/scripts/lib/check_5a_invariants.py" "$src"
run_step workspace_tests "$ROOT/run.sh" test sim --instance "$INSTANCE"
run_step control_tests cargo test --manifest-path "$src/Cargo.toml" -p rhetsim-control
run_step cli_tests cargo test --manifest-path "$src/Cargo.toml" -p rhetsim-cli
run_step topology_test cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-control quick_topology_matches_reference_machines
run_step cli_integration cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test cli-domains --test cli-x86_kvm

if [ "$NO_BUILD" -eq 1 ]; then
    record_skipped build_riscv "--no-build"
else
    run_step build_riscv "$ROOT/run.sh" build "$INSTANCE"
fi

run_step boot "$ROOT/run.sh" test boot "$INSTANCE"
run_step boot_matrix "$ROOT/run.sh" test boot-matrix "$INSTANCE" --no-shell
if [ -x "$ws/bin/rhetsim-cli" ]; then
    run_step x86_smoke "$ROOT/run.sh" test x86 --sim "$ws/bin/rhetsim-cli"
else
    record_skipped x86_smoke "missing $ws/bin/rhetsim-cli"
fi
if [ "$NO_BUILD" -eq 1 ]; then
    run_step a5_compat "$ROOT/run.sh" test a5-closeout "$INSTANCE" \
        --no-build --allow-partial --source-ref "$expected_ref"
else
    run_step a5_compat "$ROOT/run.sh" test a5-closeout "$INSTANCE" \
        --source-ref "$expected_ref"
fi

python3 - "$report_dir" "$INSTANCE" "$rhetsim_commit" "$platform_commit" \
    "$platform_dirty" "$failed" "$partial" <<'PY'
import json
import sys

(report_dir, instance, rhetsim_commit, platform_commit, platform_dirty,
 failed, partial) = sys.argv[1:8]
steps = []
with open(f"{report_dir}/steps.tsv") as handle:
    for line in handle:
        name, status, seconds = line.rstrip("\n").split("\t")
        steps.append({"name": name, "status": status, "seconds": int(seconds)})
by_name = {step["name"]: step["status"] for step in steps}

criteria = {
    "invariants": ["invariants", "cli_tests", "control_tests"],
    "provider_single_source": ["invariants", "topology_test", "cli_integration"],
    "unified_execute": ["control_tests", "cli_integration", "boot", "x86_smoke"],
    "compatibility": ["build_riscv", "boot", "boot_matrix", "x86_smoke", "a5_compat"],
    "code_quality": [
        "status_check",
        "verify_lock",
        "source_pin",
        "fmt",
        "clippy",
        "workspace_tests",
    ],
}


def criterion_status(names):
    statuses = [by_name.get(name) for name in names]
    if any(status in (None, "failed") for status in statuses):
        return "failed"
    if any(status != "passed" for status in statuses):
        return "partial"
    return "passed"


exit_criteria = {name: criterion_status(names) for name, names in criteria.items()}
if int(failed) != 0:
    result = "failed"
elif int(partial) != 0 or any(status == "partial" for status in exit_criteria.values()):
    result = "partial"
else:
    result = "passed"
payload = {
    "closeout": "rhetsim-5a",
    "schema": 1,
    "instance": instance,
    "rhetsim_commit": rhetsim_commit,
    "platform_commit": platform_commit,
    "platform_dirty": int(platform_dirty),
    "result": result,
    "steps": steps,
    "exit_criteria": exit_criteria,
}
canonical = json.dumps(payload, sort_keys=True, separators=(",", ":"))
digest = 0xCBF29CE484222325
for byte in canonical.encode():
    digest ^= byte
    digest = (digest * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
payload["digest"] = f"fnv1a64:{digest:016x}"

with open(f"{report_dir}/5a-closeout.json", "w") as handle:
    json.dump(payload, handle, indent=2, sort_keys=True)
    handle.write("\n")

lines = [
    "# RhetSim 5A closeout",
    "",
    f"- instance: `{instance}`",
    f"- rhetsim: `{rhetsim_commit}`",
    f"- platform: `{platform_commit}`",
    f"- platform dirty files: {platform_dirty}",
    f"- result: **{result}**",
    f"- digest: `{payload['digest']}`",
    "",
    "## Validation matrix",
    "",
    "| Step | Status | Seconds | Log |",
    "|---|---|---:|---|",
]
for step in steps:
    lines.append(
        f"| `{step['name']}` | {step['status']} | {step['seconds']} | "
        f"`{report_dir}/{step['name']}.log` |"
    )
lines.extend([
    "",
    "## 5A exit criteria",
    "",
    "| Criterion | Evidence | Status |",
    "|---|---|---|",
    "| Entry public flow has no machine-name dispatch, build_manifest, MachineKind or local Scheduler | "
    f"`invariants`, `cli_tests`, `control_tests` | {exit_criteria['invariants']} |",
    "| provider.build is the sole quick-manifest source; quick topology matches references | "
    f"`invariants`, `topology_test`, `cli_integration` | {exit_criteria['provider_single_source']} |",
    "| quick / x86 quick / manifest sources share execute | "
    f"`control_tests`, `cli_integration`, `boot`, `x86_smoke` | {exit_criteria['unified_execute']} |",
    "| Existing boot matrix, x86 smoke and A5 regressions stay green | "
    f"`build_riscv`, `boot`, `boot_matrix`, `x86_smoke`, `a5_compat` | {exit_criteria['compatibility']} |",
    "| Status, lock, source pin, fmt, clippy and workspace tests pass | "
    f"`status_check`, `verify_lock`, `source_pin`, `fmt`, `clippy`, `workspace_tests` | {exit_criteria['code_quality']} |",
    "",
])
with open(f"{report_dir}/5a-closeout.md", "w") as handle:
    handle.write("\n".join(lines))
PY

require_file "$report_dir/5a-closeout.json"
require_file "$report_dir/5a-closeout.md"
log "5A closeout report: $report_dir/5a-closeout.md"

result="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["result"])' \
    "$report_dir/5a-closeout.json")"
if [ "$result" = "passed" ]; then
    log "5A closeout passed"
    exit 0
fi
if [ "$result" = "partial" ] && [ "$ALLOW_PARTIAL" -eq 1 ]; then
    warn "5A closeout is partial (--allow-partial); see $report_dir"
    exit 0
fi
die "5A closeout result: $result; see $report_dir"
