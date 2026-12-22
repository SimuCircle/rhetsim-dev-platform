#!/usr/bin/env bash
# Publish packaged rhetsim CLI and SDK env assets to GitHub Releases.
#
# The default is a dry run that prints the gh commands. Pass --execute to
# create or update the releases; it expects GH_TOKEN with Contents: write on
# SimuCircle/rhetsim and SimuCircle/rhetsim-dev-platform.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

VERSION=""
OUT_DIR="$DIST_DIR/releases"
EXECUTE=0
while [ $# -gt 0 ]; do
    case "$1" in
        --version) VERSION="$2"; shift 2 ;;
        --version=*) VERSION="${1#*=}"; shift ;;
        --output-dir) OUT_DIR="$2"; shift 2 ;;
        --output-dir=*) OUT_DIR="${1#*=}"; shift ;;
        --execute) EXECUTE=1; shift ;;
        --dry-run) EXECUTE=0; shift ;;
        --help|-h)
            echo "usage: $0 [--version VER] [--output-dir DIR] [--execute|--dry-run]"
            echo "  default is a dry run; --execute publishes GitHub Releases"
            exit 0
            ;;
        *) die "unknown argument: $1" ;;
    esac
done

VERSION="${VERSION:-$(sdk_env_version)}"
[ -n "$VERSION" ] || die "no SDK version in env/sdk.toml (pass --version)"
expected_version="$(sdk_env_version)"
[ -z "$expected_version" ] || [ "$VERSION" = "$expected_version" ] ||
    die "release version $VERSION does not match env/sdk.toml ($expected_version)"
arch="$(uname -m)"
cli_archive="$OUT_DIR/rhetsim-$VERSION-$arch.tar.gz"
env_archive="$OUT_DIR/rhetsim-sdk-env-$VERSION.tar.gz"
for file in \
    "$cli_archive" "$cli_archive.sha256" \
    "$env_archive" "$env_archive.sha256"; do
    require_file "$file"
done

require_cmd git
platform_commit="$(git -C "$ROOT" rev-parse HEAD)"
rhetsim_commit="$(git -C "$REPOS_DIR/rhetsim" rev-parse HEAD)"

publish_repo() {
    local repo="$1" title="$2" notes="$3" target="$4"
    shift 4
    local args=(release create "v$VERSION" "$@" --repo "$repo"
        --target "$target" --title "$title" --notes "$notes")
    if [ "$EXECUTE" -eq 0 ]; then
        log "dry run; would execute: gh"
        printf '  %q' gh "${args[@]}"
        printf '\n'
        return
    fi
    require_cmd gh
    if gh release view "v$VERSION" --repo "$repo" >/dev/null 2>&1; then
        log "release v$VERSION already exists in $repo; uploading assets"
        gh release upload "v$VERSION" "$@" --repo "$repo" --clobber
    else
        gh "${args[@]}"
    fi
}

publish_repo \
    "SimuCircle/rhetsim" \
    "RhetSim CLI $VERSION" \
    "RhetSim CLI $VERSION from commit $rhetsim_commit. See manifest.json for checksums and host requirements." \
    "$rhetsim_commit" \
    "$cli_archive" "$cli_archive.sha256"

publish_repo \
    "SimuCircle/rhetsim-dev-platform" \
    "RhetSim SDK env $VERSION" \
    "SDK env $VERSION from rhet-sim-dev-platform commit $platform_commit. Instances, build recipes and external resource references are in manifest.json." \
    "$platform_commit" \
    "$env_archive" "$env_archive.sha256"

if [ "$EXECUTE" -eq 0 ]; then
    log "dry run complete; rerun with --execute and GH_TOKEN to publish"
else
    log "published release v$VERSION"
fi
