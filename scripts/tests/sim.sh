#!/usr/bin/env bash
# Run the simulator workspace tests from the instance worktree when present.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

# The x86 manifest test needs the bare-metal endpoint firmware; keep
# `test sim` self-contained like the other gates.
export RHETSIM_RISCV_SOC_FIRMWARE="${RHETSIM_RISCV_SOC_FIRMWARE:-$ROOT/software/hetero/firmware/hetero.bin}"

INSTANCE="$DEFAULT_INSTANCE"
while [ $# -gt 0 ]; do
    case "$1" in
        --instance) INSTANCE="$2"; shift 2 ;;
        --instance=*) INSTANCE="${1#*=}"; shift ;;
        --help|-h)
            echo "usage: $0 [--instance NAME] [rhetsim-test test args...]"
            echo "  runs rhetsim-test test across the simulator workspace"
            exit 0
            ;;
        *) break ;;
    esac
done

validate_instance_name "$INSTANCE"
ws="$(instance_workspace "$INSTANCE")"
if [ -e "$ws/src/rhetsim/.git" ]; then
    src="$ws/src/rhetsim"
else
    src="${RHETSIM_SRC:-$REPOS_DIR/rhetsim}"
fi
require_dir "$src"
require_file "$src/Cargo.toml"
require_cmd cargo
require_cmd python3

require_file "$ROOT/scripts/lib/check_5a_invariants.py"
log "control-flow/registration/lock invariants self-test"
python3 "$ROOT/scripts/lib/check_5a_invariants.py" --self-test
log "control-flow/registration/lock invariants in $src"
python3 "$ROOT/scripts/lib/check_5a_invariants.py" "$src"
require_file "$ROOT/scripts/lib/check_cpu_mod_invariants.py"
log "CPU-MOD invariants self-test"
python3 "$ROOT/scripts/lib/check_cpu_mod_invariants.py" --self-test
log "CPU-MOD invariants in $src"
python3 "$ROOT/scripts/lib/check_cpu_mod_invariants.py" "$src"
for gate in \
    "$src/scripts/check-layer-deps.sh" \
    "$src/scripts/check-component-deps.sh" \
    "$src/scripts/check-arch-contracts.py" \
    "$src/scripts/check-doc-crates.py" \
    "$src/scripts/check-skip-report.py"; do
    require_file "$gate"
    [ -x "$gate" ] || die "required gate script is not executable: $gate"
done
log "layer dependency rule self-test and check in $src"
"$src/scripts/check-layer-deps.sh" --self-test
"$src/scripts/check-layer-deps.sh"
log "component dependency rule self-test and check in $src"
"$src/scripts/check-component-deps.sh" --self-test
"$src/scripts/check-component-deps.sh"
log "architecture contract gate in $src"
"$src/scripts/check-arch-contracts.py" --self-test
"$src/scripts/check-arch-contracts.py"
log "documentation crate gate in $src"
"$src/scripts/check-doc-crates.py" --self-test
"$src/scripts/check-doc-crates.py"
log "skip report gate self-test in $src"
"$src/scripts/check-skip-report.py" --self-test
log "rhetsim-test test in $src"
log "note: the rhetsim linux_boot test may skip without sibling artifacts; use ./run.sh test boot for the platform boot"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$SHARED_DIR/cargo-target}"
if [ -x "$ws/bin/rhetsim-test" ] && "$ws/bin/rhetsim-test" test --help 2>&1 | grep -q "rhetsim-test test"; then
    "$ws/bin/rhetsim-test" test --manifest-path "$src/Cargo.toml" "$@"
else
    cargo run --quiet --manifest-path "$src/Cargo.toml" -p rhetsim-test --bin rhetsim-test -- \
        test --manifest-path "$src/Cargo.toml" "$@"
fi
