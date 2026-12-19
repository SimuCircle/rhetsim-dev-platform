#!/usr/bin/env bash
# Fetch and extract the pinned AArch64 cross toolchain into
# workspace/shared/toolchain/ so platform builds do not depend on host
# aarch64-linux-gnu-gcc packages.
#
# Prints the toolchain root (containing usr/bin/aarch64-linux-gnu-gcc) on
# stdout. The root is relocatable: use --sysroot=<root> for libc/headers and
# prepend <root>/usr/lib/x86_64-linux-gnu to LD_LIBRARY_PATH for host-side
# binutils helpers.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

PINS="${ARM64_TOOLCHAIN_PINS:-$ENV_DIR/configs/toolchain/arm64-cross.pins}"
MIRROR="${ARM64_CROSS_MIRROR:-https://archive.ubuntu.com/ubuntu}"
DEB_DIR="${ARM64_CROSS_DEB_DIR:-}"
TOOLCHAIN_DIR="${ARM64_TOOLCHAIN_DIR:-}"

case "${1:-}" in
    --help|-h)
        echo "usage: $0"
        echo "  env: ARM64_TOOLCHAIN_PINS, ARM64_CROSS_MIRROR, ARM64_CROSS_DEB_DIR,"
        echo "       ARM64_TOOLCHAIN_DIR (reuse an existing prefetched root)"
        exit 0
        ;;
    '') ;;
    *) die "unknown argument: $1" ;;
esac

validate_toolchain_root() {
    local dir="$1"
    require_dir "$dir"
    require_file "$dir/usr/bin/aarch64-linux-gnu-gcc"
    require_file "$dir/usr/bin/aarch64-linux-gnu-ld"
    if [ ! -x "$dir/usr/bin/aarch64-linux-gnu-gcc" ]; then
        die "toolchain compiler is not executable: $dir/usr/bin/aarch64-linux-gnu-gcc"
    fi
}

if [ -n "$TOOLCHAIN_DIR" ]; then
    validate_toolchain_root "$TOOLCHAIN_DIR"
    printf '%s\n' "$TOOLCHAIN_DIR"
    exit 0
fi

require_file "$PINS"
require_cmd sha256sum
require_cmd dpkg-deb

pins_hash="$(sha256_of "$PINS")"
toolchain_id="arm64-cross-$(make_build_id "$pins_hash")"
out="$SHARED_DIR/toolchain/$toolchain_id"

if [ -f "$out/.complete" ]; then
    validate_toolchain_root "$out"
    log "ARM64 toolchain cached: $out"
    printf '%s\n' "$out"
    exit 0
fi

deb_cache="$SHARED_DIR/toolchain/arm64-cross-debs"
mkdir -p "$deb_cache" "$SHARED_DIR/toolchain"

tmp="$SHARED_DIR/toolchain/.tmp-$toolchain_id-$$"
cleanup() { [ -d "$tmp" ] && rm -rf "$tmp"; }
trap cleanup EXIT
mkdir -p "$tmp"

pins_applied=0
mirror="${MIRROR%/}"
while read -r sha rel; do
    case "$sha" in
        ''|\#*) continue ;;
    esac
    [ -n "$rel" ] || die "malformed pin line in $PINS"
    name="$(basename "$rel")"
    deb="$deb_cache/$sha.deb"
    source_deb=""

    if [ -n "$DEB_DIR" ] && [ -f "$DEB_DIR/$name" ]; then
        source_deb="$DEB_DIR/$name"
    elif [ -n "$DEB_DIR" ] && [ -f "$DEB_DIR/$sha.deb" ]; then
        source_deb="$DEB_DIR/$sha.deb"
    fi

    if [ -n "$source_deb" ]; then
        actual="$(sha256_of "$source_deb")"
        [ "$actual" = "$sha" ] || die "checksum mismatch for $source_deb"
        cp -f "$source_deb" "$deb"
    elif [ -f "$deb" ]; then
        actual="$(sha256_of "$deb")"
        if [ "$actual" != "$sha" ]; then
            warn "discarding corrupt cached package $deb"
            rm -f "$deb"
        fi
    fi

    if [ ! -f "$deb" ]; then
        require_cmd curl
        url="$mirror/$rel"
        log "fetching $name"
        curl -fsSL --retry 3 --connect-timeout 20 -o "$deb.download" "$url" \
            || die "failed to download $url"
        actual="$(sha256_of "$deb.download")"
        if [ "$actual" != "$sha" ]; then
            rm -f "$deb.download"
            die "checksum mismatch for $url (got $actual, expected $sha)"
        fi
        mv "$deb.download" "$deb"
    fi

    dpkg-deb -x "$deb" "$tmp"
    pins_applied=$((pins_applied + 1))
done < "$PINS"
[ "$pins_applied" -gt 0 ] || die "no toolchain packages pinned in $PINS"

validate_toolchain_root "$tmp"
cross_ld_path="$tmp/usr/lib/x86_64-linux-gnu"
compiler_version="$(LD_LIBRARY_PATH="$cross_ld_path${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
    "$tmp/usr/bin/aarch64-linux-gnu-gcc" --sysroot="$tmp" --version | head -n1)"
target_machine="$(LD_LIBRARY_PATH="$cross_ld_path${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
    "$tmp/usr/bin/aarch64-linux-gnu-gcc" -dumpmachine)"
[ "$target_machine" = "aarch64-linux-gnu" ] \
    || die "unexpected toolchain target '$target_machine'"

{
    echo "component=arm64-cross-toolchain"
    echo "build_id=$toolchain_id"
    echo "pins=$PINS"
    echo "pins_sha256=$pins_hash"
    echo "packages=$pins_applied"
    echo "compiler=$compiler_version"
    echo "target=$target_machine"
} > "$tmp/.complete"

mv "$tmp" "$out"
trap - EXIT

log "ARM64 toolchain ready: $out"
printf '%s\n' "$out"
