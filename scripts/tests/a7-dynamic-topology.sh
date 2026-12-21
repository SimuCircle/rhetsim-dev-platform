#!/usr/bin/env bash
# A7.3a dynamic topology gate.
#
# Runs the hotplug controller and endpoint fixture tests, manifest slot
# validation tests, the developer-monitor slot/component end-to-end test and
# CLI validate/expanded inspection checks.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${A7_TOPOLOGY_INSTANCE:-riscv-virt}"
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
if [ -e "$ws/src/rhetsim/.git" ] || [ -f "$ws/src/rhetsim/.git" ]; then
    src="$ws/src/rhetsim"
else
    src="${RHETSIM_SRC:-$REPOS_DIR/rhetsim}"
fi
require_dir "$src"
require_file "$src/Cargo.toml"
require_cmd cargo
require_cmd python3
export RHETSIM_SRC="$src"
export CARGO_TARGET_DIR="${RHETSIM_A7_TOPOLOGY_CARGO_TARGET:-$src/target}"

report_dir="$ws/logs/a7-dynamic-topology"
rm -rf "$report_dir"
mkdir -p "$report_dir"
run_log() {
    local name="$1"
    shift
    log "a7-dynamic-topology $name: $*"
    "$@" > "$report_dir/$name.log" 2>&1 || {
        cat "$report_dir/$name.log" >&2
        die "A7.3a gate step failed: $name (see $report_dir/$name.log)"
    }
}

run_log fmt cargo fmt --manifest-path "$src/Cargo.toml" --all -- --check
run_log clippy cargo clippy --manifest-path "$src/Cargo.toml" \
    -p rhetsim-core -p rhetsim-hotplug -p rhetsim-manifest \
    -p rhetsim-misc-hotplug-endpoint -p rhetsim-control -p rhetsim-cli \
    -p rhetsim-builtin -p rhetsim-tests \
    --all-targets --no-deps -- -D warnings
run_log hotplug_crates cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-hotplug -p rhetsim-misc-hotplug-endpoint
run_log topology_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test manifest-slots --test cli-slots
run_log cli_build cargo build --manifest-path "$src/Cargo.toml" -p rhetsim-cli --bins

cli_bin="$CARGO_TARGET_DIR/debug/rhetsim"
require_file "$cli_bin"
work="$report_dir/work"
rm -rf "$work"
mkdir -p "$work"

manifest="$work/slots.toml"
cat > "$manifest" <<'TOML'
name = "a7-slot-gate"

[[templates]]
id = "endpoint"
kind = "rhetsim-misc-hotplug-endpoint"

[[slots]]
id = "slot0"
template = "endpoint"
intx = 7

[slots.bdf]
bus = 1
device = 0
function = 0

[slots.window]
base = 0x10000000
size = 0x1000

[[units]]
id = "dram0"
kind = "rhetsim-mem-dram"

[units.config]
base = 2147483648
size = 1048576

[[buses]]
kind = "mem"
id = "sys-bus"
initiators = []
targets = []
TOML
run_log validate "$cli_bin" validate "$manifest"
grep -q 'valid: a7-slot-gate' "$report_dir/validate.log"
run_log inspect_expanded "$cli_bin" inspect "$manifest" --print-expanded
grep -q '\[\[slots\]\]' "$report_dir/inspect_expanded.log"
grep -q 'slot0' "$report_dir/inspect_expanded.log"
grep -q '\[\[slot_templates\]\]' "$report_dir/inspect_expanded.log"

bad_manifest="$work/bad-slots.toml"
sed 's/device = 0/device = 1/; s/intx = 7/intx = 7/' "$manifest" > "$bad_manifest"
cat >> "$bad_manifest" <<'TOML'

[[slots]]
id = "slot1"
template = "endpoint"
intx = 7

[slots.bdf]
bus = 1
device = 1
function = 0

[slots.window]
base = 0x10000800
size = 0x1000
TOML
if "$cli_bin" validate "$bad_manifest" > "$report_dir/validate_bad.log" 2>&1; then
    die "A7.3a gate: invalid slot resources were accepted"
fi
grep -q 'share INTx line 7' "$report_dir/validate_bad.log"
grep -q 'MMIO window overlaps' "$report_dir/validate_bad.log"

log "A7.3a dynamic topology gate passed (logs: $report_dir)"
