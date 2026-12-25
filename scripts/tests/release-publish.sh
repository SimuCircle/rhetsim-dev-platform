#!/usr/bin/env bash
# Release tooling tests: release-meta.sh dispatch/tag recovery logic,
# publish-release.sh --execute (create/upload/provenance failure) against a
# fake gh, and the env manifest nullable external-resource contract.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() { echo "release-publish: $*" >&2; exit 1; }
expect_eq() { [ "$1" = "$2" ] || fail "$3: got '$1', expected '$2'"; }
meta_field() {
    printf '%s\n' "$1" | sed -n "s/^$2=//p" | head -n 1
}

# --- release-meta.sh -------------------------------------------------------
meta_repo="$TMP/meta"
mkdir -p "$meta_repo/env"
printf '[sdk]\nversion = "0.0.7"\n' > "$meta_repo/env/sdk.toml"
git -C "$meta_repo" init -q
git -C "$meta_repo" config user.name test
git -C "$meta_repo" config user.email test@example.com
git -C "$meta_repo" add env/sdk.toml
git -C "$meta_repo" commit -qm "tagged release"
tagged_commit="$(git -C "$meta_repo" rev-parse HEAD)"
git -C "$meta_repo" tag -a v0.0.7 -m "v0.0.7"
git -C "$meta_repo" commit --allow-empty -qm "later main commit"

run_meta() (
    cd "$meta_repo"
    env -u GITHUB_REF -u INPUT_VERSION -u INPUT_PUBLISH "$@" \
        "$ROOT/scripts/release-meta.sh"
)

out="$(run_meta 2>/dev/null)"
expect_eq "$(meta_field "$out" version)" "0.0.7" "meta default version"
expect_eq "$(meta_field "$out" publish)" "false" "meta default publish"
expect_eq "$(meta_field "$out" validation_only)" "true" "meta default validation_only"
expect_eq "$(meta_field "$out" checkout_ref)" "" "meta default checkout_ref"

out="$(run_meta INPUT_PUBLISH=true 2>/dev/null)"
expect_eq "$(meta_field "$out" publish)" "true" "meta recovery publish"
expect_eq "$(meta_field "$out" validation_only)" "false" "meta recovery validation_only"
expect_eq "$(meta_field "$out" checkout_ref)" "$tagged_commit" "meta recovery checkout_ref"

out="$(run_meta GITHUB_REF=refs/tags/v0.0.7 2>/dev/null)"
expect_eq "$(meta_field "$out" publish)" "true" "meta tag-ref publish"
expect_eq "$(meta_field "$out" checkout_ref)" "$tagged_commit" "meta tag-ref checkout_ref"

printf '[sdk]\nversion = "0.0.8"\n' > "$meta_repo/env/sdk.toml"
git -C "$meta_repo" add env/sdk.toml
git -C "$meta_repo" commit -qm "bump to 0.0.8"

out="$(run_meta 2>/dev/null)"
expect_eq "$(meta_field "$out" version)" "0.0.8" "meta bumped version"
expect_eq "$(meta_field "$out" validation_only)" "false" "meta bumped validation_only"
expect_eq "$(meta_field "$out" checkout_ref)" "" "meta bumped checkout_ref"

out="$(run_meta INPUT_VERSION=0.0.7 INPUT_PUBLISH=true 2>/dev/null)"
expect_eq "$(meta_field "$out" version)" "0.0.7" "meta existing-tag version input"
expect_eq "$(meta_field "$out" publish)" "true" "meta existing-tag publish"
expect_eq "$(meta_field "$out" checkout_ref)" "$tagged_commit" "meta existing-tag checkout_ref"

if run_meta INPUT_VERSION=9.9.9 >/dev/null 2>&1; then
    fail "meta accepted unknown version input"
fi

# --- publish-release.sh --execute with fake gh -----------------------------
fake="$TMP/platform"
mkdir -p "$fake/scripts/lib" "$fake/env" "$fake/workspace/dist/releases" \
    "$TMP/bin" "$fake/repos/rhetsim"
cp "$ROOT/scripts/publish-release.sh" "$fake/scripts/"
cp "$ROOT/scripts/lib/common.sh" "$ROOT/scripts/lib/instance.py" "$fake/scripts/lib/"
printf '[sdk]\nversion = "9.9.9"\n' > "$fake/env/sdk.toml"
git -C "$fake" init -q
git -C "$fake" config user.name test
git -C "$fake" config user.email test@example.com
git -C "$fake" add .
git -C "$fake" commit -qm "fixture release"
platform_commit="$(git -C "$fake" rev-parse HEAD)"
git -C "$fake" tag -a v9.9.9 -m "fixture v9.9.9"
git -C "$fake" commit --allow-empty -qm "later commit"

git -C "$fake/repos/rhetsim" init -q
git -C "$fake/repos/rhetsim" config user.name test
git -C "$fake/repos/rhetsim" config user.email test@example.com
git -C "$fake/repos/rhetsim" commit --allow-empty -qm "fixture simulator"
rhetsim_commit="$(git -C "$fake/repos/rhetsim" rev-parse HEAD)"

cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKE_GH_LOG"
if [ "${1:-}" = "release" ] && [ "${2:-}" = "view" ]; then
    exit "${FAKE_GH_RELEASE_EXISTS:-1}"
fi
exit 0
EOF
chmod +x "$TMP/bin/gh"

releases="$fake/workspace/dist/releases"
arch="$(uname -m)"
cli_archive="$releases/rhetsim-9.9.9-$arch.tar.gz"
env_archive="$releases/rhetsim-sdk-env-9.9.9.tar.gz"

make_archive() {
    local out="$1" manifest="$2" dir
    dir="$(mktemp -d "$TMP/pkg.XXXXXX")"
    mkdir -p "$dir/pkg"
    printf '%s' "$manifest" > "$dir/pkg/manifest.json"
    tar -czf "$out" -C "$dir" pkg/manifest.json
    rm -rf "$dir"
}

write_sha() {
    local file="$1"
    (cd "$(dirname "$file")" && sha256sum "$(basename "$file")" \
        > "$(basename "$file").sha256")
}

make_archive "$cli_archive" "{\"commit\":\"$rhetsim_commit\"}"
make_archive "$env_archive" "{\"dev_platform_commit\":\"$platform_commit\"}"
write_sha "$cli_archive"
write_sha "$env_archive"

run_publish() {
    local log="$1" exists="$2"
    : > "$log"
    PATH="$TMP/bin:$PATH" FAKE_GH_LOG="$log" FAKE_GH_RELEASE_EXISTS="$exists" \
        GH_TOKEN=test "$fake/scripts/publish-release.sh" --version 9.9.9 \
        --output-dir "$releases" --execute
}

log="$TMP/gh-create.log"
run_publish "$log" 1 >/dev/null 2>&1
grep -Fq "release create v9.9.9 $cli_archive $cli_archive.sha256 --repo SimuCircle/rhetsim --target $rhetsim_commit" "$log" ||
    fail "publish create missing CLI release command: $(cat "$log")"
grep -Fq "release create v9.9.9 $env_archive $env_archive.sha256 --repo SimuCircle/rhetsim-dev-platform --target $platform_commit" "$log" ||
    fail "publish create missing env release command: $(cat "$log")"
if grep -Fq "release upload" "$log"; then
    fail "publish create unexpectedly uploaded to an existing release"
fi

log="$TMP/gh-upload.log"
run_publish "$log" 0 >/dev/null 2>&1
grep -Fq "release upload v9.9.9 $cli_archive $cli_archive.sha256 --repo SimuCircle/rhetsim --clobber" "$log" ||
    fail "publish upload missing CLI upload command: $(cat "$log")"
grep -Fq "release upload v9.9.9 $env_archive $env_archive.sha256 --repo SimuCircle/rhetsim-dev-platform --clobber" "$log" ||
    fail "publish upload missing env upload command: $(cat "$log")"
if grep -Fq "release create" "$log"; then
    fail "publish upload unexpectedly created a release"
fi

make_archive "$env_archive" \
    "{\"dev_platform_commit\":\"0000000000000000000000000000000000000000\"}"
write_sha "$env_archive"
log="$TMP/gh-bad-provenance.log"
if run_publish "$log" 1 >/dev/null 2>&1; then
    fail "publish accepted mismatched env provenance"
fi
if grep -Fq "release " "$log"; then
    fail "publish called gh despite provenance mismatch"
fi

# --- env manifest nullable resource contract -------------------------------
python3 - "$TMP/verify" "$ROOT/scripts/lib/verify_release_manifest.py" <<'PY'
import hashlib
import json
import subprocess
import sys
from pathlib import Path

tmp = Path(sys.argv[1])
verifier = Path(sys.argv[2])
root = tmp / "rhetsim-sdk-env-9.9.9"
inst = root / "env" / "instances" / "demo"
inst.mkdir(parents=True)
(inst / "instance.toml").write_text('name = "demo"\n', encoding="utf-8")


def sha256(path):
    digest = hashlib.sha256()
    digest.update(path.read_bytes())
    return digest.hexdigest()


def tree_sha256(tree):
    digest = hashlib.sha256()
    for path in sorted(p for p in tree.rglob("*") if p.is_file()):
        digest.update(path.relative_to(tree).as_posix().encode())
        digest.update(b"\0")
        digest.update(bytes.fromhex(sha256(path)))
        digest.update(b"\n")
    return digest.hexdigest()


present = tmp / "present.img"
present.write_bytes(b"x")
manifest = {
    "schema_version": 1,
    "name": "rhetsim-sdk-env",
    "version": "9.9.9",
    "dev_platform_commit": "a" * 40,
    "artifacts": [
        {
            "path": "env/instances/demo/instance.toml",
            "sha256": sha256(inst / "instance.toml"),
            "size": (inst / "instance.toml").stat().st_size,
        }
    ],
    "instances": {
        "demo": {
            "config_sha256": tree_sha256(inst),
            "resources": [
                {
                    "key": "distro.image",
                    "path": "/host/absent.img",
                    "exists": False,
                    "size": None,
                    "sha256": None,
                },
                {
                    "key": "distro.kernel",
                    "path": str(present),
                    "exists": True,
                    "size": present.stat().st_size,
                    "sha256": sha256(present),
                },
            ],
        }
    },
}


def run(payload):
    (root / "manifest.json").write_text(json.dumps(payload), encoding="utf-8")
    return subprocess.run(
        [
            sys.executable,
            str(verifier),
            "--kind",
            "env",
            "--root",
            str(root),
            "--version",
            "9.9.9",
        ],
        capture_output=True,
        text=True,
    )


result = run(manifest)
assert result.returncode == 0, result.stderr
bad = json.loads(json.dumps(manifest))
bad["instances"]["demo"]["resources"][0]["size"] = 1
result = run(bad)
assert result.returncode != 0 and "null size and sha256" in result.stderr, result.stderr
bad = json.loads(json.dumps(manifest))
bad["instances"]["demo"]["resources"][1]["sha256"] = "0" * 64
result = run(bad)
assert result.returncode != 0 and "sha256 mismatch" in result.stderr, result.stderr
print("manifest verifier contract ok")
PY

log "release publish tooling tests passed"
