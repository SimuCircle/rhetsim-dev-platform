#!/usr/bin/env bash
# Build the minimal static ARM64 /init and its newc initramfs archive.
#
# The binary is compiled with the pinned cross toolchain and packed with
# gen_init_cpio from the pinned Linux tree. No prebuilt binary is committed;
# the cached cpio and manifest live under
# workspace/shared/build/linux-arm64/initramfs/<build-id>/.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INIT_SRC="$ROOT/software/arm64-linux/init.c"
SPEC_SRC="$ROOT/software/arm64-linux/initramfs.spec"
LINUX_SRC="${LINUX_SRC:-$REPOS_DIR/software/linux}"
TOOLCHAIN_DIR="${ARM64_TOOLCHAIN_DIR:-}"
while [ $# -gt 0 ]; do
    case "$1" in
        --init) INIT_SRC="$2"; shift 2 ;;
        --init=*) INIT_SRC="${1#*=}"; shift ;;
        --spec) SPEC_SRC="$2"; shift 2 ;;
        --spec=*) SPEC_SRC="${1#*=}"; shift ;;
        --toolchain) TOOLCHAIN_DIR="$2"; shift 2 ;;
        --toolchain=*) TOOLCHAIN_DIR="${1#*=}"; shift ;;
        --help|-h)
            echo "usage: $0 [--init FILE] [--spec FILE] [--toolchain DIR]"
            echo "  Builds the minimal ARM64 initramfs with a static /init."
            exit 0
            ;;
        *) die "unknown argument: $1" ;;
    esac
done

require_file "$INIT_SRC"
require_file "$SPEC_SRC"
require_dir "$LINUX_SRC"
require_file "$LINUX_SRC/usr/gen_init_cpio.c"
require_cmd cc
require_cmd sha256sum

if [ -n "$TOOLCHAIN_DIR" ]; then
    ARM64_TOOLCHAIN_DIR="$TOOLCHAIN_DIR" "$ROOT/scripts/setup-arm64-toolchain.sh" >/dev/null
    tc_root="$TOOLCHAIN_DIR"
else
    tc_root="$("$ROOT/scripts/setup-arm64-toolchain.sh" | tail -n1)"
fi
tc_root="$(readlink -f -- "$tc_root")"
cross_cc="$tc_root/usr/bin/aarch64-linux-gnu-gcc"
require_file "$cross_cc"
require_file "$tc_root/usr/bin/aarch64-linux-gnu-ld"

export PATH="$tc_root/usr/bin:$PATH"
export LD_LIBRARY_PATH="$tc_root/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
compiler_version="$("$cross_cc" --version | head -n1)"

build_id="$(make_build_id "$(sha256_of "$INIT_SRC")" "$(sha256_of "$SPEC_SRC")" \
    "$(sha256_of "$LINUX_SRC/usr/gen_init_cpio.c")" "$compiler_version" arm64-initramfs)"
out="$SHARED_DIR/build/linux-arm64/initramfs/$build_id"
artifact="$out/initramfs.cpio"

if [ -f "$artifact" ]; then
    log "arm64 initramfs cached: $artifact"
    printf '%s\n' "$artifact"
    exit 0
fi

tmp="$SHARED_DIR/build/linux-arm64/initramfs/.tmp-$build_id-$$"
cleanup() { [ -d "$tmp" ] && rm -rf "$tmp"; }
trap cleanup EXIT
mkdir -p "$tmp"

log "building ARM64 static /init and initramfs ($build_id)"
"$cross_cc" --sysroot="$tc_root" \
    -ffreestanding -nostdlib -static -Os \
    -fno-stack-protector -fno-pie -no-pie \
    -Wl,-e,_start -Wl,--build-id=none \
    -o "$tmp/init" "$INIT_SRC"
chmod 0755 "$tmp/init"

cp "$SPEC_SRC" "$tmp/initramfs.spec"
env -u LD_LIBRARY_PATH cc -O2 -o "$tmp/gen_init_cpio" "$LINUX_SRC/usr/gen_init_cpio.c"
(
    cd "$tmp"
    ./gen_init_cpio initramfs.spec > initramfs.cpio
)
[ -s "$tmp/initramfs.cpio" ] || die "gen_init_cpio produced an empty archive"

mkdir -p "$out"
cp "$tmp/initramfs.cpio" "$artifact"
{
    echo "component=arm64-linux-initramfs"
    echo "arch=arm64"
    echo "build_id=$build_id"
    echo "init_source=$INIT_SRC"
    echo "init_sha256=$(sha256_of "$INIT_SRC")"
    echo "spec=$SPEC_SRC"
    echo "compiler=$compiler_version"
    echo "toolchain=$tc_root"
    echo "sha256=$(sha256_of "$artifact")"
} > "$out/manifest.txt"

log "arm64 initramfs ready: $artifact"
printf '%s\n' "$artifact"
