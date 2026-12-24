#!/usr/bin/env bash
# Resolve release workflow metadata from env/sdk.toml, git tags and dispatch
# inputs. Prints key=value lines for $GITHUB_OUTPUT on stdout; diagnostics go
# to stderr.
#
# Environment: INPUT_VERSION (optional), INPUT_PUBLISH (optional, "true"),
# GITHUB_REF (optional; refs/tags/v<version> implies publish).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTANCE_PY="$SCRIPT_DIR/lib/instance.py"

err() { printf '::error::%s\n' "$*" >&2; exit 1; }
log() { printf '%s\n' "$*" >&2; }

tag_sdk_version() {
    local commit="$1" tmp parsed
    tmp="$(mktemp)"
    if ! git show "$commit:env/sdk.toml" > "$tmp" 2>/dev/null; then
        rm -f "$tmp"
        return 1
    fi
    parsed="$(python3 "$INSTANCE_PY" --file "$tmp" --default "" sdk version)"
    rm -f "$tmp"
    printf '%s' "$parsed"
}

version="$(python3 "$INSTANCE_PY" --file env/sdk.toml --default "" sdk version)"
[ -n "$version" ] || err "env/sdk.toml has no [sdk] version"
requested="${INPUT_VERSION:-}"
if [ -n "$requested" ] && [ "$requested" != "$version" ]; then
    if git rev-parse -q --verify "refs/tags/v$requested" >/dev/null &&
        [ "$(git cat-file -t "refs/tags/v$requested" 2>/dev/null || true)" = "tag" ]; then
        requested_commit="$(git rev-parse "refs/tags/v$requested^{}")"
        requested_version="$(tag_sdk_version "$requested_commit" || true)"
        if [ "$requested_version" = "$requested" ]; then
            version="$requested"
            log "version input targets existing annotated tag v$version at $requested_commit"
        else
            err "requested version '$requested' does not match env/sdk.toml at tag v$requested"
        fi
    else
        err "release version '$requested' does not match env/sdk.toml ('$version')"
    fi
fi
publish=false
case "${GITHUB_REF:-}" in
    refs/tags/v*)
        tag_version="${GITHUB_REF#refs/tags/v}"
        if [ "$tag_version" != "$version" ]; then
            err "tag v$tag_version does not match env/sdk.toml ('$version')"
        fi
        publish=true
        ;;
esac
if [ "${INPUT_PUBLISH:-false}" = "true" ]; then
    publish=true
fi
validation_only=false
checkout_ref=""
head_commit="$(git rev-parse HEAD)"
tag_ref="refs/tags/v$version"
if git rev-parse -q --verify "$tag_ref" >/dev/null; then
    if [ "$(git cat-file -t "$tag_ref")" != "tag" ]; then
        err "tag v$version exists but is not annotated"
    fi
    tag_commit="$(git rev-parse "${tag_ref}^{}")"
    if [ "$tag_commit" != "$head_commit" ]; then
        tag_version="$(tag_sdk_version "$tag_commit" || true)"
        if [ "$tag_version" != "$version" ]; then
            err "tag v$version does not match env/sdk.toml at $tag_commit ('$tag_version')"
        fi
        if [ "$publish" = "true" ]; then
            checkout_ref="$tag_commit"
            log "publish recovery: v$version is tagged at $tag_commit; building/publishing from the tag commit"
        else
            validation_only=true
            log "validation-only: tag v$version points at $tag_commit; HEAD is $head_commit"
        fi
    fi
fi
echo "version=$version"
echo "publish=$publish"
echo "validation_only=$validation_only"
echo "checkout_ref=$checkout_ref"
