#!/usr/bin/env bash
# A7.4b guest-visible PCIe hotplug gate.
#
# Boots the RISC-V firmware/Linux platform with a manifest-declared virtio-pci
# slot, drives platform plug/unplug/replug actions from the test-only
# --slot-action-at schedule, and verifies guest pciehp enumeration,
# virtio-pci/virtio-blk driver binding, removal, re-enumeration and guest
# power off/on re-enumeration twice for determinism.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${A7_GUEST_HOTPLUG_INSTANCE:-riscv-virt}"
STEPS="${A7_GUEST_HOTPLUG_STEPS:-700000000}"
TIMEOUT="${A7_GUEST_HOTPLUG_TIMEOUT:-180}"
while [ $# -gt 0 ]; do
    case "$1" in
        --instance) INSTANCE="$2"; shift 2 ;;
        --instance=*) INSTANCE="${1#*=}"; shift ;;
        --steps) STEPS="$2"; shift 2 ;;
        --steps=*) STEPS="${1#*=}"; shift ;;
        --timeout) TIMEOUT="$2"; shift 2 ;;
        --timeout=*) TIMEOUT="${1#*=}"; shift ;;
        --help|-h)
            echo "usage: $0 [--instance NAME] [--steps N] [--timeout SEC]"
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
require_cmd timeout
export RHETSIM_SRC="$src"
export CARGO_TARGET_DIR="${RHETSIM_A7_GUEST_HOTPLUG_CARGO_TARGET:-$src/target}"

report_dir="$ws/logs/a7-guest-hotplug"
rm -rf "$report_dir"
mkdir -p "$report_dir"
run_log() {
    local name="$1"
    shift
    log "a7-guest-hotplug $name: $*"
    "$@" > "$report_dir/$name.log" 2>&1 || {
        cat "$report_dir/$name.log" >&2
        die "A7.4b gate step failed: $name (see $report_dir/$name.log)"
    }
}

if ! cmp -s "$ROOT/env/instances/$INSTANCE/kernel.fragment" "$ws/config/kernel.fragment"; then
    die "instance '$INSTANCE' kernel.fragment is stale; run ./run.sh update $INSTANCE"
fi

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
run_log cli_lib_tests cargo test --manifest-path "$src/Cargo.toml" -p rhetsim-cli --lib
run_log slot_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test manifest-slots --test cli-slots --test cli-hotplug

run_log instance_build "$ROOT/run.sh" build "$INSTANCE"
for f in bin/rhetsim bin/rhetsim-test bin/Image bin/fw_jump.bin \
    bin/riscv-virt.dtb bin/initramfs.cpio; do
    require_file "$ws/$f"
done
kernel_image="$(readlink -f "$ws/bin/Image")"
kernel_config="$(dirname "$kernel_image")/kernel.config"
require_file "$kernel_config"
grep -q '^CONFIG_HOTPLUG_PCI_PCIE=y$' "$kernel_config" \
    || die "built kernel lacks CONFIG_HOTPLUG_PCI_PCIE ($kernel_config)"
grep -q '^CONFIG_PCIEPORTBUS=y$' "$kernel_config" \
    || die "built kernel lacks CONFIG_PCIEPORTBUS ($kernel_config)"

work="$report_dir/work"
rm -rf "$work"
mkdir -p "$work"
manifest="$ws/bin/.a7-guest-hotplug-$$.toml"
trap 'rm -f "$manifest"' EXIT
cp "$ws/bin/platform.toml" "$manifest"
cat >> "$manifest" <<'TOML'

[[templates]]
id = "virtio-slot"
kind = "rhetsim-io-virtio-blk-pci"

[templates.config]
backend = "memory"
size = 8192

[[slots]]
id = "slot0"
template = "virtio-slot"
domain = "root"
intx = 32
guest_requests = true

[slots.bdf]
bus = 1
device = 0
function = 0

[slots.window]
base = 0x40000000
size = 0x400000
TOML

guest_input="$work/guest-input.sh"
cat > "$guest_input" <<'SH'
echo HOTPLUG_GUEST_BEGIN
i=0
while [ ! -e /dev/vda ] && [ $i -lt 20 ]; do sleep 1; i=$((i+1)); done
if [ -e /dev/vda ] && [ -e /sys/bus/pci/devices/0000:01:00.0/driver ]; then echo HOTPLUG_BIND_OK; else echo HOTPLUG_BIND_FAIL; fi
i=0
while [ -e /sys/bus/pci/devices/0000:01:00.0 ] && [ $i -lt 25 ]; do sleep 1; i=$((i+1)); done
if [ ! -e /sys/bus/pci/devices/0000:01:00.0 ] && [ ! -e /dev/vda ]; then echo HOTPLUG_REMOVE_OK; else echo HOTPLUG_REMOVE_FAIL; fi
i=0
while [ ! -e /dev/vda ] && [ $i -lt 25 ]; do sleep 1; i=$((i+1)); done
if [ -e /dev/vda ] && [ -e /sys/bus/pci/devices/0000:01:00.0/driver ]; then echo HOTPLUG_REBIND_OK; else echo HOTPLUG_REBIND_FAIL; fi
echo 0 > /sys/bus/pci/slots/1/power
i=0
while [ -e /dev/vda ] && [ $i -lt 20 ]; do sleep 1; i=$((i+1)); done
if [ ! -e /dev/vda ] && [ ! -e /sys/bus/pci/devices/0000:01:00.0 ]; then echo HOTPLUG_POWEROFF_OK; else echo HOTPLUG_POWEROFF_FAIL; fi
echo 1 > /sys/bus/pci/slots/1/power
i=0
while [ ! -e /dev/vda ] && [ $i -lt 25 ]; do sleep 1; i=$((i+1)); done
if [ -e /dev/vda ] && [ -e /sys/bus/pci/devices/0000:01:00.0/driver ]; then echo HOTPLUG_POWERON_OK; else echo HOTPLUG_POWERON_FAIL; fi
echo HOTPLUG_GUEST_END
busybox poweroff -f
SH

run_scenario() {
    local label="$1"
    local dir="$report_dir/$label"
    mkdir -p "$dir"
    local rc=0
    timeout "$TIMEOUT" "$ws/bin/rhetsim-test" "$manifest" \
        --batch --no-init-early-stop --steps "$STEPS" \
        --uart-input-at "7000:$guest_input" \
        --slot-action-at "9000:slot0:plug" \
        --slot-action-at "15000:slot0:unplug" \
        --slot-action-at "22000:slot0:plug" \
        > "$dir/console.log" 2> "$dir/simulator.log" || rc=$?
    if [ "$rc" -ne 0 ] && [ "$rc" -ne 124 ]; then
        tail -n 80 "$dir/simulator.log" >&2 || true
        die "hotplug guest run '$label' failed (exit $rc)"
    fi
    if [ "$rc" -eq 124 ]; then
        tail -n 80 "$dir/console.log" >&2 || true
        die "hotplug guest run '$label' timed out (${TIMEOUT}s)"
    fi
    local console="$dir/console.log"
    local sim="$dir/simulator.log"
    tr -d '\r' < "$console" > "$dir/console.normalized"
    local ok=1
    grep -qx 'RHETSIM_INIT_OK' "$dir/console.normalized" \
        || { echo "missing RHETSIM_INIT_OK"; ok=0; }
    for marker in HOTPLUG_GUEST_BEGIN HOTPLUG_BIND_OK HOTPLUG_REMOVE_OK \
        HOTPLUG_REBIND_OK HOTPLUG_POWEROFF_OK HOTPLUG_POWERON_OK \
        HOTPLUG_GUEST_END; do
        grep -qx "$marker" "$dir/console.normalized" \
            || { echo "missing guest marker $marker"; ok=0; }
    done
    if grep -qE '^HOTPLUG_.*_FAIL$' "$dir/console.normalized"; then
        echo "guest reported a FAIL marker"
        ok=0
    fi
    local vda_count
    vda_count="$(grep -c 'virtio_blk virtio0: \[vda\]' "$dir/console.normalized" || true)"
    if [ "$vda_count" -lt 3 ]; then
        echo "expected >=3 virtio-blk [vda] probes (plug/replug/poweron), got $vda_count"
        ok=0
    fi
    grep -q 'pciehp: Slot(1): Card present' "$dir/console.normalized" \
        || { echo "missing pciehp Card present"; ok=0; }
    grep -q 'pciehp: Slot(1): Card not present' "$dir/console.normalized" \
        || { echo "missing pciehp Card not present"; ok=0; }
    grep -q 'pciehp: Slot(1): Link Down' "$dir/console.normalized" \
        || { echo "missing pciehp Link Down"; ok=0; }
    for kind in slot.plug.completed slot.unplug.completed \
        slot.power.completed; do
        grep -q "slot.event kind=$kind " "$sim" \
            || { echo "missing simulator event $kind"; ok=0; }
    done
    if grep -q 'slot.event .*outcome=error' "$sim"; then
        echo "slot event failed"
        ok=0
    fi
    if [ "$ok" -ne 1 ]; then
        echo "---- tail of $console ----"
        tail -n 100 "$dir/console.normalized" || true
        echo "---- tail of $sim ----"
        tail -n 60 "$sim" || true
        die "hotplug guest assertions failed ($label)"
    fi
    {
        grep -xE '^HOTPLUG_(GUEST_BEGIN|BIND_OK|REMOVE_OK|REBIND_OK|POWEROFF_OK|POWERON_OK|GUEST_END)$' \
            "$dir/console.normalized"
        grep -o 'slot.event .*' "$sim" | sed -E 's/[[:space:]]+$//'
    } > "$dir/digest-input.txt"
}

run_scenario run1
run_scenario run2
if ! diff -u "$report_dir/run1/digest-input.txt" \
    "$report_dir/run2/digest-input.txt" > "$report_dir/determinism.diff"; then
    cat "$report_dir/determinism.diff" >&2
    die "hotplug guest runs differ (see $report_dir/determinism.diff)"
fi

bad_action="$work/bad-action.log"
if "$ws/bin/rhetsim-test" "$manifest" --batch --steps 1000 \
    --slot-action-at "100:missing:plug" > "$bad_action" 2>&1; then
    die "unknown slot action was accepted"
fi
grep -q "unknown slot 'missing'" "$bad_action" \
    || { cat "$bad_action" >&2; die "missing unknown-slot diagnostic"; }

if "$ws/bin/rhetsim" "$manifest" --slot-action-at "9000:slot0:plug" \
    > "$work/cli-scope.log" 2>&1; then
    die "rhetsim accepted test-only --slot-action-at"
fi
grep -q -- "--slot-action-at" "$work/cli-scope.log" \
    || { cat "$work/cli-scope.log" >&2; die "missing test-only option diagnostic"; }

bad_manifest="$work/bad-domain.toml"
sed 's/domain = "root"/domain = "missing"/' "$manifest" > "$bad_manifest"
if "$ws/bin/rhetsim" validate "$bad_manifest" > "$work/bad-domain.log" 2>&1; then
    die "unknown slot domain was accepted"
fi
grep -q "references unknown domain 'missing'" "$work/bad-domain.log" \
    || { cat "$work/bad-domain.log" >&2; die "missing unknown-domain diagnostic"; }

log "A7.4b guest hotplug gate passed (logs: $report_dir)"
