#!/usr/bin/env bash
# A7.2 IP package / local library gate.
#
# Runs the IP package/library unit and integration tests, builds a local
# fixture IP package from the A7.1 plugin cdylib, and exercises the CLI
# install/list/--ip/validate/run/remove loop plus conformance rejection.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${A7_IP_INSTANCE:-riscv-virt}"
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
export CARGO_TARGET_DIR="${RHETSIM_A7_IP_CARGO_TARGET:-$src/target}"

report_dir="$ws/logs/a7-ip-package"
rm -rf "$report_dir"
mkdir -p "$report_dir"
run_log() {
    local name="$1"
    shift
    log "a7-ip-package $name: $*"
    "$@" > "$report_dir/$name.log" 2>&1 || {
        cat "$report_dir/$name.log" >&2
        die "A7.2 gate step failed: $name (see $report_dir/$name.log)"
    }
}

run_log fmt cargo fmt --manifest-path "$src/Cargo.toml" --all -- --check
run_log clippy cargo clippy --manifest-path "$src/Cargo.toml" \
    -p rhetsim-ip -p rhetsim-control -p rhetsim-cli -p rhetsim-tests \
    -p rhetsim-plugin-host -p rhetsim-plugin-timer-fixture \
    -p rhetsim-kit -p rhetsim-component-conformance -p rhetsim-manifest \
    --all-targets --no-deps -- -D warnings
run_log ip_crate_tests cargo test --manifest-path "$src/Cargo.toml" -p rhetsim-ip
run_log ip_tests cargo test --manifest-path "$src/Cargo.toml" \
    -p rhetsim-tests --test ip-package --test cli-ip
run_log cli_build cargo build --manifest-path "$src/Cargo.toml" -p rhetsim-cli --bins
run_log fixture_build cargo build --manifest-path "$src/Cargo.toml" \
    -p rhetsim-plugin-timer-fixture

cli_bin="$CARGO_TARGET_DIR/debug/rhetsim-cli"
require_file "$cli_bin"
fixture_lib="$CARGO_TARGET_DIR/debug/librhetsim_plugin_timer_fixture.so"
require_file "$fixture_lib"

work="$report_dir/work"
rm -rf "$work"
mkdir -p "$work"
pkg="$work/fixture-ip"
mkdir -p "$pkg/lib"
cp "$fixture_lib" "$pkg/lib/librhetsim_plugin_timer_fixture.so"
platform="$(python3 -c 'import platform; os={"darwin":"macos"}.get(platform.system().lower(), platform.system().lower()); print(f"{os}-{platform.machine()}")')"
cat > "$pkg/ip.toml" <<TOML
schema_version = 1
name = "fixture-plugin-timer"
version = "0.1.0"
abi = "1.0"
license = "MIT"
source = "gate-fixture"

[[class]]
kind = "fixture-plugin-timer"

[[class]]
kind = "fixture-plugin-dma"

[[library]]
platform = "$platform"
path = "lib/librhetsim_plugin_timer_fixture.so"
TOML

ip_root="$work/ip-root"
run_log ip_install env RHETSIM_IP_DIR="$ip_root" \
    "$cli_bin" ip install "$pkg" --json
grep -q '"name": "fixture-plugin-timer"' "$report_dir/ip_install.log"
grep -q '"already_installed": false' "$report_dir/ip_install.log"
grep -q '"license": "MIT"' "$report_dir/ip_install.log"
grep -q '"action":"install"' "$ip_root/audit.jsonl"

run_log ip_list env RHETSIM_IP_DIR="$ip_root" "$cli_bin" ip list --json
grep -q '"installed": \[' "$report_dir/ip_list.log"
grep -q '"name": "fixture-plugin-timer"' "$report_dir/ip_list.log"

run_log ip_units env RHETSIM_IP_DIR="$ip_root" \
    "$cli_bin" --ip fixture-plugin-timer@0.1.0 --list-units --json
grep -q '"kind": "fixture-plugin-timer"' "$report_dir/ip_units.log"
grep -q '"kind": "fixture-plugin-dma"' "$report_dir/ip_units.log"
grep -q '"source": "external"' "$report_dir/ip_units.log"

manifest="$work/manifest.toml"
cat > "$manifest" <<'TOML'
name = "ip-gate"

[[units]]
id = "timer0"
kind = "fixture-plugin-timer"

[units.config]
period_ns = 1000

[[units]]
id = "dma0"
kind = "fixture-plugin-dma"

[[buses]]
kind = "mem"
id = "sys-bus"
initiators = ["dma0"]
targets = [{ unit = "timer0", base = 0x1000, size = 0x100 }]
TOML
run_log ip_validate env RHETSIM_IP_DIR="$ip_root" \
    "$cli_bin" --ip fixture-plugin-timer@0.1.0 validate "$manifest"
grep -q 'valid: ip-gate' "$report_dir/ip_validate.log"
run_log ip_run env RHETSIM_IP_DIR="$ip_root" \
    "$cli_bin" --ip fixture-plugin-timer@0.1.0 run "$manifest" --batch
grep -q 'Platform: ip-gate' "$report_dir/ip_run.log"

bad_pkg="$work/bad-ip"
cp -R "$pkg" "$bad_pkg"
mkdir -p "$bad_pkg/conformance"
printf '{"unknown":1}\n' > "$bad_pkg/conformance/bad.json"
python3 - "$bad_pkg/ip.toml" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text()
text = text.replace(
    'kind = "fixture-plugin-timer"\n',
    'kind = "fixture-plugin-timer"\nconfig = "conformance/bad.json"\n',
    1,
)
path.write_text(text)
PY
bad_root="$work/bad-ip-root"
if RHETSIM_IP_DIR="$bad_root" "$cli_bin" ip install "$bad_pkg" --json \
    > "$report_dir/ip_bad_conformance.log" 2>&1; then
    die "A7.2 gate: conformance-invalid package was accepted"
fi
grep -q 'conformance failed' "$report_dir/ip_bad_conformance.log"
if [ -e "$bad_root/audit.jsonl" ]; then
    die "A7.2 gate: failed install wrote the audit log"
fi

run_log ip_remove env RHETSIM_IP_DIR="$ip_root" \
    "$cli_bin" ip remove fixture-plugin-timer@0.1.0 --json
grep -q '"name": "fixture-plugin-timer"' "$report_dir/ip_remove.log"
grep -q '"action":"remove"' "$ip_root/audit.jsonl"
run_log ip_list_after env RHETSIM_IP_DIR="$ip_root" "$cli_bin" ip list --json
python3 - "$report_dir/ip_list_after.log" <<'PY'
import json, pathlib, sys
payload = json.loads(pathlib.Path(sys.argv[1]).read_text())
if payload.get("installed") != []:
    raise SystemExit(f"expected empty installed list, got {payload}")
PY

log "A7.2 IP package gate passed (logs: $report_dir)"
