#!/usr/bin/env bash
# Build (or reuse) the cached ARM64 Linux Image + minimal initramfs and run the
# generic-platform ARM64 Linux boot integration tests (1-hart and 2-hart SMP).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${DEFAULT_INSTANCE}"
KERNEL="${RHETSIM_ARM64_KERNEL:-}"
INITRD="${RHETSIM_ARM64_INITRD:-}"
PASSTHROUGH=()
while [ $# -gt 0 ]; do
    case "$1" in
        --instance) INSTANCE="$2"; shift 2 ;;
        --instance=*) INSTANCE="${1#*=}"; shift ;;
        --kernel) KERNEL="$2"; shift 2 ;;
        --kernel=*) KERNEL="${1#*=}"; shift ;;
        --initrd) INITRD="$2"; shift 2 ;;
        --initrd=*) INITRD="${1#*=}"; shift ;;
        --) shift; PASSTHROUGH=("$@"); break ;;
        --help|-h)
            echo "usage: $0 [--instance NAME] [--kernel FILE] [--initrd FILE] [-- cargo-test-args...]"
            echo "  Builds the pinned ARM64 Linux Image and minimal initramfs when not provided."
            exit 0
            ;;
        *) die "unknown argument: $1 (use -- before cargo test args)" ;;
    esac
done

validate_instance_name "$INSTANCE"
ws="$(instance_workspace "$INSTANCE")"
src="${RHETSIM_SRC:-}"
if [ -z "$src" ]; then
    if [ -d "$ws/src/rhetsim" ]; then
        src="$ws/src/rhetsim"
    else
        src="$REPOS_DIR/rhetsim"
    fi
fi
require_file "$src/Cargo.toml"
require_cmd cargo

if [ -z "$KERNEL" ]; then
    KERNEL="$("$ROOT/scripts/build-arm64-kernel.sh" | tail -n1)"
fi
if [ -z "$INITRD" ]; then
    INITRD="$("$ROOT/scripts/build-arm64-initramfs.sh" | tail -n1)"
fi
require_file "$KERNEL"
require_file "$INITRD"

export RHETSIM_ARM64_KERNEL="$KERNEL"
export RHETSIM_ARM64_INITRD="$INITRD"
export RHETSIM_REQUIRE_ARM64=1

log "running ARM64 Linux manifest/dry-run test under D2-A boot defer (kernel=$KERNEL, initrd=$INITRD)"
if [ ${#PASSTHROUGH[@]} -gt 0 ]; then
    cargo test --manifest-path "$src/Cargo.toml" \
        -p rhetsim-tests --test cli-arm_linux_boot -- "${PASSTHROUGH[@]}"
else
    cargo test --manifest-path "$src/Cargo.toml" \
        -p rhetsim-tests --test cli-arm_linux_boot
fi
