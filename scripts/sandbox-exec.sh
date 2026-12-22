#!/usr/bin/env bash
# Execute an instance command inside an optional sandbox backend.
#
#   bwrap: bubblewrap with a read-only root filesystem, writable workspace/
#          and rhetsim-runs/, private user/pid/ipc/uts/cgroup namespaces and
#          the host network (slirp/socket backends keep working). /dev/kvm is
#          passed through when present.
#   oci:   run inside the dev-platform OCI image with the repository mounted at
#          the same absolute path, host networking and /dev/kvm when present.
#          Extra host paths can be exposed read-only with
#          RHETSIM_SANDBOX_MOUNTS=path1:path2.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"
# shellcheck source=scripts/lib/container.sh
source "$ROOT/scripts/lib/container.sh"

BACKEND="auto"
META=""
LIMITS_META=""
RUNTIME=""
CPUS=""
MEMORY=""
PIDS=""
IO_WEIGHT=""
COMMAND=()

usage() {
    cat <<EOF
usage: $0 [--backend auto|bwrap|oci] [--meta PATH] [--limits-meta PATH]
          [--runtime docker|podman] [--cpus N] [--memory SIZE] [--pids N]
          [--io-weight N] -- COMMAND [ARG...]
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --backend) BACKEND="$2"; shift 2 ;;
        --backend=*) BACKEND="${1#*=}"; shift ;;
        --meta) META="$2"; shift 2 ;;
        --meta=*) META="${1#*=}"; shift ;;
        --limits-meta) LIMITS_META="$2"; shift 2 ;;
        --limits-meta=*) LIMITS_META="${1#*=}"; shift ;;
        --runtime) RUNTIME="$2"; shift 2 ;;
        --runtime=*) RUNTIME="${1#*=}"; shift ;;
        --cpus) CPUS="$2"; shift 2 ;;
        --cpus=*) CPUS="${1#*=}"; shift ;;
        --memory) MEMORY="$2"; shift 2 ;;
        --memory=*) MEMORY="${1#*=}"; shift ;;
        --pids) PIDS="$2"; shift 2 ;;
        --pids=*) PIDS="${1#*=}"; shift ;;
        --io-weight) IO_WEIGHT="$2"; shift 2 ;;
        --io-weight=*) IO_WEIGHT="${1#*=}"; shift ;;
        --help|-h) usage; exit 0 ;;
        --) shift; COMMAND=("$@"); break ;;
        *) die "unknown argument: $1 (try --help)" ;;
    esac
done

[ ${#COMMAND[@]} -gt 0 ] || die "a command is required after --"

write_meta() {
    local path="$1" backend="$2" runtime="$3" image="$4" mode="$5"
    shift 5
    [ -n "$path" ] || return 0
    python3 - "$path" "$backend" "$runtime" "$image" "$mode" "$CPUS" "$MEMORY" "$PIDS" "$IO_WEIGHT" "$@" <<'PY'
import contextlib
import datetime
import json
import os
import sys
import tempfile
from pathlib import Path

path, backend, runtime, image, mode, cpus, memory, pids, io_weight, *prefix = sys.argv[1:]
payload = {
    "schema_version": 1,
    "backend": backend,
    "runtime": runtime or None,
    "image": image or None,
    "network": "host",
    "mode": mode,
    "limits": {
        key: value
        for key, value in (("cpus", cpus), ("memory", memory), ("pids", pids), ("io_weight", io_weight))
        if value
    },
    "command": prefix,
    "started_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
}
target = Path(path)
target.parent.mkdir(parents=True, exist_ok=True)
fd, tmp = tempfile.mkstemp(prefix=f".{target.name}.", dir=target.parent)
with os.fdopen(fd, "w", encoding="utf-8") as handle:
    handle.write(json.dumps(payload, indent=2, sort_keys=True) + "\n")
os.replace(tmp, target)
PY
}

write_limits_meta() {
    local path="$1" backend="$2"
    [ -n "$path" ] || return 0
    python3 - "$path" "$backend" "$CPUS" "$MEMORY" "$PIDS" "$IO_WEIGHT" <<'PY'
import datetime
import json
import os
import sys
import tempfile
from pathlib import Path

path, backend, cpus, memory, pids, io_weight = sys.argv[1:]
limits = {
    key: value
    for key, value in (("cpus", cpus), ("memory", memory), ("pids", pids), ("io_weight", io_weight))
    if value
}
if not limits:
    raise SystemExit(0)
payload = {
    "schema_version": 1,
    "backend": backend,
    "limits": limits,
    "started_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
}
target = Path(path)
target.parent.mkdir(parents=True, exist_ok=True)
fd, tmp = tempfile.mkstemp(prefix=f".{target.name}.", dir=target.parent)
with os.fdopen(fd, "w", encoding="utf-8") as handle:
    handle.write(json.dumps(payload, indent=2, sort_keys=True) + "\n")
os.replace(tmp, target)
PY
}

resolve_backend() {
    case "$BACKEND" in
        bwrap|oci) printf '%s\n' "$BACKEND"; return 0 ;;
        auto)
            if command -v bwrap >/dev/null 2>&1; then
                printf '%s\n' bwrap
                return 0
            fi
            if [ -n "$RUNTIME" ]; then
                command -v "$RUNTIME" >/dev/null 2>&1 || return 1
                printf '%s\n' oci
                return 0
            fi
            if container_runtime >/dev/null 2>&1; then
                printf '%s\n' oci
                return 0
            fi
            return 1
            ;;
        *) die "invalid sandbox backend '$BACKEND' (expected auto, bwrap or oci)" ;;
    esac
}

backend="$(resolve_backend)" || die "no sandbox backend available (need bubblewrap or docker/podman)"

if [ "$backend" = "bwrap" ]; then
    require_cmd bwrap
    mkdir -p "$ROOT/workspace" "$ROOT/rhetsim-runs"
    args=(--die-with-parent
        --unshare-user --unshare-pid --unshare-ipc --unshare-uts
        --unshare-cgroup-try
        --ro-bind / /
        --bind "$ROOT/workspace" "$ROOT/workspace"
        --bind "$ROOT/rhetsim-runs" "$ROOT/rhetsim-runs"
        --dev /dev --proc /proc)
    if [ -e /dev/kvm ]; then
        args+=(--dev-bind /dev/kvm /dev/kvm)
    fi
    args+=(--chdir "$PWD" -- "${COMMAND[@]}")
    write_meta "$META" bwrap "" "" "namespaces+ro-root" "${args[@]}"
    write_limits_meta "$LIMITS_META" "bwrap+outer-cgroup"
    exec bwrap "${args[@]}"
fi

if [ -n "$RUNTIME" ]; then
    command -v "$RUNTIME" >/dev/null 2>&1 || die "container runtime '$RUNTIME' not found"
else
    RUNTIME="$(container_runtime)" ||
        die "docker or podman not found; install one or set CONTAINER_RUNTIME"
fi
IMAGE="${RHETSIM_SANDBOX_IMAGE:-${RHETSIM_CONTAINER_IMAGE:-$(container_default_tag)}}"

args=(run --rm)
if [ -t 0 ] && [ -t 1 ]; then
    args+=(-it)
else
    args+=(-i)
fi
args+=(
    --network host
    -v "$ROOT:$ROOT"
    -w "$ROOT"
    --user "$(id -u):$(id -g)"
    -e "TERM=${TERM:-xterm-256color}"
    -e HOME=/tmp
    -e TMPDIR=/tmp
)
while IFS= read -r env_name; do
    [ -n "$env_name" ] && args+=(-e "$env_name")
done < <(compgen -e | grep '^RHETSIM_' || true)
if [ -n "${RHETSIM_SANDBOX_MOUNTS:-}" ]; then
    IFS=: read -r -a mounts <<< "$RHETSIM_SANDBOX_MOUNTS"
    for mount in "${mounts[@]}"; do
        [ -n "$mount" ] || continue
        [ -e "$mount" ] || die "RHETSIM_SANDBOX_MOUNTS path not found: $mount"
        args+=(-v "$mount:$mount:ro")
    done
fi
if [ -e /dev/kvm ]; then
    args+=(--device /dev/kvm --group-add "$(stat -c '%g' /dev/kvm)")
fi
if [ -n "$CPUS" ]; then
    cpus_arg="$(python3 -c 'import sys
v=sys.argv[1].strip()
if v.endswith("%"):
    print((float(v[:-1])/100).__format__("g"))
else:
    print(v)' "$CPUS")"
    args+=(--cpus "$cpus_arg")
fi
[ -z "$MEMORY" ] || args+=(--memory "$MEMORY")
[ -z "$PIDS" ] || args+=(--pids-limit "$PIDS")
if [ -n "$IO_WEIGHT" ]; then
    if [ "$IO_WEIGHT" -ge 10 ] 2>/dev/null && [ "$IO_WEIGHT" -le 1000 ] 2>/dev/null; then
        args+=(--blkio-weight "$IO_WEIGHT")
    else
        warn "io-weight $IO_WEIGHT is outside 10..1000; not passing --blkio-weight to $RUNTIME"
    fi
fi
args+=("$IMAGE" "${COMMAND[@]}")
write_meta "$META" oci "$RUNTIME" "$IMAGE" "oci-image" "${args[@]}"
write_limits_meta "$LIMITS_META" "oci-runtime"
exec "$RUNTIME" "${args[@]}"
