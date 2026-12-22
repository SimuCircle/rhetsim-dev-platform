#!/usr/bin/env bash
# A7.4a slot resource integration gate.
#
# Runs the core/hotplug/PCI/virtio slot unit tests, manifest slot-domain
# validation tests, the CLI dev-monitor domain-bound virtio-pci lifecycle test,
# and validate/inspect checks for a domain-bound slot manifest.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${A7_SLOT_RESOURCES_INSTANCE:-riscv-virt}"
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
export CARGO_TARGET_DIR="${RHETSIM_A7_SLOT_RESOURCES_CARGO_TARGET:-$src/target}"

report_dir="$ws/logs/a7-slot-resources"
rm -rf "$report_dir"
mkdir -p "$report_dir"
run_log() {
    local name="$1"
    shift
    log "a7-slot-resources $name: $*"
    "$@" > "$report_dir/$name.log" 2>&1 || {
        cat "$report_dir/$name.log" >&2
        die "A7.4a gate step failed: $name (see $report_dir/$name.log)"
    }
}

run_log fmt cargo fmt --manifest-path "$src/Cargo.toml" --all -- --check
run_log clippy cargo clippy --manifest-path "$src/Cargo.toml" \
    -p rhetsim-core -p rhetsim-hotplug -p rhetsim-bus-pci -p rhetsim-virtio \
    -p rhetsim-misc-hotplug-virtio-pci -p rhetsim-manifest \
    -p rhetsim-control -p rhetsim-cli -p rhetsim-builtin -p rhetsim-tests \
    --all-targets --no-deps -- -D warnings
run_log core_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test unit-rhetsim-core-capability-tests
run_log hotplug_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test unit-rhetsim-hotplug-ready-tests \
    --test unit-rhetsim-virtio-pci-tests
run_log slot_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test manifest-slots --test cli-slots --test cli-hotplug
run_log cli_build cargo build --manifest-path "$src/Cargo.toml" -p rhetsim-cli --bins

cli_bin="$CARGO_TARGET_DIR/debug/rhetsim"
require_file "$cli_bin"
work="$report_dir/work"
rm -rf "$work"
mkdir -p "$work"

manifest="$work/slot-pci.toml"
cat > "$manifest" <<'TOML'
name = "a7-slot-resources-gate"

[[templates]]
id = "virtio"
kind = "rhetsim-io-virtio-blk-pci"

[templates.config]
backend = "memory"
size = 4096

[[slots]]
id = "slot0"
template = "virtio"
domain = "root"
intx = 32
guest_requests = true

[slots.bdf]
bus = 1
device = 0
function = 0

[slots.window]
base = 0x40000000
size = 0x4000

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

[[buses.targets]]
unit = "dram0"
base = 2147483648
TOML
run_log validate "$cli_bin" validate "$manifest"
grep -q 'valid: a7-slot-resources-gate' "$report_dir/validate.log"
run_log inspect_expanded "$cli_bin" inspect "$manifest" --print-expanded
grep -q 'domain = "root"' "$report_dir/inspect_expanded.log"
grep -q 'kind = "rhetsim-io-virtio-blk-pci"' "$report_dir/inspect_expanded.log"

bad_manifest="$work/bad-domain.toml"
sed 's/domain = "root"/domain = "missing"/' "$manifest" > "$bad_manifest"
if "$cli_bin" validate "$bad_manifest" > "$report_dir/validate_bad_domain.log" 2>&1; then
    die "A7.4a gate: unknown slot domain was accepted"
fi
grep -q "references unknown domain 'missing'" "$report_dir/validate_bad_domain.log"

no_bus_manifest="$work/no-bus.toml"
python3 - "$manifest" "$no_bus_manifest" <<'PY'
import pathlib, sys
text = pathlib.Path(sys.argv[1]).read_text()
text = text.split("[[buses]]", 1)[0]
pathlib.Path(sys.argv[2]).write_text(text)
PY
if "$cli_bin" validate "$no_bus_manifest" > "$report_dir/validate_no_bus.log" 2>&1; then
    die "A7.4a gate: slot domain without a memory bus was accepted"
fi
grep -q "must declare exactly one memory bus" "$report_dir/validate_no_bus.log"

log "A7.4a slot resource gate passed (logs: $report_dir)"
