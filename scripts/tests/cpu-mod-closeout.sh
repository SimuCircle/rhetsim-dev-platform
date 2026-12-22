#!/usr/bin/env bash
# 5B closeout: CPU modularization (CPU-MOD) gate.
#
# Runs the code/invariant gates, the host-backend/profile/frontend contract
# tests, CPU CK conformance, the boot regressions and compatibility checks,
# then writes <instance>/logs/cpu-mod-closeout/cpu-mod-closeout.{json,md}.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${CLOSEOUT_CPU_MOD_INSTANCE:-riscv-virt}"
K230_INSTANCE="${CLOSEOUT_CPU_MOD_K230_INSTANCE:-canmv-k230}"
NO_BUILD=0
ALLOW_PARTIAL=0
SOURCE_REF=""
STEP_TIMEOUT="${CLOSEOUT_CPU_MOD_STEP_TIMEOUT:-3600}"
while [ $# -gt 0 ]; do
    case "$1" in
        --instance) INSTANCE="$2"; shift 2 ;;
        --instance=*) INSTANCE="${1#*=}"; shift ;;
        --k230-instance) K230_INSTANCE="$2"; shift 2 ;;
        --k230-instance=*) K230_INSTANCE="${1#*=}"; shift ;;
        --no-build) NO_BUILD=1; shift ;;
        --allow-partial) ALLOW_PARTIAL=1; shift ;;
        --source-ref) SOURCE_REF="$2"; shift 2 ;;
        --source-ref=*) SOURCE_REF="${1#*=}"; shift ;;
        --step-timeout) STEP_TIMEOUT="$2"; shift 2 ;;
        --step-timeout=*) STEP_TIMEOUT="${1#*=}"; shift ;;
        --help|-h)
            echo "usage: $0 [--instance NAME] [--k230-instance NAME] [--no-build]"
            echo "          [--allow-partial] [--source-ref REF] [--step-timeout SEC]"
            exit 0
            ;;
        *) die "unknown argument: $1" ;;
    esac
done

validate_instance_name "$INSTANCE"
validate_instance_name "$K230_INSTANCE"
ws="$(instance_workspace "$INSTANCE")"
k230_ws="$(instance_workspace "$K230_INSTANCE")"
require_dir "$ws"
require_dir "$k230_ws"

src="${RHETSIM_SRC:-$ROOT/workspace/instances/riscv-virt/src/rhetsim}"
require_dir "$src"
require_file "$src/Cargo.toml"
require_cmd cargo
require_cmd python3
# Spike difftest and DC-1 preflight need dtc: prefer a user-local dtc package.
for candidate in "${HOME:-/nonexistent}"/.local/opt/dtc-*/usr/bin; do
    if [ -x "$candidate/dtc" ]; then
        export PATH="$candidate:$PATH"
        break
    fi
done
export RHETSIM_SRC="$src"
export CARGO_TARGET_DIR="${RHETSIM_CPU_MOD_CARGO_TARGET:-$src/target}"
export RHETSIM_RISCV_SOC_FIRMWARE="${RHETSIM_RISCV_SOC_FIRMWARE:-$ROOT/software/hetero/firmware/hetero.bin}"
if [ "$NO_BUILD" -eq 1 ] && [ -x "$src/target/debug/rhetsim" ]; then
    export RHETSIM_CLI="$src/target/debug/rhetsim"
fi

pin_ref="$(component_ref rhetsim)"
expected_ref="${SOURCE_REF:-$pin_ref}"

report_dir="$ws/logs/cpu-mod-closeout"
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
    -p rhetsim-core -p rhetsim-kit -p rhetsim-tcg \
    -p rhetsim-cpu-riscv -p rhetsim-cpu-arm -p rhetsim-bus-pci \
    -p rhetsim-dpu-sapphire -p rhetsim-manifest -p rhetsim-dtb \
    -p rhetsim-runtime -p rhetsim-control -p rhetsim-cli -p rhetsim-builtin \
    --all-targets --no-deps -- -D warnings
run_step invariants python3 "$ROOT/scripts/lib/check_cpu_mod_invariants.py" "$src"
run_step invariants_self_test python3 "$ROOT/scripts/lib/check_cpu_mod_invariants.py" --self-test
run_step control_flow_invariants python3 "$ROOT/scripts/lib/check_5a_invariants.py" "$src"
run_step control_flow_invariants_self_test python3 "$ROOT/scripts/lib/check_5a_invariants.py" --self-test
run_step layer_rule "$src/scripts/check-layer-deps.sh"
run_step layer_rule_self_test "$src/scripts/check-layer-deps.sh" --self-test
run_step dependency_rule "$src/scripts/check-component-deps.sh"
run_step dependency_rule_self_test "$src/scripts/check-component-deps.sh" --self-test
run_step architecture_self_test "$src/scripts/check-arch-contracts.py" --self-test
run_step architecture_contracts "$src/scripts/check-arch-contracts.py"
run_step a6_coverage "$ROOT/run.sh" test a6-coverage "$INSTANCE"
run_step workspace_tests "$ROOT/run.sh" test sim --instance "$INSTANCE"
run_step fixture_virtual_cpu cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test runtime-cpu_as_unit
run_step fixture_manifest_only_soc cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test cli-arm_boot
run_step fixture_same_isa_profile cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test runtime-cpu_profiles
run_step fixture_plugin_ip_metadata cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test plugin-abi --test cli-plugin --test ip-package
run_step host_backend_contract cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test unit-rhetsim-tcg-host_backend-tests
run_step profile_contract cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test unit-rhetsim-cpu-riscv-profile-tests \
    --test unit-rhetsim-cpu-arm-profile-tests
run_step riscv_tcg_contract cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test components-cpu-riscv-tcg_contract
run_step arm_tcg_contract cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test components-cpu-arm-tcg_contract
run_step cpu_conformance cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test components-cpu-riscv-conformance \
    --test components-cpu-arm-conformance

if [ "$NO_BUILD" -eq 1 ]; then
    record_skipped build_riscv "--no-build"
    record_skipped build_k230 "--no-build"
else
    run_step build_riscv "$ROOT/run.sh" build "$INSTANCE"
    run_step build_k230 "$ROOT/run.sh" build "$K230_INSTANCE"
fi

cli_bin="$ws/bin/rhetsim"
if [ -x "$cli_bin" ]; then
    run_step cli_golden python3 "$ROOT/scripts/lib/check_cli_ux_p0.py" \
        "$cli_bin" "$src" "$rhetsim_commit" "$pin_ref"
else
    record_skipped cli_golden "missing $cli_bin"
fi

run_step isa_compliance "$ROOT/run.sh" test isa "$INSTANCE"
run_step spike_difftest "$ROOT/run.sh" test difftest "$INSTANCE"
run_step boot "$ROOT/run.sh" test boot "$INSTANCE"
run_step boot_no_jit "$ROOT/run.sh" test boot "$INSTANCE" -- --no-jit
run_step boot_matrix "$ROOT/run.sh" test boot-matrix "$INSTANCE" --no-shell
run_step smp_4_8_hart "$ROOT/run.sh" test smp "$INSTANCE" --harts 4,8 --runs 1
run_step smp_mttcg "$ROOT/run.sh" test smp "$INSTANCE" --harts 4 --runs 1 \
    --mttcg --mttcg-mode safe
run_step a2_cross_model cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test cli-cross_model
run_step a3_qos cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test runtime-qos_runtime
if [ -x "$ws/bin/rhetsim" ]; then
    run_step x86_smoke "$ROOT/run.sh" test x86 --sim "$ws/bin/rhetsim"
else
    record_skipped x86_smoke "missing $ws/bin/rhetsim"
fi
if [ "$NO_BUILD" -eq 1 ]; then
    run_step a5_compat "$ROOT/run.sh" test a5-closeout "$INSTANCE" \
        --no-build --allow-partial --source-ref "$expected_ref"
else
    run_step a5_compat "$ROOT/run.sh" test a5-closeout "$INSTANCE" \
        --source-ref "$expected_ref"
fi
if [ -x "$k230_ws/bin/rhetsim" ]; then
    run_step k230_k4 "$ROOT/run.sh" test k230-k4 "$K230_INSTANCE" --no-build
else
    record_skipped k230_k4 "missing $k230_ws/bin/rhetsim"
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
    "host_backend_seam": [
        "invariants",
        "host_backend_contract",
        "riscv_tcg_contract",
        "arm_tcg_contract",
        "fmt",
        "clippy",
    ],
    "profile_generalization": [
        "invariants",
        "profile_contract",
        "workspace_tests",
    ],
    "cpu_ck": [
        "invariants",
        "cpu_conformance",
        "workspace_tests",
        "dependency_rule",
    ],
    "boot_dtb_dispatch": [
        "invariants",
        "workspace_tests",
        "boot",
        "boot_matrix",
    ],
    "compatibility": [
        "build_riscv",
        "boot",
        "boot_matrix",
        "x86_smoke",
        "a5_compat",
    ],
    "code_quality": [
        "status_check",
        "verify_lock",
        "source_pin",
        "fmt",
        "clippy",
        "workspace_tests",
    ],
    "static_arch_gates": [
        "status_check",
        "verify_lock",
        "source_pin",
        "invariants",
        "invariants_self_test",
        "control_flow_invariants",
        "control_flow_invariants_self_test",
        "layer_rule",
        "layer_rule_self_test",
        "dependency_rule",
        "dependency_rule_self_test",
        "architecture_self_test",
        "architecture_contracts",
        "a6_coverage",
        "fmt",
        "clippy",
    ],
    "dynamic_fixtures": [
        "fixture_virtual_cpu",
        "fixture_manifest_only_soc",
        "fixture_same_isa_profile",
        "fixture_plugin_ip_metadata",
    ],
    "regression_matrix": [
        "workspace_tests",
        "isa_compliance",
        "spike_difftest",
        "boot",
        "boot_no_jit",
        "boot_matrix",
        "smp_4_8_hart",
        "smp_mttcg",
        "build_k230",
        "k230_k4",
        "x86_smoke",
        "a5_compat",
        "a2_cross_model",
        "a3_qos",
        "cli_golden",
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
    "closeout": "rhetsim-cpu-mod",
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

with open(f"{report_dir}/cpu-mod-closeout.json", "w") as handle:
    json.dump(payload, handle, indent=2, sort_keys=True)
    handle.write("\n")

lines = [
    "# RhetSim CPU-MOD closeout",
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
    "## 5B exit criteria",
    "",
    "| Criterion | Evidence | Status |",
    "|---|---|---|",
    "| Host backend seam: cpu components avoid x86_64 backend and hardcoded call conv | "
    f"`invariants`, `host_backend_contract`, `riscv_tcg_contract`, `arm_tcg_contract`, `fmt`, `clippy` | {exit_criteria['host_backend_seam']} |",
    "| Generic CPU profiles: per-arch modules, descriptor/lookup, manifest/DTB use | "
    f"`invariants`, `profile_contract`, `workspace_tests` | {exit_criteria['profile_generalization']} |",
    "| CPU CK migration: classes in catalog, boot/DPU through factories, conformance | "
    f"`invariants`, `cpu_conformance`, `workspace_tests`, `dependency_rule` | {exit_criteria['cpu_ck']} |",
    "| boot/DTB arch dispatch and RISC-V behavior preservation | "
    f"`invariants`, `workspace_tests`, `boot`, `boot_matrix` | {exit_criteria['boot_dtb_dispatch']} |",
    "| Existing boot matrix, x86 KVM/DPU, K230 and A5 regressions stay green | "
    f"`build_riscv`, `boot`, `boot_matrix`, `x86_smoke`, `a5_compat` | {exit_criteria['compatibility']} |",
    "| Status, lock, source pin, fmt, clippy, workspace tests and dependency rule pass | "
    f"`status_check`, `verify_lock`, `source_pin`, `fmt`, `clippy`, `workspace_tests` | {exit_criteria['code_quality']} |",
    "",
    "## D3 exit criteria",
    "",
    "| Criterion | Evidence | Status |",
    "|---|---|---|",
    "| Architecture/coupling gates: self-test + formal, layer/component deps, CPU-MOD invariants, no baseline | "
    f"`invariants`, `invariants_self_test`, `control_flow_invariants`, `control_flow_invariants_self_test`, `layer_rule`, `layer_rule_self_test`, `dependency_rule`, `dependency_rule_self_test`, `architecture_self_test`, `architecture_contracts`, `a6_coverage` | {exit_criteria['static_arch_gates']} |",
    "| Dynamic fixtures: virtual CPU, manifest-only SoC, same-ISA profile, plugin/IP metadata | "
    f"`fixture_virtual_cpu`, `fixture_manifest_only_soc`, `fixture_same_isa_profile`, `fixture_plugin_ip_metadata` | {exit_criteria['dynamic_fixtures']} |",
    "| Regression matrix: RISC-V ISA/difftest/SMP/MTTCG, K230 K4, x86+hetero, A5/A2/A3, CLI golden | "
    f"`workspace_tests`, `isa_compliance`, `spike_difftest`, `boot`, `boot_no_jit`, `boot_matrix`, `smp_4_8_hart`, `smp_mttcg`, `build_k230`, `k230_k4`, `x86_smoke`, `a5_compat`, `a2_cross_model`, `a3_qos`, `cli_golden` | {exit_criteria['regression_matrix']} |",
    "",
])
with open(f"{report_dir}/cpu-mod-closeout.md", "w") as handle:
    handle.write("\n".join(lines))
PY

require_file "$report_dir/cpu-mod-closeout.json"
require_file "$report_dir/cpu-mod-closeout.md"
log "CPU-MOD closeout report: $report_dir/cpu-mod-closeout.md"

result="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["result"])' \
    "$report_dir/cpu-mod-closeout.json")"
if [ "$result" = "passed" ]; then
    log "CPU-MOD closeout passed"
    exit 0
fi
if [ "$result" = "partial" ] && [ "$ALLOW_PARTIAL" -eq 1 ]; then
    warn "CPU-MOD closeout is partial (--allow-partial); see $report_dir"
    exit 0
fi
die "CPU-MOD closeout result: $result; see $report_dir"
