#!/usr/bin/env bash
# A7.3b interop boundary gate.
#
# Runs component/manifest/CLI tests for external-domain and CXL/Chiplet
# boundary declarations, then validates and inspects the DC-3 and chiplet
# reference manifests and rejects an invalid external manifest.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${A7_INTEROP_INSTANCE:-riscv-virt}"
while [ $# -gt 0 ]; do
    case "$1" in
        --instance) INSTANCE="$2"; shift 2 ;;
        --instance=*) INSTANCE="${1#*=}"; shift ;;
        --help|-h)
            echo "usage: $0 [--instance NAME]"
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
export RHETSIM_SRC="$src"
export CARGO_TARGET_DIR="${RHETSIM_A7_INTEROP_CARGO_TARGET:-$src/target}"

report_dir="$ws/logs/a7-external-boundaries"
rm -rf "$report_dir"
mkdir -p "$report_dir"
run_log() {
    local name="$1"
    shift
    log "a7-external-boundaries $name: $*"
    "$@" > "$report_dir/$name.log" 2>&1 || {
        cat "$report_dir/$name.log" >&2
        die "A7.3b gate step failed: $name (see $report_dir/$name.log)"
    }
}

run_log fmt cargo fmt --manifest-path "$src/Cargo.toml" --all -- --check
run_log clippy cargo clippy --manifest-path "$src/Cargo.toml" \
    -p rhetsim-kit -p rhetsim-manifest -p rhetsim-control \
    -p rhetsim-cli -p rhetsim-tests \
    --all-targets --no-deps -- -D warnings
run_log component_tests cargo test --manifest-path "$src/Cargo.toml" -p rhetsim-kit
run_log interop_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test manifest-interop --test cli-interop
run_log cli_build cargo build --manifest-path "$src/Cargo.toml" -p rhetsim-cli --bins

cli_bin="$CARGO_TARGET_DIR/debug/rhetsim"
require_file "$cli_bin"
work="$report_dir/work"
rm -rf "$work"
mkdir -p "$work"

dc3="$src/tests/fixtures/manifests/dc3-cxl/manifest.toml"
chiplet="$src/tests/fixtures/manifests/chiplet-d2d/manifest.toml"
run_log validate_dc3 "$cli_bin" validate "$dc3"
grep -q 'valid: dc3-cxl' "$report_dir/validate_dc3.log"
grep -q 'declaration only in A7.3b' "$report_dir/validate_dc3.log"
run_log list_dc3 "$cli_bin" inspect "$dc3" --list-boundaries
grep -q 'kind=cxl' "$report_dir/list_dc3.log"
grep -q 'kind=external_domain' "$report_dir/list_dc3.log"
grep -q 'coherency' "$report_dir/list_dc3.log"
grep -q 'external(adapter=qemu,endpoint=unix,command_args=0,protocol=1,windows=1,irqs=0)' "$report_dir/list_dc3.log"

run_log validate_chiplet "$cli_bin" validate "$chiplet"
grep -q 'valid: chiplet-d2d' "$report_dir/validate_chiplet.log"
run_log list_chiplet "$cli_bin" inspect "$chiplet" --list-boundaries
grep -q 'kind=chiplet' "$report_dir/list_chiplet.log"
grep -q 'chiplet(protocol=ucie,links=1)' "$report_dir/list_chiplet.log"
grep -q 'fabric_window' "$report_dir/list_chiplet.log"

bad="$work/bad-external.toml"
cat > "$bad" <<'TOML'
schema_version = 2
name = "bad-interop"
[[domains]]
id = "root"
[[domains]]
id = "peer"
parent = "root"
execution = "passive"
[[boundaries]]
id = "ext0"
kind = "external_domain"
owner = "platform"
[[boundaries.sides]]
domain = "root"
window_base = 0
window_size = 0
[[boundaries.sides]]
domain = "peer"
window_base = 0
window_size = 0
[boundaries.external]
adapter = "qemu"
TOML
if "$cli_bin" validate "$bad" > "$report_dir/validate_bad.log" 2>&1; then
    die "A7.3b gate: invalid external manifest was accepted"
fi
grep -q 'requires an endpoint' "$report_dir/validate_bad.log"

log "A7.3b external boundaries gate passed (logs: $report_dir)"
