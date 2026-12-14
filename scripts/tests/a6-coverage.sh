#!/usr/bin/env bash
# A6 coverage gate: parse docs/heterogeneous-soc-coverage.md and enforce
# P0 without ✗, explicit P1 plans, DC-3/CXL scope notes and the ◐
# PMU/RAS/error-injection declaration row.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

MATRIX="$ROOT/docs/heterogeneous-soc-coverage.md"
while [ $# -gt 0 ]; do
    case "$1" in
        --instance) INSTANCE="$2"; validate_instance_name "$INSTANCE"; shift 2 ;;
        --instance=*) INSTANCE="${1#*=}"; validate_instance_name "$INSTANCE"; shift ;;
        --matrix) MATRIX="$2"; shift 2 ;;
        --matrix=*) MATRIX="${1#*=}"; shift ;;
        --help|-h)
            echo "usage: $0 [--instance NAME] [--matrix PATH]"
            exit 0
            ;;
        *) die "unknown argument: $1" ;;
    esac
done

python3 "$ROOT/scripts/lib/check_a6_coverage.py" "$MATRIX"
log "A6 coverage gate passed ($MATRIX)"
