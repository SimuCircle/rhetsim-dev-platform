#!/usr/bin/env bash
# A7.1 dynamic plugin ABI gate.
#
# Runs the ABI contract tests, host loader/conformance tests, static/dynamic
# parity and CLI --plugin integration tests, then builds and loads the Rust
# and C plugin templates through the CLI.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${A7_INSTANCE:-riscv-virt}"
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
require_cmd cc
export RHETSIM_SRC="$src"
export CARGO_TARGET_DIR="${RHETSIM_A7_CARGO_TARGET:-$src/target}"

report_dir="$ws/logs/a7-plugin-abi"
rm -rf "$report_dir"
mkdir -p "$report_dir"
run_log() {
    local name="$1"
    shift
    log "a7-plugin-abi $name: $*"
    "$@" > "$report_dir/$name.log" 2>&1 || {
        cat "$report_dir/$name.log" >&2
        die "A7.1 gate step failed: $name (see $report_dir/$name.log)"
    }
}

run_log fmt cargo fmt --manifest-path "$src/Cargo.toml" --all -- --check
run_log fmt_template_rs cargo fmt --manifest-path "$src/templates/plugin-timer-rs/Cargo.toml" -- --check
run_log clippy cargo clippy --manifest-path "$src/Cargo.toml" \
    -p rhetsim-plugin-abi -p rhetsim-plugin-host -p rhetsim-plugin \
    -p rhetsim-plugin-timer-fixture -p rhetsim-kit -p rhetsim-component-conformance \
    -p rhetsim-manifest -p rhetsim-cli -p rhetsim-tests \
    --all-targets --no-deps -- -D warnings
run_log plugin_crates cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-plugin-abi -p rhetsim-plugin -p rhetsim-plugin-host \
    -p rhetsim-plugin-timer-fixture
run_log plugin_abi_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test plugin-abi --test cli-plugin
run_log cli_build cargo build --manifest-path "$src/Cargo.toml" -p rhetsim-cli --bins
run_log fixture_build cargo build --manifest-path "$src/Cargo.toml" \
    -p rhetsim-plugin-timer-fixture

cli_bin="$CARGO_TARGET_DIR/debug/rhetsim-cli"
require_file "$cli_bin"
fixture_lib="$CARGO_TARGET_DIR/debug/librhetsim_plugin_timer_fixture.so"
require_file "$fixture_lib"

run_log fixture_list "$cli_bin" --plugin "$fixture_lib" --list-units --json
grep -q '"kind": "fixture-plugin-timer"' "$report_dir/fixture_list.log"
grep -q '"source": "external"' "$report_dir/fixture_list.log"

run_log rust_template_build cargo build --manifest-path "$src/templates/plugin-timer-rs/Cargo.toml"
rust_template_lib="$CARGO_TARGET_DIR/debug/librhetsim_plugin_timer_rs.so"
require_file "$rust_template_lib"
run_log rust_template_list "$cli_bin" --plugin "$rust_template_lib" --list-units --json
grep -q '"kind": "template-plugin-timer-rs"' "$report_dir/rust_template_list.log"

c_template_lib="$report_dir/librhetsim-timer-c.so"
run_log c_template_compile cc -shared -fPIC -std=c11 -Wall -Wextra -Werror \
    -I "$src/foundation/rhetsim-plugin-abi/include" \
    "$src/templates/plugin-timer-c/timer_plugin.c" -o "$c_template_lib"
run_log c_template_list "$cli_bin" --plugin "$c_template_lib" --list-units --json
grep -q '"kind": "template-plugin-timer-c"' "$report_dir/c_template_list.log"

log "A7.1 plugin ABI gate passed (logs: $report_dir)"
