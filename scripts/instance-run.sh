#!/usr/bin/env bash
# Run an instance. Root run.sh delegates here.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"
# shellcheck source=scripts/lib/tmux.sh
source "$ROOT/scripts/lib/tmux.sh"

ORIGINAL_ARGS=("$@")
INSTANCE="${RHETSIM_INSTANCE:-$DEFAULT_INSTANCE}"
RUN_ID=""
NO_LOCK=0
WAIT_LOCK=0
NO_BIG_CORE=0
DC1=0
PRINT_MANIFEST_ONLY=0
PASSTHROUGH=()
SCENARIO=""
BOOT_MODE="${RHETSIM_BOOT:-}"
CPU_LIMIT="${RHETSIM_CPU_LIMIT:-}"
MEM_LIMIT="${RHETSIM_MEM_LIMIT:-}"
PIDS_LIMIT="${RHETSIM_PIDS_LIMIT:-}"
IO_WEIGHT="${RHETSIM_IO_WEIGHT:-}"
NO_LIMITS=0
SANDBOX_MODE="${RHETSIM_SANDBOX:-}"
CGROUP_MODE="${RHETSIM_CGROUP_MODE:-}"
boot_mode=""
distro_args=()
run_args=()
PORT_NAMES=()
PORTS_LEASED=0

usage() {
    cat <<EOF
usage: ./run.sh start [--instance NAME] [--platform|--distro] [--run-id ID] [--wait|--no-lock] [simulator args...]

Instance selection:
  --instance NAME   Instance to run (default: $DEFAULT_INSTANCE, env RHETSIM_INSTANCE)
  --scenario NAME   x86-kvm scenario to boot (default: instance.toml [run] scenario)
  --run-id ID       Use a specific run id (default: UTC timestamp)
  --wait            Wait for an already-running instance to finish
  --no-lock         Do not take the per-instance run lock
  --no-big-core     Do not load the configured big-core firmware (K230 K1)
  --platform        Boot the built platform kernel/initramfs
  --distro          Boot the distribution image/kernel declared in [distro]
  --dc1             Emit the v2 host/DPU domain manifest (distro + inner OS)
  --print-manifest-only  Write the run manifest and print its path, do not boot

Run isolation:
  --cpus N          Host CPU limit in cores (e.g. 0.5, 2; overrides [limits] cpus)
  --mem-limit SIZE  Host memory limit (e.g. 512M, 2G; overrides [limits] memory)
  --pids N          Host task limit (overrides [limits] pids)
  --io-weight N     Host cgroup io.weight 1..10000 (overrides [limits] io_weight)
  --no-limits       Ignore [limits] and CLI resource limits for this run
  --cgroup-mode M   auto|direct|systemd (env RHETSIM_CGROUP_MODE)
  --sandbox[=M]     auto|bwrap|oci|none (default: [run] sandbox or none);
                    bare --sandbox means auto; env RHETSIM_SANDBOX
  --no-sandbox      Disable the configured sandbox for this run

Named TCP ports in simulator/config strings use the `{port:NAME}` placeholder
(e.g. socket-listen:127.0.0.1:{port:net}); port allocation is serialized
through workspace/locks/ports.json and recorded in run/sessions/<run-id>/ports.json.
Run metadata (ports.json, pid, limits.json, sandbox.json) lives in the session
directory; the active lease is released when the run exits.

Everything else is passed to rhetsim, e.g. --batch, --steps N, --trace ...,
--no-jit, --log-level debug. Test-driver flags listed in rhetsim:docs/design/cli-ux.md select
bin/rhetsim-test automatically for platform test runs.

The boot mode comes from config/instance.toml ([run] boot, default "platform");
--platform/--distro (or RHETSIM_BOOT) override it. RISC-V distro boots use
[distro] image/kernel/initrd/memory/fdt_addr/append unless a simulator flag or
RHETSIM_* override replaces them, and build materializes the matching OpenSBI
variant as bin/fw_jump.distro.bin. The x86 distro path materializes a run
manifest from [distro] image/kernel/initrd/memory/append, or boots a UEFI
firmware image when [distro] firmware is set (the disk then supplies its own
bootloader); RHETSIM_MANIFEST replaces that manifest entirely.

The platform profile comes from config/instance.toml ([platform] profile) and
build materializes its manifest and DTB in bin/. Artifacts come from
workspace/instances/<name>/bin; override with RHETSIM_BIN, RHETSIM_MANIFEST,
RHETSIM_FIRMWARE, RHETSIM_KERNEL, RHETSIM_INITRD, RHETSIM_DTB.
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --instance) INSTANCE="$2"; shift 2 ;;
        --instance=*) INSTANCE="${1#*=}"; shift ;;
        --scenario) SCENARIO="$2"; shift 2 ;;
        --scenario=*) SCENARIO="${1#*=}"; shift ;;
        --run-id) RUN_ID="$2"; shift 2 ;;
        --run-id=*) RUN_ID="${1#*=}"; shift ;;
        --wait) WAIT_LOCK=1; shift ;;
        --no-lock) NO_LOCK=1; shift ;;
        --no-big-core) NO_BIG_CORE=1; shift ;;
        --platform) BOOT_MODE=platform; shift ;;
        --distro) BOOT_MODE=distro; shift ;;
        --dc1) DC1=1; shift ;;
        --print-manifest-only) PRINT_MANIFEST_ONLY=1; shift ;;
        --cpus|--cpu-limit) CPU_LIMIT="$2"; shift 2 ;;
        --cpus=*|--cpu-limit=*) CPU_LIMIT="${1#*=}"; shift ;;
        --mem-limit|--memory-limit|--mem-max) MEM_LIMIT="$2"; shift 2 ;;
        --mem-limit=*|--memory-limit=*|--mem-max=*) MEM_LIMIT="${1#*=}"; shift ;;
        --pids|--pids-limit|--tasks-max) PIDS_LIMIT="$2"; shift 2 ;;
        --pids=*|--pids-limit=*|--tasks-max=*) PIDS_LIMIT="${1#*=}"; shift ;;
        --io-weight) IO_WEIGHT="$2"; shift 2 ;;
        --io-weight=*) IO_WEIGHT="${1#*=}"; shift ;;
        --no-limits) NO_LIMITS=1; shift ;;
        --cgroup-mode) CGROUP_MODE="$2"; shift 2 ;;
        --cgroup-mode=*) CGROUP_MODE="${1#*=}"; shift ;;
        --sandbox)
            if [ $# -ge 2 ] && [[ "${2:-}" != -* ]]; then
                SANDBOX_MODE="$2"
                shift 2
            else
                SANDBOX_MODE=auto
                shift
            fi
            ;;
        --sandbox=*) SANDBOX_MODE="${1#*=}"; shift ;;
        --no-sandbox) SANDBOX_MODE=none; shift ;;
        --help|-h) usage; exit 0 ;;
        *) PASSTHROUGH+=("$1"); shift ;;
    esac
done

case "$BOOT_MODE" in
    ""|platform|distro) ;;
    *) die "invalid boot mode '$BOOT_MODE' (expected platform or distro)" ;;
esac

validate_instance_name "$INSTANCE"
ws="$(instance_workspace "$INSTANCE")"
[ -d "$ws" ] || die "instance '$INSTANCE' not found; run scripts/instance-create.sh $INSTANCE"
load_instance_env "$INSTANCE"

if [ "$NO_LIMITS" -eq 1 ]; then
    CPU_LIMIT=""
    MEM_LIMIT=""
    PIDS_LIMIT=""
    IO_WEIGHT=""
else
    [ -n "$CPU_LIMIT" ] || CPU_LIMIT="$(instance_config_get "$INSTANCE" limits cpus "")"
    [ -n "$MEM_LIMIT" ] || MEM_LIMIT="$(instance_config_get "$INSTANCE" limits memory "")"
    [ -n "$PIDS_LIMIT" ] || PIDS_LIMIT="$(instance_config_get "$INSTANCE" limits pids "")"
    [ -n "$IO_WEIGHT" ] || IO_WEIGHT="$(instance_config_get "$INSTANCE" limits io_weight "")"
fi

if [ -z "$SANDBOX_MODE" ]; then
    SANDBOX_MODE="$(instance_config_get "$INSTANCE" run sandbox "")"
fi

case "$CGROUP_MODE" in
    ""|auto|direct|systemd) ;;
    *) die "invalid cgroup mode '$CGROUP_MODE' (expected auto, direct or systemd)" ;;
esac
export RHETSIM_CGROUP_MODE="${CGROUP_MODE:-${RHETSIM_CGROUP_MODE:-auto}}"

case "$SANDBOX_MODE" in
    ""|none) SANDBOX_MODE="" ;;
    container|docker|podman) SANDBOX_MODE=oci ;;
    auto|bwrap|oci) ;;
    *) die "invalid sandbox backend '$SANDBOX_MODE' (expected auto, bwrap, oci or none)" ;;
esac

if [ -n "$CPU_LIMIT$MEM_LIMIT$PIDS_LIMIT$IO_WEIGHT" ]; then
    validate_limits=(python3 "$ROOT/scripts/lib/cgroup_exec.py" --validate)
    [ -z "$CPU_LIMIT" ] || validate_limits+=(--cpus "$CPU_LIMIT")
    [ -z "$MEM_LIMIT" ] || validate_limits+=(--memory "$MEM_LIMIT")
    [ -z "$PIDS_LIMIT" ] || validate_limits+=(--pids "$PIDS_LIMIT")
    [ -z "$IO_WEIGHT" ] || validate_limits+=(--io-weight "$IO_WEIGHT")
    "${validate_limits[@]}" >/dev/null
fi

uses_test_driver_flag() {
    local arg name
    for arg in "$@"; do
        name="${arg%%=*}"
        case "$name" in
            --report-json|--report-md|--replay)
                return 0
                ;;
            --k230-perf-report|--k230-perf-label|\
            --k230-ai2d-perf-report|--k230-ai2d-perf-label|\
            --k230-pipeline-perf-report|--k230-pipeline-perf-label|\
            --k230-media-frames|--k230-media-jobs|--k230-pipeline-frames|\
            --k230-ai-stop-at-done|--no-init-early-stop|\
            --child-uart-log|--uart-input|--aux-uart-input|--aux-uart-input-fifo|\
            --uart-input-delay-ms|--aux-uart-input-delay-ms|\
            --uart-input-at|--aux-uart-input-at|--child-uart-input-at|\
            --child-stop-marker|--dump-mem|--dump-mem-bin|--dump-mem-at-ms)
                return 0
                ;;
        esac
    done
    return 1
}

collect_port_names() {
    local text name
    for text in "$@"; do
        [ -n "$text" ] || continue
        while [[ "$text" =~ \{port:([A-Za-z0-9_.-]+)\} ]]; do
            name="${BASH_REMATCH[1]}"
            case " ${PORT_NAMES[*]:-} " in
                *" $name "*) ;;
                *) PORT_NAMES+=("$name") ;;
            esac
            text="${text#*"${BASH_REMATCH[0]}"}"
        done
    done
}

expand_port_value() {
    python3 "$ROOT/scripts/lib/ports.py" expand --file "$session/ports.json" -- "$1" |
        tr -d '\0'
}

default_bin="$ws/bin/rhetsim"
if [ "${#PASSTHROUGH[@]}" -gt 0 ] && uses_test_driver_flag "${PASSTHROUGH[@]}"; then
    default_bin="$ws/bin/rhetsim-test"
fi

machine_type="$(instance_machine_type "$INSTANCE")"
big_core="$(instance_run_big_core "$INSTANCE")"
if [ "$machine_type" = "x86-kvm" ]; then
    export RHETSIM_RISCV_SOC_FIRMWARE="${RHETSIM_RISCV_SOC_FIRMWARE:-$ROOT/software/hetero/firmware/hetero.bin}"
fi
if [ "$machine_type" = "x86-kvm" ] &&
    [ "$(instance_machine_tmux "$INSTANCE")" != "false" ] &&
    [ "${RHETSIM_NO_TMUX:-0}" != "1" ] && [ -t 1 ]; then
    has_batch=0
    for a in "${PASSTHROUGH[@]}"; do
        [ "$a" = "--batch" ] && has_batch=1
    done
    if [ "$has_batch" -eq 0 ]; then
        if tmux_bin="$(resolve_tmux 2>/dev/null)"; then
            exec "$ROOT/scripts/instance-x86-tmux.sh" "$INSTANCE" "${ORIGINAL_ARGS[@]}"
        else
            warn "tmux not found; run scripts/install-tmux-local.sh or install tmux; starting without split view"
        fi
    fi
fi

# K230 dual-console view: CPU0 Linux on UART0, CPU1 RT-Smart on UART3.
if [ "$machine_type" != "x86-kvm" ] && [ "$NO_BIG_CORE" -eq 0 ] &&
    [ -n "$big_core" ] && [ "${RHETSIM_NO_TMUX:-0}" != "1" ] && [ -t 1 ]; then
    has_batch=0
    for a in "${PASSTHROUGH[@]}"; do
        [ "$a" = "--batch" ] && has_batch=1
    done
    if [ "$has_batch" -eq 0 ]; then
        if tmux_bin="$(resolve_tmux 2>/dev/null)"; then
            exec "$ROOT/scripts/instance-k230-tmux.sh" "$INSTANCE" "${ORIGINAL_ARGS[@]}"
        else
            warn "tmux not found; starting with the Linux console only"
        fi
    fi
fi
profile=""
if [ "$machine_type" = "x86-kvm" ]; then
    mkdir -p "$ws/run"
    if [ ! -p "$ws/run/inner-uart.in" ]; then
        rm -f "$ws/run/inner-uart.in"
        mkfifo "$ws/run/inner-uart.in" 2>/dev/null || true
    fi
    scenario="${SCENARIO:-$(instance_run_scenario "$INSTANCE")}"
    BIN="${RHETSIM_BIN:-$default_bin}"
    boot_mode="$BOOT_MODE"
    if [ -z "$boot_mode" ]; then
        boot_mode="$(instance_run_boot "$INSTANCE")"
    fi
    case "$boot_mode" in
        platform|distro) ;;
        *) die "invalid boot mode '$boot_mode' (expected platform or distro)" ;;
    esac
    if [ -n "${RHETSIM_MANIFEST:-}" ]; then
        MANIFEST="$RHETSIM_MANIFEST"
    elif [ "$boot_mode" = "distro" ]; then
        [ -z "$SCENARIO" ] ||
            die "--scenario selects a built x86 scenario; use --platform to boot it"
        MANIFEST="" # materialized from [distro] after the run session exists
    else
        MANIFEST="$ws/bin/scenarios/$scenario.toml"
    fi
    if [ "$boot_mode" = "distro" ] && [ -z "${RHETSIM_MANIFEST:-}" ]; then
        distro_image="$(instance_distro_get "$INSTANCE" image)"
        distro_kernel="$(instance_distro_get "$INSTANCE" kernel)"
        distro_initrd="$(instance_distro_get "$INSTANCE" initrd)"
        distro_firmware="$(instance_distro_get "$INSTANCE" firmware)"
        distro_memory="$(instance_distro_get "$INSTANCE" memory 2G)"
        distro_iommu="$(instance_distro_get "$INSTANCE" iommu)"
        distro_dpu_inner_os="$(instance_distro_get "$INSTANCE" dpu_inner_os)"
        distro_dpu_virtio="$(instance_distro_get "$INSTANCE" dpu_virtio inner)"
        distro_append="$(instance_distro_get "$INSTANCE" append "console=ttyS0 console=hvc0 root=/dev/vda rw init=/bin/bash")"
        distro_net="$(instance_net_backend "$INSTANCE")"
        [ -n "$distro_image" ] || die "boot=distro requires [distro] image"
        require_file "$distro_image"
        distro_image="$(instance_stage_distro_image "$ws" "$distro_image")"
        if [ -n "$distro_firmware" ]; then
            require_file "$distro_firmware"
        else
            [ -n "$distro_kernel" ] ||
                die "boot=distro requires [distro] kernel or [distro] firmware"
            require_file "$distro_kernel"
            [ -z "$distro_initrd" ] || require_file "$distro_initrd"
        fi
        dpu_inner_os=""
        dpu_uart_log=""
        dpu_uart_input=""
        if [ -n "$distro_dpu_inner_os" ]; then
            case "$distro_dpu_inner_os" in
                /*) dpu_inner_os="$distro_dpu_inner_os" ;;
                *) dpu_inner_os="$ws/bin/inner-os/$distro_dpu_inner_os" ;;
            esac
            [ -d "$dpu_inner_os" ] ||
                die "DPU inner OS bundle not found: $dpu_inner_os (run ./run.sh build $INSTANCE)"
            case "$distro_dpu_virtio" in
                ""|inner|blk|virtio_blk|none) ;;
                *) die "invalid [distro] dpu_virtio '$distro_dpu_virtio' (expected inner, blk or none)" ;;
            esac
            dpu_uart_log="$ws/logs/inner-uart.log"
            dpu_uart_input="$ws/run/inner-uart.in"
            mkdir -p "$ws/logs" "$ws/run"
            touch "$dpu_uart_log"
            if [ ! -p "$dpu_uart_input" ]; then
                rm -f "$dpu_uart_input"
                mkfifo "$dpu_uart_input"
            fi
        fi
    fi
    require_file "$BIN"
    [ -z "$MANIFEST" ] || require_file "$MANIFEST"
    [ -x "$BIN" ] || die "simulator is not executable: $BIN"
else
    [ -z "$SCENARIO" ] || die "--scenario is only supported by x86-kvm instances"
    profile="$(instance_platform_profile "$INSTANCE")"
    platform_stem "$profile" >/dev/null
    manifest_name="$(instance_platform_manifest_name "$INSTANCE")"
    dtb_name="$(instance_platform_dtb_name "$INSTANCE")"

    BIN="${RHETSIM_BIN:-$default_bin}"
    # build materializes the selected profile in bin/; older instances still have
    # their manifest under config/. An explicit RHETSIM_MANIFEST is always honored.
    if [ -n "${RHETSIM_MANIFEST:-}" ]; then
        MANIFEST="$RHETSIM_MANIFEST"
    elif [ -f "$ws/bin/$manifest_name" ]; then
        MANIFEST="$ws/bin/$manifest_name"
    else
        MANIFEST="$ws/config/$manifest_name"
    fi
    boot_mode="$BOOT_MODE"
    if [ -z "$boot_mode" ]; then
        boot_mode="$(instance_run_boot "$INSTANCE")"
    fi
    case "$boot_mode" in
        platform|distro) ;;
        *) die "invalid boot mode '$boot_mode' (expected platform or distro)" ;;
    esac

    # [run] big_core defaults the CPU1 firmware; an explicit simulator flag
    # wins and --no-big-core suppresses it (K1 keeps the little-core stub).
    if [ "$boot_mode" = "platform" ] && [ "$NO_BIG_CORE" -eq 0 ] && [ -n "$big_core" ]; then
        has_big_core=0
        for a in "${PASSTHROUGH[@]}"; do
            case "$a" in
                --big-core-firmware|--big-core-firmware=*) has_big_core=1 ;;
            esac
        done
        if [ "$has_big_core" -eq 0 ]; then
            big_core_path="$ws/bin/$big_core"
            if [ -f "$big_core_path" ]; then
                run_args+=(--big-core-firmware "$big_core_path")
            else
                warn "big-core firmware '$big_core' not found; run ./run.sh build $INSTANCE"
            fi
        fi
    fi

    # [run] max_reboots is a default; an explicit simulator flag wins.
    has_reboots=0
    for a in "${PASSTHROUGH[@]}"; do
        case "$a" in
            --max-reboots|--max-reboots=*) has_reboots=1 ;;
        esac
    done
    max_reboots="$(instance_run_max_reboots "$INSTANCE")"
    if [ "$has_reboots" -eq 0 ] && [ -n "$max_reboots" ]; then
        run_args+=(--max-reboots "$max_reboots")
    fi

    # [net] selects one NIC on virtio-mmio or virtio-pci; any explicit NIC flag
    # on the command line disables the configured default.
    has_net=0
    for a in "${PASSTHROUGH[@]}"; do
        case "$a" in
            --virtio-net|--virtio-net=*|--pci-virtio-net|--pci-virtio-net=*) has_net=1 ;;
            --net-backend|--net-backend=*|--pci-net-backend|--pci-net-backend=*) has_net=1 ;;
        esac
    done
    net_backend="$(instance_net_backend "$INSTANCE")"
    if [ "$has_net" -eq 0 ] && [ -n "$net_backend" ]; then
        net_transport="$(instance_net_transport "$INSTANCE")"
        case "$net_transport" in
            mmio) run_args+=(--virtio-net --net-backend "$net_backend") ;;
            pci) run_args+=(--pci-virtio-net --pci-net-backend "$net_backend") ;;
            *) die "invalid [net] transport '$net_transport' (expected mmio or pci)" ;;
        esac
    fi

    if [ "$boot_mode" = "distro" ]; then
        distro_image="$(instance_distro_get "$INSTANCE" image)"
        distro_kernel="$(instance_distro_get "$INSTANCE" kernel)"
        distro_initrd="$(instance_distro_get "$INSTANCE" initrd)"
        distro_firmware="$(instance_distro_get "$INSTANCE" firmware)"
        distro_memory="$(instance_distro_get "$INSTANCE" memory 2G)"
        distro_fdt_addr="$(instance_distro_get "$INSTANCE" fdt_addr 0x90000000)"
        distro_append="$(instance_distro_get "$INSTANCE" append "console=ttyS0 earlycon=sbi root=/dev/vda1 rw rootwait init=/bin/bash")"
        distro_transport="$(instance_distro_transport "$INSTANCE")"
        case "$distro_transport" in
            mmio) disk_flag="--virtio-blk" ;;
            pci) disk_flag="--pci-virtio-blk" ;;
            *) die "invalid [distro] transport '$distro_transport' (expected mmio or pci)" ;;
        esac
        [ -n "$distro_image" ] || die "instance '$INSTANCE' selects boot=distro but [distro] image is empty"
        [ -n "$distro_kernel" ] || die "instance '$INSTANCE' selects boot=distro but [distro] kernel is empty"
        distro_image="$(instance_stage_distro_image "$ws" "$distro_image")"

        FIRMWARE="${RHETSIM_FIRMWARE:-$ws/bin/fw_jump.distro.bin}"
        KERNEL="${RHETSIM_KERNEL:-$distro_kernel}"
        # fdt_addr is compiled into the firmware; refuse a stale build.
        if [ -z "${RHETSIM_FIRMWARE:-}" ]; then
            fw_real="$(readlink -f "$FIRMWARE" 2>/dev/null || true)"
            fw_manifest="$(dirname "$fw_real")/manifest.txt"
            if [ -n "$fw_real" ] && [ -f "$fw_manifest" ]; then
                built_fdt="$(sed -n 's/^fw_jump_fdt_addr=//p' "$fw_manifest" | head -n1)"
                if [ -n "$built_fdt" ] && [ "$built_fdt" != "$distro_fdt_addr" ]; then
                    die "fw_jump.distro.bin was built with FW_JUMP_FDT_ADDR=$built_fdt but [distro] fdt_addr=$distro_fdt_addr; run ./run.sh build $INSTANCE"
                fi
            fi
        fi
        # An explicitly empty RHETSIM_INITRD boots without an initrd.
        if [ -n "${RHETSIM_INITRD+x}" ]; then
            INITRD="$RHETSIM_INITRD"
        else
            INITRD="$distro_initrd"
        fi

        # [distro] values are defaults; explicit simulator flags win.
        has_memory=0 has_disk=0 has_dtb=0 has_append=0
        for a in "${PASSTHROUGH[@]}"; do
            case "$a" in
                --memory|--memory=*|-m|-m=*) has_memory=1 ;;
                --virtio-blk|--virtio-blk=*|--pci-virtio-blk|--pci-virtio-blk=*) has_disk=1 ;;
                --dtb-addr|--dtb-addr=*) has_dtb=1 ;;
                --append|--append=*|-append) has_append=1 ;;
            esac
        done
        [ "$has_memory" -eq 1 ] || distro_args+=(--memory "$distro_memory")
        [ "$has_disk" -eq 1 ] || distro_args+=("$disk_flag" "$distro_image")
        [ "$has_dtb" -eq 1 ] || distro_args+=(--dtb-addr "$distro_fdt_addr")
        [ "$has_append" -eq 1 ] || distro_args+=(--append "$distro_append")
    else
        FIRMWARE="${RHETSIM_FIRMWARE:-$ws/bin/fw_jump.bin}"
        KERNEL="${RHETSIM_KERNEL:-$ws/bin/Image}"
        # An explicitly empty RHETSIM_INITRD boots without an initrd (for
        # distribution kernels with built-in virtio/ext4 that mount the root disk).
        INITRD="${RHETSIM_INITRD-$ws/bin/initramfs.cpio}"
    fi
    DTB="${RHETSIM_DTB:-$ws/bin/$dtb_name}"

    # Refuse to boot a stale platform selection; explicit overrides are allowed.
    built_profile="$(instance_built_profile "$INSTANCE")"
    if [ -n "$built_profile" ] && [ "$built_profile" != "$profile" ] &&
        [ -z "${RHETSIM_MANIFEST:-}" ] && [ -z "${RHETSIM_DTB:-}" ]; then
        die "instance '$INSTANCE' was built for profile '$built_profile' but config selects '$profile'; run ./run.sh build $INSTANCE"
    fi

    if [ "$PRINT_MANIFEST_ONLY" -eq 0 ]; then
        for f in "$BIN" "$MANIFEST" "$FIRMWARE" "$KERNEL" "$DTB"; do
            require_file "$f"
        done
        [ -z "$INITRD" ] || require_file "$INITRD"
        if [ "$boot_mode" = "distro" ]; then
            require_file "$distro_image"
        fi
        [ -x "$BIN" ] || die "simulator is not executable: $BIN"
    fi
fi

if [ "$NO_LOCK" -eq 0 ]; then
    exec 9>"$ws/run/lock"
    if [ "$WAIT_LOCK" -eq 1 ]; then
        flock 9
    else
        flock -n 9 || die "instance '$INSTANCE' is already running (use --wait or --no-lock)"
    fi
fi

RUN_ID="${RUN_ID:-$(new_run_id)}"
session="$ws/run/sessions/$RUN_ID"
logdir="$ws/logs/$RUN_ID"
mkdir -p "$session" "$logdir"
ln -sfn "$RUN_ID" "$ws/logs/latest"

PORT_NAMES=()
collect_port_names "${PASSTHROUGH[@]}" "${run_args[@]}" "${distro_args[@]}" \
    "${net_backend:-}" "${distro_net:-}" "${RHETSIM_ARGS:-}"
alloc_cmd=(python3 "$ROOT/scripts/lib/ports.py" allocate
    --locks-dir "$LOCKS_DIR" --instance "$INSTANCE" --run-id "$RUN_ID"
    --pid "$$" --output "$session/ports.json" --latest-output "$ws/run/ports.json")
for port_name in "${PORT_NAMES[@]}"; do
    alloc_cmd+=(--name "$port_name")
done
"${alloc_cmd[@]}"
PORTS_LEASED=1
printf '%s\n' "$$" > "$session/pid"
printf '%s\n' "$$" > "$ws/run/pid"

cleanup_run() {
    if [ "$PORTS_LEASED" -eq 1 ]; then
        python3 "$ROOT/scripts/lib/ports.py" release --locks-dir "$LOCKS_DIR" \
            --instance "$INSTANCE" --run-id "$RUN_ID" >/dev/null 2>&1 || true
        PORTS_LEASED=0
    fi
}
trap cleanup_run EXIT

while IFS='=' read -r port_env_key port_env_value; do
    [ -n "$port_env_key" ] && export "$port_env_key=$port_env_value"
done < <(python3 "$ROOT/scripts/lib/ports.py" expand --file "$session/ports.json" --env)
export RHETSIM_PORTS_FILE="$session/ports.json"

if [ "${#PORT_NAMES[@]}" -gt 0 ]; then
    mapfile -d '' PASSTHROUGH < <(python3 "$ROOT/scripts/lib/ports.py" expand \
        --file "$session/ports.json" -- "${PASSTHROUGH[@]}")
    mapfile -d '' run_args < <(python3 "$ROOT/scripts/lib/ports.py" expand \
        --file "$session/ports.json" -- "${run_args[@]}")
    mapfile -d '' distro_args < <(python3 "$ROOT/scripts/lib/ports.py" expand \
        --file "$session/ports.json" -- "${distro_args[@]}")
    if [ -n "${net_backend:-}" ]; then
        net_backend="$(expand_port_value "$net_backend")"
    fi
    if [ -n "${distro_net:-}" ]; then
        distro_net="$(expand_port_value "$distro_net")"
    fi
fi

if [ "$machine_type" = "x86-kvm" ] && [ -z "$MANIFEST" ]; then
    MANIFEST="$session/manifest.toml"
    x86_machine_manifest=""
    if [ "$DC1" -ne 1 ]; then
        if [ -f "$ws/bin/machine.toml" ]; then
            x86_machine_manifest="$ws/bin/machine.toml"
        elif [ -f "$ws/config/machine.toml" ]; then
            x86_machine_manifest="$ws/config/machine.toml"
        fi
    fi
    python3 - "$MANIFEST" "$distro_kernel" "$distro_initrd" "$distro_image" \
        "$distro_firmware" "$distro_memory" "$distro_append" "$distro_net" \
        "$distro_iommu" "$dpu_inner_os" "$distro_dpu_virtio" "$dpu_uart_log" \
        "$dpu_uart_input" "$DC1" "$x86_machine_manifest" <<'PY'
import json
import re
import sys

(path, kernel, initrd, image, firmware, memory, append, net, iommu, dpu_inner_os,
 dpu_virtio, dpu_uart_log, dpu_uart_input, dc1, machine_manifest) = sys.argv[1:]
match = re.fullmatch(r"\s*(\d+)\s*([KMG]?)i?B?\s*", memory, re.IGNORECASE)
if not match:
    raise SystemExit(f"invalid [distro] memory size: {memory!r}")
value = int(match.group(1))
unit = match.group(2).upper()
factors = {"": 1024 * 1024, "K": 1024, "M": 1024 * 1024, "G": 1024 * 1024 * 1024}
memory_size = value * factors[unit]

dpu_mode = dpu_virtio.strip().lower()
if dpu_mode not in ("", "none", "inner", "blk", "virtio_blk"):
    raise SystemExit(f"invalid [distro] dpu_virtio: {dpu_virtio!r}")

boot = [
    'route = "platform"',
    f"memory = {{ size = {memory_size} }}",
    "console = true",
]
if firmware:
    boot.extend(
        [
            f"firmware = {json.dumps(firmware)}",
            # Firmware boot makes many I/O exits; the run budget bounds it.
            "max_exits = 0",
        ]
    )
else:
    boot.extend(
        [
            f"append = {json.dumps(append)}",
            f"kernel = {json.dumps(kernel)}",
        ]
    )
    if initrd:
        boot.append(f"initrd = {json.dumps(initrd)}")
iommu_on = iommu.strip().lower() in ("1", "true", "yes", "on")
device_units = []
connections = []
next_gsi = 16

def add_device(uid, kind, extra=()):
    global next_gsi
    device_units.append((uid, kind, [("host", "cpu0")] + list(extra)))
    connections.append((uid, next_gsi))
    next_gsi += 1

def device_lines(prefix, trailing_units=()):
    lines = []
    for uid, kind, config in device_units:
        lines.extend(
            [
                "",
                f"[[{prefix}units]]",
                f'id = "{uid}"',
                f'kind = "{kind}"',
                "",
                f"[{prefix}units.config]",
            ]
        )
        for key, value in config:
            lines.append(f"{key} = {json.dumps(value)}")
    lines.extend(trailing_units)
    if connections:
        lines.extend(["", f"[[{prefix}buses]]", 'kind = "irq"', 'id = "pci-irq"'])
        for uid, irq in connections:
            lines.extend(
                [
                    f"[[{prefix}buses.connections]]",
                    f'from = "{uid}"',
                    'to = "cpu0"',
                    'port = "irq"',
                    f"irq = {irq}",
                ]
            )
    return lines

def dpu_config():
    config = [("host", "cpu0")]
    if dpu_inner_os:
        config.extend(
            [
                ("inner_os", dpu_inner_os),
                ("inner_uart_log", dpu_uart_log),
                ("inner_uart_input", dpu_uart_input),
            ]
        )
        if dpu_mode == "inner":
            config.append(("virtio_inner", True))
        elif dpu_mode in ("blk", "virtio_blk"):
            config.append(("virtio_blk", True))
    return config

def dpu_unit_lines(prefix):
    if not dpu_inner_os:
        return []
    lines = [
        "",
        f"[[{prefix}units]]",
        'id = "dpu"',
        'kind = "rhetsim-dpu-sapphire"',
        "",
        f"[{prefix}units.config]",
    ]
    for key, value in dpu_config():
        lines.append(f"{key} = {json.dumps(value)}")
    return lines

add_device("virtio-blk0", "rhetsim-io-virtio-blk-pci", [("backend", "file"), ("path", image)])
if iommu_on:
    add_device("virtio-iommu0", "rhetsim-io-virtio-iommu-pci")
iommu_binding = [("iommu", "virtio-iommu0")] if iommu_on else []
if not firmware:
    # The built platform shell relocates to hvc0; UEFI guests use COM1.
    add_device("virtio-console0", "rhetsim-io-virtio-console-pci", iommu_binding)
add_device("virtio-rng0", "rhetsim-io-virtio-rng-pci", iommu_binding)
if net:
    add_device(
        "virtio-net0",
        "rhetsim-io-virtio-net-pci",
        [("backend", net)] + iommu_binding,
    )

cpu_config = ["harts = 1"]

if dc1 != "1" and machine_manifest:
    lines = [
        f"extends = {json.dumps(machine_manifest)}",
        'name = "x86-kvm-distro"',
        "",
        "[[devices]]",
        'name = "x86-kvm-distro-devices"',
    ]
    units = list(device_units)
    if dpu_inner_os:
        units.append(("dpu", "rhetsim-dpu-sapphire", dpu_config()))
    for uid, kind, config in units:
        lines.extend(
            [
                "",
                "[[devices.units]]",
                f"id = {json.dumps(uid)}",
                f"kind = {json.dumps(kind)}",
                "",
                "[devices.units.config]",
            ]
        )
        for key, value in config:
            lines.append(f"{key} = {json.dumps(value)}")
    if connections:
        lines.extend(["", "[[devices.buses]]", 'kind = "irq"', 'id = "pci-irq"'])
        for uid, irq in connections:
            lines.extend(
                [
                    "",
                    "[[devices.buses.connections]]",
                    f"from = {json.dumps(uid)}",
                    'to = "cpu0"',
                    'port = "irq"',
                    f"irq = {irq}",
                ]
            )
    lines.extend(["", "[boot]"])
    lines.extend(boot)
elif dc1 != "1":
    lines = [
        'name = "x86-kvm-distro"',
        "",
        "[boot]",
    ]
    lines.extend(boot)
    lines.extend(
        [
            "",
            "[[units]]",
            'id = "cpu0"',
            'kind = "rhetsim-cpu-x86"',
            'backend = "kvm"',
            "",
            "[units.config]",
        ]
    )
    lines.extend(cpu_config)
    lines.extend(device_lines("", dpu_unit_lines("")))
else:
    if not dpu_inner_os:
        raise SystemExit("--dc1 requires [distro] dpu_inner_os (the inner Linux bundle)")
    lines = [
        "schema_version = 2",
        'name = "x86-kvm-dpu-dc1"',
        "",
        "[boot]",
    ]
    lines.extend(boot)
    lines.extend(
        [
            "",
            "[[domains]]",
            'id = "root"',
            'execution = { local = "host_driven" }',
            "",
            "[[domains.units]]",
            'id = "cpu0"',
            'kind = "rhetsim-cpu-x86"',
            'backend = "kvm"',
            "",
            "[domains.units.config]",
        ]
    )
    lines.extend(cpu_config)
    lines.extend(device_lines("domains.", dpu_unit_lines("domains.")))
with open(path, "w", encoding="utf-8") as handle:
    handle.write("\n".join(lines))
PY
    require_file "$MANIFEST"
    log "x86 distro manifest: $MANIFEST"
fi

if [ "$PRINT_MANIFEST_ONLY" -eq 1 ]; then
    echo "$MANIFEST"
    exit 0
fi

cd "$ROOT"

batch=0
for a in "${PASSTHROUGH[@]}"; do
    [ "$a" = "--batch" ] && batch=1
done

if [ "$machine_type" = "x86-kvm" ]; then
    has_time=0
    for a in "${PASSTHROUGH[@]}"; do
        case "$a" in
            --time|--time=*) has_time=1 ;;
        esac
    done
    cmd=("$BIN" "$MANIFEST" -nographic)
    [ "$has_time" -eq 1 ] || cmd+=(--time "$(instance_run_time_ns "$INSTANCE")")
    max_reboots="$(instance_run_max_reboots "$INSTANCE")"
    if [ -n "$max_reboots" ]; then
        has_reboots=0
        for a in "${PASSTHROUGH[@]}"; do
            case "$a" in
                --max-reboots|--max-reboots=*) has_reboots=1 ;;
            esac
        done
        [ "$has_reboots" -eq 1 ] || cmd+=(--max-reboots "$max_reboots")
    fi
else
    cmd=("$BIN" "$MANIFEST" --firmware "$FIRMWARE" --kernel "$KERNEL" --dtb "$DTB")
    if [ "$boot_mode" = "distro" ]; then
        # Always pass --initrd (possibly empty) so a manifest default cannot
        # pull the platform initramfs into a distribution boot.
        cmd+=(--initrd "$INITRD")
    elif [ -n "$INITRD" ]; then
        cmd+=(--initrd "$INITRD")
    fi
    [ ${#distro_args[@]} -eq 0 ] || cmd+=("${distro_args[@]}")
    [ ${#run_args[@]} -eq 0 ] || cmd+=("${run_args[@]}")
    if [ "$batch" -eq 1 ]; then
        has_uart=0 has_logfile=0 has_trace=0 has_tracefile=0
        for a in "${PASSTHROUGH[@]}"; do
            case "$a" in
                --uart-log|--uart-log=*) has_uart=1 ;;
                --log-file|--log-file=*) has_logfile=1 ;;
                --trace-file|--trace-file=*) has_tracefile=1 ;;
                --trace|--trace=*) has_trace=1 ;;
            esac
        done
        [ "$has_uart" -eq 0 ] && cmd+=(--uart-log "$logdir/uart.log")
        [ "$has_logfile" -eq 0 ] && cmd+=(--log-file "$logdir/sim.log")
        [ "$has_trace" -eq 1 ] && [ "$has_tracefile" -eq 0 ] && cmd+=(--trace-file "$logdir/trace.log")
    fi
fi

if [ -n "${RHETSIM_ARGS:-}" ]; then
    read -r -a extra_args <<< "$RHETSIM_ARGS"
    if [ "${#PORT_NAMES[@]}" -gt 0 ]; then
        mapfile -d '' extra_args < <(python3 "$ROOT/scripts/lib/ports.py" expand \
            --file "$session/ports.json" -- "${extra_args[@]}")
    fi
    cmd+=("${extra_args[@]}")
fi
if [ "$machine_type" = "x86-kvm" ]; then
    # --batch selects the runner's log redirection; it is not a manifest-mode
    # simulator option.
    filtered=()
    for a in "${PASSTHROUGH[@]}"; do
        [ "$a" = "--batch" ] || filtered+=("$a")
    done
    cmd+=("${filtered[@]}")
else
    cmd+=("${PASSTHROUGH[@]}")
fi

sim_cmd=("${cmd[@]}")
limit_flags=()
[ -z "$CPU_LIMIT" ] || limit_flags+=(--cpus "$CPU_LIMIT")
[ -z "$MEM_LIMIT" ] || limit_flags+=(--memory "$MEM_LIMIT")
[ -z "$PIDS_LIMIT" ] || limit_flags+=(--pids "$PIDS_LIMIT")
[ -z "$IO_WEIGHT" ] || limit_flags+=(--io-weight "$IO_WEIGHT")

sandbox_mode="$SANDBOX_MODE"
if [ -n "$sandbox_mode" ]; then
    case "$sandbox_mode" in
        auto)
            if command -v bwrap >/dev/null 2>&1; then
                sandbox_mode=bwrap
            elif { [ -n "${CONTAINER_RUNTIME:-}" ] && command -v "$CONTAINER_RUNTIME" >/dev/null 2>&1; } ||
                command -v docker >/dev/null 2>&1 || command -v podman >/dev/null 2>&1; then
                sandbox_mode=oci
            else
                die "sandbox=auto requested but neither bubblewrap nor docker/podman is available"
            fi
            ;;
        bwrap)
            command -v bwrap >/dev/null 2>&1 || die "sandbox=bwrap requested but bwrap is not installed"
            ;;
        oci)
            if [ -n "${CONTAINER_RUNTIME:-}" ]; then
                command -v "$CONTAINER_RUNTIME" >/dev/null 2>&1 ||
                    die "container runtime '$CONTAINER_RUNTIME' not found"
            else
                command -v docker >/dev/null 2>&1 || command -v podman >/dev/null 2>&1 ||
                    die "sandbox=oci requested but neither docker nor podman is installed"
            fi
            ;;
    esac
fi

if [ -n "$sandbox_mode" ]; then
    sandbox_args=("$ROOT/scripts/sandbox-exec.sh" --backend "$sandbox_mode"
        --meta "$session/sandbox.json")
    if [ "$sandbox_mode" = "oci" ] && [ ${#limit_flags[@]} -gt 0 ]; then
        sandbox_args+=("${limit_flags[@]}" --limits-meta "$session/limits.json")
    fi
    sandbox_args+=(-- "${cmd[@]}")
    cmd=("${sandbox_args[@]}")
fi
if [ ${#limit_flags[@]} -gt 0 ] && [ "$sandbox_mode" != "oci" ]; then
    cgroup_cmd=(python3 "$ROOT/scripts/lib/cgroup_exec.py"
        --instance "$INSTANCE" --run-id "$RUN_ID" --meta "$session/limits.json")
    [ -z "$CGROUP_MODE" ] || cgroup_cmd+=(--mode "$CGROUP_MODE")
    cgroup_cmd+=("${limit_flags[@]}" -- "${cmd[@]}")
    cmd=("${cgroup_cmd[@]}")
fi

python3 - "$session/run.json" "$INSTANCE" "$RUN_ID" "$ROOT" "$session/ports.json" \
    "$$" "$sandbox_mode" "$CPU_LIMIT" "$MEM_LIMIT" "$PIDS_LIMIT" "$IO_WEIGHT" "$batch" \
    "${sim_cmd[@]}" <<'PY'
import datetime
import json
import os
import sys

(path, instance, run_id, cwd, ports_path, pid, sandbox, cpus, memory, pids,
 io_weight, batch, *argv) = sys.argv[1:]
ports = {}
if os.path.exists(ports_path):
    with open(ports_path, encoding="utf-8") as fh:
        ports = json.load(fh).get("ports", {})
limits = {
    key: value
    for key, value in (
        ("cpus", cpus),
        ("memory", memory),
        ("pids", pids),
        ("io_weight", io_weight),
    )
    if value
}
payload = {
    "instance": instance,
    "run_id": run_id,
    "cwd": cwd,
    "pid": int(pid),
    "argv": argv,
    "batch": bool(int(batch)),
    "ports": ports,
    "limits": limits,
    "sandbox": sandbox or None,
    "started_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
}
with open(path, "w", encoding="utf-8") as f:
    json.dump(payload, f, indent=2)
    f.write("\n")
PY

if [ "$machine_type" = "x86-kvm" ]; then
    if [ -n "${RHETSIM_MANIFEST:-}" ]; then
        log "instance=$INSTANCE machine=x86-kvm manifest=$MANIFEST run_id=$RUN_ID"
    elif [ "$boot_mode" = "distro" ]; then
        log "instance=$INSTANCE machine=x86-kvm boot=distro run_id=$RUN_ID"
    else
        log "instance=$INSTANCE machine=x86-kvm boot=$boot_mode scenario=$scenario run_id=$RUN_ID"
    fi
else
    effective_profile="$profile"
    if [ -n "${RHETSIM_MANIFEST:-}" ] || [ -n "${RHETSIM_DTB:-}" ]; then
        effective_profile="override"
    fi
    log "instance=$INSTANCE profile=$effective_profile boot=$boot_mode run_id=$RUN_ID"
    if [ "$batch" -eq 1 ]; then
        log "uart log: $logdir/uart.log"
    fi
fi
if [ "${#PORT_NAMES[@]}" -gt 0 ]; then
    log "ports: $session/ports.json"
fi
if [ -n "$sandbox_mode" ]; then
    log "sandbox: $sandbox_mode"
fi
if [ ${#limit_flags[@]} -gt 0 ]; then
    log "limits: $session/limits.json (cpus=${CPU_LIMIT:-unset} memory=${MEM_LIMIT:-unset} pids=${PIDS_LIMIT:-unset} io_weight=${IO_WEIGHT:-unset})"
fi

set +e
if [ "$machine_type" = "x86-kvm" ] && [ "$batch" -eq 1 ]; then
    "${cmd[@]}" > "$logdir/uart.log" 2> "$logdir/sim.log"
else
    "${cmd[@]}"
fi
rc=$?
set -e

python3 - "$session/run.json" "$rc" <<'PY'
import datetime
import json
import sys

path, code = sys.argv[1], int(sys.argv[2])
with open(path, encoding="utf-8") as f:
    payload = json.load(f)
payload["exit_code"] = code
payload["ended_at"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
with open(path, "w", encoding="utf-8") as f:
    json.dump(payload, f, indent=2)
    f.write("\n")
PY

if [ "$rc" -ne 0 ]; then
    warn "simulator exited with code $rc"
    if [ "$batch" -eq 1 ]; then
        warn "see $logdir/uart.log and $logdir/sim.log"
    fi
fi
exit "$rc"
