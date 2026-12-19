#!/usr/bin/env bash
# Build the AArch64 Linux Image for the generic ARM64 platform boot test.
#
# The kernel is built without an embedded initramfs; the minimal initramfs is
# supplied as an external initrd. The cached Image lives under
# workspace/shared/build/linux-arm64/<build-id>/.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"
# shellcheck source=scripts/lib/patches.sh
source "$ROOT/scripts/lib/patches.sh"

CONFIG="$ENV_DIR/configs/linux/arm64-virt.config"
PATCH_DIRS=()
TOOLCHAIN_DIR="${ARM64_TOOLCHAIN_DIR:-}"
while [ $# -gt 0 ]; do
    case "$1" in
        --config) CONFIG="$2"; shift 2 ;;
        --config=*) CONFIG="${1#*=}"; shift ;;
        --patch-dir) PATCH_DIRS+=("$2"); shift 2 ;;
        --patch-dir=*) PATCH_DIRS+=("${1#*=}"); shift ;;
        --toolchain) TOOLCHAIN_DIR="$2"; shift 2 ;;
        --toolchain=*) TOOLCHAIN_DIR="${1#*=}"; shift ;;
        --help|-h)
            echo "usage: $0 [--config FILE] [--patch-dir DIR ...] [--toolchain DIR]"
            echo "  Builds Linux arm64 Image without an embedded initramfs."
            exit 0
            ;;
        *) die "unknown argument: $1" ;;
    esac
done

require_file "$CONFIG"
LINUX_SRC="${LINUX_SRC:-$REPOS_DIR/software/linux}"
require_dir "$LINUX_SRC"
if [ -e "$LINUX_SRC/.config" ]; then
    die "Linux source tree has an in-tree .config; out-of-tree builds require a clean clone/worktree"
fi
require_cmd make
require_cmd git

if [ -n "$TOOLCHAIN_DIR" ]; then
    ARM64_TOOLCHAIN_DIR="$TOOLCHAIN_DIR" "$ROOT/scripts/setup-arm64-toolchain.sh" >/dev/null
    tc_root="$TOOLCHAIN_DIR"
else
    tc_root="$("$ROOT/scripts/setup-arm64-toolchain.sh" | tail -n1)"
fi
tc_root="$(readlink -f -- "$tc_root")"
require_file "$tc_root/usr/bin/aarch64-linux-gnu-gcc"
require_file "$tc_root/usr/bin/aarch64-linux-gnu-ld"
cross="$tc_root/usr/bin/aarch64-linux-gnu-"

export PATH="$tc_root/usr/bin:$PATH"
export LD_LIBRARY_PATH="$tc_root/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
compiler_version="$("$tc_root/usr/bin/aarch64-linux-gnu-gcc" --version | head -n1)"

commit="$(git -C "$LINUX_SRC" rev-parse HEAD)"
patch_sig="$(patch_signature "${PATCH_DIRS[@]}")"
if [ "$patch_sig" = "none" ]; then
    build_id="$(make_build_id "$commit" "$(sha256_of "$CONFIG")" "$compiler_version" arm64)"
else
    build_id="$(make_build_id "$commit" "$(sha256_of "$CONFIG")" "$compiler_version" "$patch_sig" arm64)"
fi
out="$SHARED_DIR/build/linux-arm64/$build_id"
artifact="$out/Image"

if [ -f "$artifact" ]; then
    log "arm64 kernel cached: $artifact"
    printf '%s\n' "$artifact"
    exit 0
fi

prepare_patched_source linux "$LINUX_SRC" "$commit" "${PATCH_DIRS[@]}"
build_src="$PATCHED_SOURCE"
log "building Linux arm64 Image ($build_id)"
rm -rf "$out/build"
mkdir -p "$out/build"
cp "$CONFIG" "$out/build/.config"

make -C "$build_src" O="$out/build" ARCH=arm64 CROSS_COMPILE="$cross" olddefconfig
make -C "$build_src" O="$out/build" ARCH=arm64 CROSS_COMPILE="$cross" -j"$(nproc)" Image

cp "$out/build/arch/arm64/boot/Image" "$artifact"
cp "$out/build/.config" "$out/kernel.config"
{
    echo "component=linux"
    echo "arch=arm64"
    echo "commit=$commit"
    echo "build_id=$build_id"
    echo "patches=$patch_sig"
    echo "config=$CONFIG"
    echo "compiler=$compiler_version"
    echo "toolchain=$tc_root"
    echo "initramfs=external"
} > "$out/manifest.txt"

log "arm64 kernel ready: $artifact"
printf '%s\n' "$artifact"
