#!/usr/bin/env bash
# A6 closeout: validation/observability/evidence/closeout gate.
#
# Runs the code gates, A6 crate tests, the five independent gates
# (evidence/replay/coverage/multi-instance/conformance) and platform
# regressions, then writes <instance>/logs/a6-closeout/a6-closeout.{json,md}
# with steps.tsv, exit_criteria and a deterministic FNV-1a64 digest.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${A6_INSTANCE:-riscv-virt}"
K230_INSTANCE="${A6_K230_INSTANCE:-canmv-k230}"
DC1_INSTANCE="${A6_DC1_INSTANCE:-x86-kvm-dpu}"
NO_BUILD=0
ALLOW_PARTIAL=0
SOURCE_REF=""
STEP_TIMEOUT="${A6_CLOSEOUT_STEP_TIMEOUT:-2400}"
while [ $# -gt 0 ]; do
    case "$1" in
        --instance) INSTANCE="$2"; shift 2 ;;
        --instance=*) INSTANCE="${1#*=}"; shift ;;
        --k230-instance) K230_INSTANCE="$2"; shift 2 ;;
        --k230-instance=*) K230_INSTANCE="${1#*=}"; shift ;;
        --dc1-instance) DC1_INSTANCE="$2"; shift 2 ;;
        --dc1-instance=*) DC1_INSTANCE="${1#*=}"; shift ;;
        --no-build) NO_BUILD=1; shift ;;
        --allow-partial) ALLOW_PARTIAL=1; shift ;;
        --source-ref) SOURCE_REF="$2"; shift 2 ;;
        --source-ref=*) SOURCE_REF="${1#*=}"; shift ;;
        --step-timeout) STEP_TIMEOUT="$2"; shift 2 ;;
        --step-timeout=*) STEP_TIMEOUT="${1#*=}"; shift ;;
        --help|-h)
            echo "usage: $0 [--instance NAME] [--k230-instance NAME] [--dc1-instance NAME]"
            echo "          [--no-build] [--allow-partial] [--source-ref REF]"
            echo "          [--step-timeout SEC]"
            exit 0
            ;;
        *) die "unknown argument: $1" ;;
    esac
done

validate_instance_name "$INSTANCE"
validate_instance_name "$K230_INSTANCE"
validate_instance_name "$DC1_INSTANCE"
ws="$(instance_workspace "$INSTANCE")"
k230_ws="$(instance_workspace "$K230_INSTANCE")"
dc1_ws="$(instance_workspace "$DC1_INSTANCE")"
require_dir "$ws"

src="${RHETSIM_SRC:-$ROOT/workspace/instances/riscv-virt/src/rhetsim}"
require_dir "$src"
require_file "$src/Cargo.toml"
require_cmd cargo
require_cmd python3
# dtc/fdt tools: prefer a user-local dtc package (it ships fdtget), then the
# dtc built with the Linux artifacts (needed by the DC-1 preflight).
for candidate in "${HOME:-/nonexistent}"/.local/opt/dtc-*/usr/bin; do
    if [ -x "$candidate/dtc" ] && [ -x "$candidate/fdtget" ]; then
        export PATH="$candidate:$PATH"
        break
    fi
done
if ! command -v dtc >/dev/null 2>&1; then
    dtc_bin="$(find "$SHARED_DIR/build/linux" -path '*/build/scripts/dtc/dtc' \
        -type f 2>/dev/null | head -n1 || true)"
    if [ -n "$dtc_bin" ]; then
        export PATH="$(dirname "$dtc_bin"):$PATH"
    fi
fi
export RHETSIM_SRC="$src"
export CARGO_TARGET_DIR="${RHETSIM_A6_CARGO_TARGET:-$src/target}"
export RHETSIM_RISCV_SOC_FIRMWARE="${RHETSIM_RISCV_SOC_FIRMWARE:-$ROOT/software/hetero/firmware/hetero.bin}"
export RHETSIM_CLI_BIN="${RHETSIM_CLI_BIN:-$CARGO_TARGET_DIR/debug/rhetsim-cli}"
export RHETSIM_TEST_BIN="${RHETSIM_TEST_BIN:-$CARGO_TARGET_DIR/debug/rhetsim-test}"
export RHETSIM_A6_NO_BUILD="$NO_BUILD"
pin_ref="$(component_ref rhetsim)"
expected_ref="${SOURCE_REF:-$pin_ref}"

report_dir="$ws/logs/a6-closeout"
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
    if [ "$rc" -eq 3 ]; then
        status="skipped"
        partial=1
    elif [ "$rc" -ne 0 ]; then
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

have_files() {
    local file
    for file in "$@"; do
        [ -f "$file" ] || return 1
    done
    return 0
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
    -p rhetsim-core -p rhetsim-control -p rhetsim-cli -p rhetsim-test \
    -p rhetsim-tests --all-targets --no-deps -- -D warnings
run_step workspace_tests "$ROOT/run.sh" test sim --instance "$INSTANCE"
run_step invariants python3 "$ROOT/scripts/lib/check_5a_invariants.py" "$src"
run_step dependency_rule "$src/scripts/check-component-deps.sh"

run_step control_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-control
run_step cli_evidence_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test cli-test --test cli-test_driver
run_step cli_domains_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test cli-domains
run_step core_observability_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-core --lib observability

if [ "$NO_BUILD" -eq 0 ]; then
    run_step build_cli cargo build --manifest-path "$src/Cargo.toml" \
        -p rhetsim-cli --bins
    run_step build_test cargo build --manifest-path "$src/Cargo.toml" \
        -p rhetsim-test --bin rhetsim-test
else
    record_skipped build_cli "--no-build"
    record_skipped build_test "--no-build"
fi

run_step a6_evidence "$ROOT/run.sh" test a6-evidence "$INSTANCE"
run_step a6_replay "$ROOT/run.sh" test a6-replay "$INSTANCE"
run_step a6_coverage "$ROOT/run.sh" test a6-coverage "$INSTANCE"
run_step a6_multi_instance "$ROOT/run.sh" test a6-multi-instance "$INSTANCE"
run_step a6_conformance "$ROOT/run.sh" test a6-conformance "$INSTANCE"

if have_files \
    "$ws/bin/rhetsim-cli" "$ws/bin/fw_jump.bin" "$ws/bin/Image" \
    "$ws/bin/initramfs.cpio" "$ws/bin/riscv-virt.dtb"; then
    run_step boot "$ROOT/run.sh" test boot "$INSTANCE"
else
    record_skipped boot "missing instance boot assets"
fi
if [ -x "$ws/bin/rhetsim-cli" ] && [ -d "$src/platforms/reference" ]; then
    run_step boot_matrix "$ROOT/run.sh" test boot-matrix "$INSTANCE" --no-shell
else
    record_skipped boot_matrix "missing instance binary or reference platforms"
fi
if [ -x "$dc1_ws/bin/rhetsim-cli" ]; then
    run_step dc1_preflight "$ROOT/run.sh" test dc-1 "$DC1_INSTANCE" --no-boot --no-build
else
    record_skipped dc1_preflight "missing $dc1_ws/bin/rhetsim-cli"
fi
if have_files \
    "$k230_ws/bin/rhetsim-cli" "$k230_ws/bin/platform.toml" \
    "$k230_ws/bin/fw_jump.bin" "$k230_ws/bin/Image" \
    "$k230_ws/bin/initramfs.cpio" "$k230_ws/bin/k230.dtb" \
    "$k230_ws/bin/big-core-fw_payload.bin"; then
    run_step em1 "$ROOT/run.sh" test em-1 "$K230_INSTANCE" --no-build
    run_step k230 "$ROOT/run.sh" test k230 "$K230_INSTANCE" --no-build
else
    record_skipped em1 "missing K230 assets"
    record_skipped k230 "missing K230 assets"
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
    "evidence_bundle": ["a6_evidence", "control_tests", "cli_evidence_tests"],
    "canonical_determinism": ["a6_evidence", "a6_replay", "cli_evidence_tests"],
    "checker_gate": ["control_tests", "cli_evidence_tests", "a6_evidence"],
    "metrics_contract": ["control_tests", "a6_evidence"],
    "gates": [
        "a6_evidence",
        "a6_replay",
        "a6_coverage",
        "a6_multi_instance",
        "a6_conformance",
    ],
    "coverage_matrix": ["a6_coverage"],
    "observability": ["core_observability_tests", "cli_domains_tests", "a6_evidence"],
    "multi_instance": ["a6_multi_instance"],
    "closeout": [
        "status_check",
        "verify_lock",
        "source_pin",
        "fmt",
        "clippy",
        "workspace_tests",
        "dependency_rule",
        "a6_evidence",
        "a6_replay",
        "a6_coverage",
        "a6_multi_instance",
        "a6_conformance",
    ],
    "compatibility": ["boot", "boot_matrix", "dc1_preflight", "em1", "k230"],
    "code_quality": ["status_check", "verify_lock", "source_pin", "fmt", "clippy"],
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
    "closeout": "rhetsim-a6",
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

with open(f"{report_dir}/a6-closeout.json", "w") as handle:
    json.dump(payload, handle, indent=2, sort_keys=True)
    handle.write("\n")

lines = [
    "# RhetSim A6 closeout",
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
    "## A6 exit criteria",
    "",
    "| Criterion | Evidence | Status |",
    "|---|---|---|",
    "| Every complete run produces a schema v1 bundle with SHA-256; partial evidence has complete=false | "
    f"`a6_evidence`, `control_tests`, `cli_evidence_tests` | {exit_criteria['evidence_bundle']} |",
    "| Deterministic reruns keep canonical evidence/timeline digests; replay skips non-replayable input | "
    f"`a6_evidence`, `a6_replay`, `cli_evidence_tests` | {exit_criteria['canonical_determinism']} |",
    "| Checker Fail violations fail the run; Warn records; Off skips | "
    f"`control_tests`, `cli_evidence_tests`, `a6_evidence` | {exit_criteria['checker_gate']} |",
    "| Canonical metrics enter evidence; observed samples stay out of digests | "
    f"`control_tests`, `a6_evidence` | {exit_criteria['metrics_contract']} |",
    "| Independent evidence/replay/coverage/multi-instance/conformance gates run in closeout | "
    f"`a6_evidence`, `a6_replay`, `a6_coverage`, `a6_multi_instance`, `a6_conformance` | {exit_criteria['gates']} |",
    "| Coverage matrix P0 has no ✗; P1 has explicit plans; PMU/RAS/error injection marked ◐ | "
    f"`a6_coverage` | {exit_criteria['coverage_matrix']} |",
    "| Domain tree, causal timeline correlation and observability declarations are tested | "
    f"`core_observability_tests`, `cli_domains_tests`, `a6_evidence` | {exit_criteria['observability']} |",
    "| Reference instance set starts and produces valid evidence; missing assets skip + partial | "
    f"`a6_multi_instance` | {exit_criteria['multi_instance']} |",
    "| Status, lock, source pin, fmt/clippy, tests, gates and platform regressions close out | "
    f"`status_check`, `verify_lock`, `source_pin`, `fmt`, `clippy`, gates, regressions | {exit_criteria['closeout']} |",
    "| Existing boot/dc-1/em-1/k230 regressions pass or are skipped with partial | "
    f"`boot`, `boot_matrix`, `dc1_preflight`, `em1`, `k230` | {exit_criteria['compatibility']} |",
    "",
])
with open(f"{report_dir}/a6-closeout.md", "w") as handle:
    handle.write("\n".join(lines))
PY

require_file "$report_dir/a6-closeout.json"
require_file "$report_dir/a6-closeout.md"
log "A6 closeout report: $report_dir/a6-closeout.md"

result="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["result"])' \
    "$report_dir/a6-closeout.json")"
if [ "$result" = "passed" ]; then
    log "A6 closeout passed"
    exit 0
fi
if [ "$result" = "partial" ] && [ "$ALLOW_PARTIAL" -eq 1 ]; then
    warn "A6 closeout is partial (--allow-partial); see $report_dir"
    exit 0
fi
die "A6 closeout result: $result; see $report_dir"
