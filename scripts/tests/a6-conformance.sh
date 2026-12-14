#!/usr/bin/env bash
# A6 conformance gate: component conformance suites with L1 automatic cases
# and cross_model checks, collected as deterministic JSON/Markdown reports.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

INSTANCE="${A6_INSTANCE:-riscv-virt}"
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
if [ -e "$ws/src/rhetsim/.git" ]; then
    src="$ws/src/rhetsim"
else
    src="${RHETSIM_SRC:-$REPOS_DIR/rhetsim}"
fi
require_dir "$src"
require_file "$src/Cargo.toml"
require_cmd python3
require_cmd cargo
export CARGO_TARGET_DIR="${RHETSIM_A6_CARGO_TARGET:-$src/target}"

report_dir="$ws/logs/a6-conformance"
rm -rf "$report_dir"
mkdir -p "$report_dir/reports"

log "running component conformance suites (reports: $report_dir/reports)"
RHETSIM_CONFORMANCE_DIR="$report_dir/reports" \
    cargo test --manifest-path "$src/Cargo.toml" -p rhetsim-tests \
        --test components-io-uart-conformance \
        --test components-intc-plic-conformance \
        --test components-accel-npu-conformance \
        --test components-perf-kpu-conformance \
        --test components-perf-ai2d-conformance \
        --test components-cpu-riscv-conformance \
        --test components-cpu-arm-conformance \
        > "$report_dir/cargo.log" 2>&1 \
    || { cat "$report_dir/cargo.log" >&2; die "component conformance suite failed"; }

python3 "$ROOT/scripts/lib/check_a6_conformance.py" "$report_dir/reports"
log "A6 conformance gate passed ($report_dir/reports)"
