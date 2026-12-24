#!/usr/bin/env bash
# External simulator adapter gate (EXT-1 protocol/transport/handshake,
# EXT-2 window/IRQ data plane and EXT-3 adapter conformance).
#
# Runs the external protocol crate tests (frame/message schema, test_double,
# Unix/stdio mock processes, timeouts and child cleanup, adapter conformance
# suite), manifest/realizer/CLI interop tests, boundary sync poller tests, and
# validates/inspects test_double external_domain manifests.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${EXTERNAL_ADAPTERS_INSTANCE:-riscv-virt}"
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
export CARGO_TARGET_DIR="${RHETSIM_EXTERNAL_ADAPTERS_CARGO_TARGET:-$src/target}"

report_dir="$ws/logs/external-adapters"
rm -rf "$report_dir"
mkdir -p "$report_dir"
run_log() {
    local name="$1"
    shift
    log "external-adapters $name: $*"
    "$@" > "$report_dir/$name.log" 2>&1 || {
        cat "$report_dir/$name.log" >&2
        die "external-adapters gate step failed: $name (see $report_dir/$name.log)"
    }
}

run_log fmt cargo fmt --manifest-path "$src/Cargo.toml" --all -- --check
run_log clippy cargo clippy --manifest-path "$src/Cargo.toml" \
    -p rhetsim-external -p rhetsim-manifest -p rhetsim-realizer \
    -p rhetsim-control -p rhetsim-cli -p rhetsim-tests \
    --all-targets --no-deps -- -D warnings
run_log protocol_tests cargo test --manifest-path "$src/Cargo.toml" -p rhetsim-external
run_log conformance_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-external --test conformance
run_log interop_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test manifest-interop --test cli-interop \
    --test unit-rhetsim-realizer-boundary_ext-tests \
    --test unit-rhetsim-control-free_running-tests
run_log cli_build cargo build --manifest-path "$src/Cargo.toml" -p rhetsim-cli --bins

cli_bin="$CARGO_TARGET_DIR/debug/rhetsim"
require_file "$cli_bin"
work="$report_dir/work"
rm -rf "$work"
mkdir -p "$work"

manifest="$work/external-test-double.toml"
cat > "$manifest" <<'TOML'
schema_version = 2
name = "external-test-double"
[[domains]]
id = "root"
[[domains.buses]]
kind = "mem"
id = "root-sys"
initiators = []
targets = []
[[domains]]
id = "ext"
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
domain = "ext"
window_base = 0
window_size = 0
[boundaries.external]
adapter = "test_double"
endpoint = "inproc"
timeout_ms = 2500
[[boundaries.external.windows]]
side = "a"
base = 0x100000000
size = 0x1000
target_base = 0x2000
TOML

run_log validate "$cli_bin" validate "$manifest"
grep -q 'valid: external-test-double' "$report_dir/validate.log"
if grep -q 'declaration only in A7.3b' "$report_dir/validate.log"; then
    die "external-adapters gate: unexpected A7.3b declaration warning"
fi
run_log list "$cli_bin" inspect "$manifest" --list-boundaries
grep -q 'kind=external_domain' "$report_dir/list.log"
grep -q 'details=external(adapter=test_double,endpoint=inproc,command_args=0,protocol=1,windows=1,irqs=0)' \
    "$report_dir/list.log"
run_log json "$cli_bin" inspect "$manifest" --json
python3 - "$report_dir/json.log" <<'PY'
import json
import sys
from pathlib import Path

payload = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
boundary = next(b for b in payload["boundaries"] if b["id"] == "ext0")
external = boundary["external"]
assert external["adapter"] == "test_double", external
assert external["endpoint_scheme"] == "inproc", external
assert external["protocol_version"] == 1, external
assert external["timeout_ms"] == 2500, external
assert len(external["windows"]) == 1, external
assert external["windows"][0]["side"] == "a", external
assert external["windows"][0]["base"] == 0x100000000, external
PY

fixture="$src/tests/fixtures/manifests/external-domain/manifest.toml"
require_file "$fixture"
run_log validate_fixture "$cli_bin" validate "$fixture"
grep -q 'valid: external-domain' "$report_dir/validate_fixture.log"
run_log list_fixture "$cli_bin" inspect "$fixture" --list-boundaries
grep -q 'details=external(adapter=test_double,endpoint=inproc,command_args=0,protocol=1,windows=2,irqs=1)' \
    "$report_dir/list_fixture.log"

log "external-adapters gate passed (logs: $report_dir)"
