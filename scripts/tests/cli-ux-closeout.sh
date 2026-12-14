#!/usr/bin/env bash
# CLI-UX closeout: P0 + P1 CLI surface gate.
#
# Runs the P0 golden checks (help streams/sections/audience, --version,
# --list-machines, streams/exit codes, -nographic regression), the P1 Rust
# tests (run path/scenario, time budgets, error convergence, monitor lifecycle
# and rhetsim-test reports), unit/integration tests and the platform
# compatibility regressions, then writes
# <instance>/logs/cli-ux-closeout/cli-ux-closeout.{json,md}.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${CLOSEOUT_CLI_UX_INSTANCE:-riscv-virt}"
NO_BUILD=0
ALLOW_PARTIAL=0
SOURCE_REF=""
STEP_TIMEOUT="${CLOSEOUT_CLI_UX_STEP_TIMEOUT:-3600}"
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
export CARGO_TARGET_DIR="${RHETSIM_CLI_UX_CARGO_TARGET:-$src/target}"
export RHETSIM_RISCV_SOC_FIRMWARE="${RHETSIM_RISCV_SOC_FIRMWARE:-$ROOT/software/hetero/firmware/hetero.bin}"

pin_ref="$(component_ref rhetsim)"
expected_ref="${SOURCE_REF:-$pin_ref}"

report_dir="$ws/logs/cli-ux-closeout"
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
    -p rhetsim-control -p rhetsim-cli -p rhetsim-test -p rhetsim-tests \
    -p rhetsim-cpu-x86 -p rhetsim-qemu-adapter \
    --all-targets --no-deps -- -D warnings
run_step workspace_tests "$ROOT/run.sh" test sim --instance "$INSTANCE"
run_step control_tests cargo test --manifest-path "$src/Cargo.toml" -p rhetsim-control
run_step cli_tests cargo test --manifest-path "$src/Cargo.toml" -p rhetsim-cli
run_step cli_build cargo build --manifest-path "$src/Cargo.toml" \
    -p rhetsim-cli --bins
run_step cli_test_build cargo build --manifest-path "$src/Cargo.toml" \
    -p rhetsim-test --bin rhetsim-test

cli_bin="$CARGO_TARGET_DIR/debug/rhetsim-cli"
if [ -x "$cli_bin" ]; then
    export RHETSIM_CLI_BIN="$cli_bin"
    source_head="$(git -C "$src" rev-parse HEAD)"
    run_step cli_golden python3 "$ROOT/scripts/lib/check_cli_ux_p0.py" \
        "$cli_bin" "$src" "$source_head" "$pin_ref"
else
    record_skipped cli_golden "missing $cli_bin"
fi
test_bin="$CARGO_TARGET_DIR/debug/rhetsim-test"
if [ -x "$test_bin" ]; then
    export RHETSIM_TEST_BIN="$test_bin"
fi
run_step cli_ux_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test cli-cli_ux --test cli-domains
run_step cli_p1_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test cli-run --test cli-monitor --test cli-test_driver
run_step cli_p2_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test cli-test
run_step cli_p2b_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test cli-subcommands
run_step cli_qmp_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test cli-qmp

if [ "$NO_BUILD" -eq 1 ]; then
    record_skipped build_riscv "--no-build"
else
    run_step build_riscv "$ROOT/run.sh" build "$INSTANCE"
fi

if [ -x "$ws/bin/rhetsim-test" ]; then
    run_step test_driver_install bash -c '
        set -euo pipefail
        ws="$1"
        "$ws/bin/rhetsim-cli" --help-all >"$2" 2>&1
        if grep -q "Test hooks:" "$2"; then
            echo "CLI help-all still advertises Test hooks" >&2
            exit 1
        fi
        "$ws/bin/rhetsim-test" --help >"$2" 2>&1
        grep -q "Test hooks:" "$2"
        if "$ws/bin/rhetsim-cli" "$ws/bin/platform.toml" --batch \
            --dump-mem 0x80000000:16 >"$2" 2>&1; then
            echo "CLI accepted a migrated test-driver flag" >&2
            exit 1
        fi
    ' _ "$ws" "$report_dir/test_driver_install.log"
    run_step test_driver_launch bash -c '
        set -euo pipefail
        export RHETSIM_NO_TMUX=1
        log="$2/test_driver_launch.log"
        if ! "$1/run.sh" start "$3" --platform --no-lock --print-expanded \
            --dump-mem 0x80000000:16 >"$log" 2>&1; then
            cat "$log" >&2
            exit 1
        fi
        if grep -q "unknown option" "$log"; then
            cat "$log" >&2
            exit 1
        fi
        grep -q "^schema_version = 2" "$log"
    ' _ "$ROOT" "$report_dir" "$INSTANCE"
else
    record_skipped test_driver_install "missing $ws/bin/rhetsim-test"
    record_skipped test_driver_launch "missing $ws/bin/rhetsim-test"
fi

run_step boot "$ROOT/run.sh" test boot "$INSTANCE"
run_step boot_matrix "$ROOT/run.sh" test boot-matrix "$INSTANCE" --no-shell
if [ -x "$ws/bin/rhetsim-cli" ]; then
    run_step x86_smoke "$ROOT/run.sh" test x86 --sim "$ws/bin/rhetsim-cli"
    run_step nographic_boot bash -c '
        set -euo pipefail
        export RHETSIM_NO_TMUX=1
        timeout 180 "$1/run.sh" start "$2" --platform --no-lock --run-id cli-ux-nographic \
            --nographic --steps 200000000
        # Non-batch runs stream guest UART through the captured step log.
        grep -qa "Linux version" "$3"
        grep -qa "RHETSIM_INIT_OK" "$3"
    ' _ "$ROOT" "$INSTANCE" "$report_dir/nographic_boot.log"
else
    record_skipped x86_smoke "missing $ws/bin/rhetsim-cli"
    record_skipped nographic_boot "missing $ws/bin/rhetsim-cli"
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
    "help_audience_sections": [
        "cli_build",
        "cli_tests",
        "cli_ux_tests",
        "cli_golden",
    ],
    "streams_and_exit_codes": [
        "cli_ux_tests",
        "cli_golden",
    ],
    "version_metadata": [
        "cli_build",
        "cli_golden",
        "cli_ux_tests",
    ],
    "machine_discovery": [
        "control_tests",
        "cli_golden",
        "cli_ux_tests",
    ],
    "nographic_compatibility": [
        "cli_tests",
        "cli_ux_tests",
        "cli_golden",
        "nographic_boot",
    ],
    "compatibility": [
        "build_riscv",
        "boot",
        "boot_matrix",
        "x86_smoke",
        "workspace_tests",
    ],
    "run_path_and_scenario": [
        "cli_tests",
        "cli_p1_tests",
        "cli_build",
    ],
    "time_and_error_contracts": [
        "cli_tests",
        "cli_p1_tests",
        "cli_ux_tests",
    ],
    "monitor_lifecycle": [
        "cli_p1_tests",
    ],
    "rhetsim_test_frontend": [
        "cli_test_build",
        "cli_p1_tests",
    ],
    "p2_test_flag_migration": [
        "cli_build",
        "cli_test_build",
        "cli_p1_tests",
        "cli_p2_tests",
        "cli_golden",
        "test_driver_install",
        "test_driver_launch",
    ],
    "p2_subcommands_and_error_json": [
        "cli_build",
        "cli_test_build",
        "cli_p2_tests",
        "cli_p2b_tests",
        "cli_golden",
    ],
    "p2_monitor_json_completion_qmp": [
        "cli_build",
        "cli_test_build",
        "cli_p1_tests",
        "cli_p2_tests",
        "cli_p2b_tests",
        "cli_qmp_tests",
        "cli_golden",
    ],
    "code_quality": [
        "status_check",
        "verify_lock",
        "source_pin",
        "fmt",
        "clippy",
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
    "closeout": "rhetsim-cli-ux-p2",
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

with open(f"{report_dir}/cli-ux-closeout.json", "w") as handle:
    json.dump(payload, handle, indent=2, sort_keys=True)
    handle.write("\n")

lines = [
    "# RhetSim CLI-UX P0/P1/P2 closeout",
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
    "## CLI-UX P0/P1/P2 exit criteria",
    "",
    "| Criterion | Evidence | Status |",
    "|---|---|---|",
    "| Help goes to stdout with grouped user sections; --help-all adds dev sections; topic help filters by audience | "
    f"`cli_build`, `cli_tests`, `cli_ux_tests`, `cli_golden` | {exit_criteria['help_audience_sections']} |",
    "| Help/version stdout; usage errors stderr exit 2; runtime failures exit 1; success exit 0 | "
    f"`cli_ux_tests`, `cli_golden` | {exit_criteria['streams_and_exit_codes']} |",
    "| --version prints version, build commit and simulator pin | "
    f"`cli_build`, `cli_golden`, `cli_ux_tests` | {exit_criteria['version_metadata']} |",
    "| --list-machines renders provider registry metadata in text and JSON | "
    f"`control_tests`, `cli_golden`, `cli_ux_tests` | {exit_criteria['machine_discovery']} |",
    "| -nographic keeps historical non-interactive semantics; docs name --batch as normative; boot regression passes | "
    f"`cli_tests`, `cli_ux_tests`, `cli_golden`, `nographic_boot` | {exit_criteria['nographic_compatibility']} |",
    "| P1: `rhetsim run <scenario|manifest>`, scenario defaults and --dry-run share the run path | "
    f"`cli_tests`, `cli_p1_tests`, `cli_build` | {exit_criteria['run_path_and_scenario']} |",
    "| P1: canonical --run-time/--time budgets and unified error/exit-code convergence | "
    f"`cli_tests`, `cli_p1_tests`, `cli_ux_tests` | {exit_criteria['time_and_error_contracts']} |",
    "| P1: stdio/dev monitor lifecycle and session evidence tests pass | "
    f"`cli_p1_tests` | {exit_criteria['monitor_lifecycle']} |",
    "| P1: rhetsim-test builds with binary-scoped options, exit codes and deterministic reports | "
    f"`cli_test_build`, `cli_p1_tests` | {exit_criteria['rhetsim_test_frontend']} |",
    "| P2.A: CLI rejects migrated test flags; test driver accepts them; platform wrapper selects the test driver | "
    f"`cli_build`, `cli_test_build`, `cli_p1_tests`, `cli_p2_tests`, `cli_golden`, `test_driver_install`, `test_driver_launch` | {exit_criteria['p2_test_flag_migration']} |",
    "| P2.B: inspect/validate/evidence show subcommands and structured --error-json errors pass | "
    f"`cli_build`, `cli_test_build`, `cli_p2_tests`, `cli_p2b_tests`, `cli_golden` | {exit_criteria['p2_subcommands_and_error_json']} |",
    "| P2.C: JSON monitor events, completion, component/conformance commands and QMP wiring pass | "
    f"`cli_build`, `cli_test_build`, `cli_p1_tests`, `cli_p2_tests`, `cli_p2b_tests`, `cli_qmp_tests`, `cli_golden` | {exit_criteria['p2_monitor_json_completion_qmp']} |",
    "| Existing manifest/quick/boot/x86 behavior stays green | "
    f"`build_riscv`, `boot`, `boot_matrix`, `x86_smoke`, `workspace_tests` | {exit_criteria['compatibility']} |",
    "| Status, lock, source pin, fmt and clippy pass | "
    f"`status_check`, `verify_lock`, `source_pin`, `fmt`, `clippy` | {exit_criteria['code_quality']} |",
    "",
])
with open(f"{report_dir}/cli-ux-closeout.md", "w") as handle:
    handle.write("\n".join(lines))
PY

require_file "$report_dir/cli-ux-closeout.json"
require_file "$report_dir/cli-ux-closeout.md"
log "CLI-UX P0/P1 closeout report: $report_dir/cli-ux-closeout.md"

result="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["result"])' \
    "$report_dir/cli-ux-closeout.json")"
if [ "$result" = "passed" ]; then
    log "CLI-UX P0/P1 closeout passed"
    exit 0
fi
if [ "$result" = "partial" ] && [ "$ALLOW_PARTIAL" -eq 1 ]; then
    warn "CLI-UX P0/P1 closeout is partial (--allow-partial); see $report_dir"
    exit 0
fi
die "CLI-UX P0/P1 closeout result: $result; see $report_dir"
