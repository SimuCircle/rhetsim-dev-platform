#!/usr/bin/env bash
# Build rhetsim-cli and rhetsim-test in release mode with a content-addressed cache.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"
# shellcheck source=scripts/lib/patches.sh
source "$ROOT/scripts/lib/patches.sh"

PATCH_DIRS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --patch-dir) PATCH_DIRS+=("$2"); shift 2 ;;
        --patch-dir=*) PATCH_DIRS+=("${1#*=}"); shift ;;
        --help|-h)
            echo "usage: $0 [--patch-dir DIR ...]"
            exit 0
            ;;
        *) die "unknown argument: $1" ;;
    esac
done

src="${RHETSIM_SRC:-$REPOS_DIR/rhetsim}"
require_dir "$src"
require_file "$src/Cargo.toml"
require_cmd cargo
require_cmd rustc
require_cmd git
require_cmd pkg-config
if ! pkg-config --exists slirp; then
    die "libslirp development files not found (Ubuntu: apt install libslirp-dev libglib2.0-dev)"
fi

commit="$(git -C "$src" rev-parse HEAD)"
# Build metadata injected into `rhetsim-cli --version`. The pin comes from the
# platform lock so the binary distinguishes its source commit from the pin it
# was built against; include both in the cache key.
simulator_pin="${RHETSIM_SIMULATOR_PIN:-$(component_ref rhetsim 2>/dev/null || true)}"
build_version="${RHETSIM_BUILD_VERSION:-}"
status_hash="$(git -C "$src" status --porcelain | sha256sum | awk '{print $1}')"
diff_hash="$(git -C "$src" diff HEAD | sha256sum | awk '{print $1}')"
# Untracked files only show up as a path in `git status`, so editing a new
# component after its first build would otherwise reuse a stale cache entry.
untracked_hash="$(cd "$src" && git ls-files -o --exclude-standard -z 2>/dev/null |
    sort -z | xargs -0 -r sha256sum | sha256sum | awk '{print $1}')"
patch_sig="$(patch_signature "${PATCH_DIRS[@]}")"
if [ "$patch_sig" = "none" ]; then
    build_id="$(make_build_id "$commit" "$simulator_pin" "$build_version" "$status_hash" "$diff_hash" "$untracked_hash" "$(rustc --version)" "$(cargo --version)" release)"
else
    build_id="$(make_build_id "$commit" "$simulator_pin" "$build_version" "$status_hash" "$diff_hash" "$untracked_hash" "$(rustc --version)" "$(cargo --version)" release "$patch_sig")"
fi
out="$SHARED_DIR/build/sim/$build_id"
artifact="$out/rhetsim-cli"
test_artifact="$out/rhetsim-test"

if [ -f "$artifact" ] && [ -f "$test_artifact" ]; then
    log "simulator cached: $artifact"
    printf '%s\n' "$artifact"
    exit 0
fi

prepare_patched_source rhetsim "$src" "$commit" "${PATCH_DIRS[@]}"
build_src="$PATCHED_SOURCE"
log "building rhetsim-cli and rhetsim-test ($build_id)"
mkdir -p "$out" "$SHARED_DIR/cargo-target"
RHETSIM_BUILD_COMMIT="$commit" \
RHETSIM_SIMULATOR_PIN="$simulator_pin" \
RHETSIM_BUILD_VERSION="$build_version" \
CARGO_TARGET_DIR="$SHARED_DIR/cargo-target" \
    cargo build --release --bin rhetsim-cli --manifest-path "$build_src/Cargo.toml"
RHETSIM_BUILD_COMMIT="$commit" \
RHETSIM_SIMULATOR_PIN="$simulator_pin" \
RHETSIM_BUILD_VERSION="$build_version" \
CARGO_TARGET_DIR="$SHARED_DIR/cargo-target" \
    cargo build --release -p rhetsim-test --bin rhetsim-test \
    --manifest-path "$build_src/Cargo.toml"
cp "$SHARED_DIR/cargo-target/release/rhetsim-cli" "$artifact"
cp "$SHARED_DIR/cargo-target/release/rhetsim-test" "$test_artifact"
chmod +x "$artifact" "$test_artifact"
{
    echo "component=rhetsim"
    echo "commit=$commit"
    echo "status_hash=$status_hash"
    echo "diff_hash=$diff_hash"
    echo "build_id=$build_id"
    echo "patches=$patch_sig"
    echo "simulator_pin=$simulator_pin"
    echo "build_version=$build_version"
    echo "rustc=$(rustc --version)"
    echo "cargo=$(cargo --version)"
} > "$out/manifest.txt"

log "simulator ready: $artifact"
printf '%s\n' "$artifact"
