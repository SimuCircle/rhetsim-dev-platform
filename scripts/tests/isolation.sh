#!/usr/bin/env bash
# P4b isolation gate: port registry/allocation, cgroup limits and sandbox
# backends. Runs without building a simulator by using a dummy instance
# workspace for the instance-run integration checks.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"

TMP="$(mktemp -d)"
INSTANCE="isolation-test-$$"
ws="$(instance_workspace "$INSTANCE")"
cleanup() {
    python3 "$ROOT/scripts/lib/ports.py" release --locks-dir "$LOCKS_DIR" \
        --instance "$INSTANCE" >/dev/null 2>&1 || true
    rm -rf "$TMP" "$ws"
    rmdir "$ROOT/rhetsim-runs" 2>/dev/null || true
}
trap cleanup EXIT

log "ports: allocation registry and placeholder expansion"
locks="$TMP/locks"
python3 "$ROOT/scripts/lib/ports.py" allocate --locks-dir "$locks" \
    --instance alpha --run-id r1 --pid $$ --name net --name aux \
    --output "$TMP/alpha.json"
python3 - "$TMP/alpha.json" "$locks/ports.json" <<'PY'
import json
import sys

alpha = json.load(open(sys.argv[1], encoding="utf-8"))
registry = json.load(open(sys.argv[2], encoding="utf-8"))
ports = alpha["ports"]
assert set(ports) == {"net", "aux"}, ports
assert len(set(ports.values())) == 2, ports
assert all(40000 <= p <= 49999 for p in ports.values()), ports
assert any(lease["instance"] == "alpha" and lease["ports"] == ports
           for lease in registry["leases"]), registry
PY

expanded="$(python3 "$ROOT/scripts/lib/ports.py" expand --file "$TMP/alpha.json" \
    -- 'socket-listen:127.0.0.1:{port:net}' | tr -d '\0')"
expected_net="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["ports"]["net"])' "$TMP/alpha.json")"
[ "$expanded" = "socket-listen:127.0.0.1:$expected_net" ] ||
    die "placeholder expansion mismatch: $expanded"
python3 "$ROOT/scripts/lib/ports.py" expand --file "$TMP/alpha.json" --env |
    grep -qx "RHETSIM_PORT_NET=$expected_net" ||
    die "port env export missing"

# Parallel allocations must never hand out the same port.
bg=()
for i in 1 2 3 4; do
    python3 "$ROOT/scripts/lib/ports.py" allocate --locks-dir "$locks" \
        --instance "parallel-$i" --run-id r$(date +%s%N) --pid $$ --name net \
        --output "$TMP/p$i.json" &
    bg+=("$!")
done
for pid in "${bg[@]}"; do wait "$pid"; done
python3 - "$TMP" <<'PY'
import glob
import json
import sys

seen = []
for path in sorted(glob.glob(sys.argv[1] + "/p*.json")):
    seen.extend(json.load(open(path, encoding="utf-8"))["ports"].values())
assert len(seen) == len(set(seen)), f"duplicate allocated ports: {seen}"
PY

# Dead leases are reclaimed; release removes only the matching run.
python3 - "$locks/ports.json" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
data = json.loads(path.read_text(encoding="utf-8"))
data["leases"].append({
    "instance": "dead",
    "run_id": "old",
    "pid": 99999999,
    "ports": {"net": 40000},
})
path.write_text(json.dumps(data), encoding="utf-8")
PY
python3 "$ROOT/scripts/lib/ports.py" allocate --locks-dir "$locks" \
    --instance beta --run-id r1 --pid $$ --name net --output "$TMP/beta.json"
python3 - "$locks/ports.json" <<'PY'
import json
import sys

registry = json.load(open(sys.argv[1], encoding="utf-8"))
assert all(lease["instance"] != "dead" for lease in registry["leases"]), registry
PY
python3 "$ROOT/scripts/lib/ports.py" release --locks-dir "$locks" \
    --instance alpha --run-id r1
python3 - "$locks/ports.json" <<'PY'
import json
import sys

registry = json.load(open(sys.argv[1], encoding="utf-8"))
instances = {lease["instance"] for lease in registry["leases"]}
assert "alpha" not in instances and "beta" in instances, instances
PY

log "instance-run: dummy instance with port placeholder"
mkdir -p "$ws/bin" "$ws/logs" "$ws/run/disks" "$ws/run/sessions" "$ws/config"
cat > "$ws/config/instance.toml" <<'EOF'
name = "isolation-test"

[platform]
profile = "custom"

[run]
boot = "platform"

[net]
transport = "mmio"
backend = "socket-listen:127.0.0.1:{port:net}"
EOF
cat > "$ws/bin/rhetsim" <<'EOF'
#!/usr/bin/env bash
printf 'ARGV:%s\n' "$*"
printf 'PORT_NET:%s\n' "${RHETSIM_PORT_NET:-unset}"
printf 'PORTS_FILE:%s\n' "${RHETSIM_PORTS_FILE:-unset}"
exit 0
EOF
chmod +x "$ws/bin/rhetsim"
for f in platform.toml fw_jump.bin Image riscv-virt.dtb initramfs.cpio; do
    : > "$ws/bin/$f"
done

"$ROOT/scripts/instance-run.sh" --instance "$INSTANCE" --run-id iso-port --batch \
    > "$TMP/port.out" 2> "$TMP/port.err"
session="$ws/run/sessions/iso-port"
python3 - "$session/ports.json" "$session/run.json" "$session/pid" "$ws/run/ports.json" \
    "$TMP/port.out" "$INSTANCE" "$ROOT" <<'PY'
import json
import sys
from pathlib import Path

ports_path, run_path, pid_path, latest_path, out_path, instance, root = sys.argv[1:]
ports = json.load(open(ports_path, encoding="utf-8"))
assert ports["instance"] == instance and ports["run_id"] == "iso-port", ports
net = ports["ports"]["net"]
run = json.load(open(run_path, encoding="utf-8"))
assert run["ports"]["net"] == net, run
assert "--net-backend" in run["argv"], run["argv"]
backend = run["argv"][run["argv"].index("--net-backend") + 1]
assert backend == f"socket-listen:127.0.0.1:{net}", backend
assert int(Path(pid_path).read_text(encoding="utf-8")) > 0
assert json.load(open(latest_path, encoding="utf-8"))["ports"]["net"] == net
out = Path(out_path).read_text(encoding="utf-8")
assert f"socket-listen:127.0.0.1:{net}" in out, out
assert f"PORT_NET:{net}" in out, out
assert f"PORTS_FILE:{ports_path}" in out, out
PY
python3 - "$LOCKS_DIR/ports.json" "$INSTANCE" <<'PY'
import json
import sys

registry = json.load(open(sys.argv[1], encoding="utf-8"))
assert all(
    not (lease["instance"] == sys.argv[2] and lease["run_id"] == "iso-port")
    for lease in registry["leases"]
), registry
PY

log "instance-run: invalid limits fail before boot"
if "$ROOT/scripts/instance-run.sh" --instance "$INSTANCE" --run-id iso-bad \
    --cpus 0 --batch > "$TMP/bad.out" 2> "$TMP/bad.err"; then
    die "invalid --cpus was accepted"
fi
grep -q "cpus must be positive" "$TMP/bad.err" ||
    die "invalid limit error not reported: $(cat "$TMP/bad.err")"

if "$ROOT/scripts/instance-run.sh" --instance "$INSTANCE" --run-id iso-bad-sb \
    --sandbox bogus --batch > "$TMP/bad-sb.out" 2> "$TMP/bad-sb.err"; then
    die "invalid --sandbox backend was accepted"
fi
grep -q "invalid sandbox backend" "$TMP/bad-sb.err" ||
    die "invalid sandbox error not reported: $(cat "$TMP/bad-sb.err")"

log "cgroup limits: enforcement probe"
if python3 "$ROOT/scripts/lib/cgroup_exec.py" --instance probe --run-id p1 \
    --memory 64M --pids 64 -- sh -c 'true' >/dev/null 2>&1; then
    "$ROOT/scripts/instance-run.sh" --instance "$INSTANCE" --run-id iso-limit \
        --mem-limit 64M --pids 64 --batch > "$TMP/limit.out" 2> "$TMP/limit.err"
    python3 - "$ws/run/sessions/iso-limit/limits.json" "$ws/run/sessions/iso-limit/run.json" <<'PY'
import json
import sys

limits = json.load(open(sys.argv[1], encoding="utf-8"))
assert limits["limits"]["memory"] == "64M", limits
assert limits["limits"]["pids"] == "64", limits
assert limits["backend"] in ("systemd-run", "direct-cgroup-v2"), limits
run = json.load(open(sys.argv[2], encoding="utf-8"))
assert run["limits"] == {"memory": "64M", "pids": "64"}, run
PY
else
    warn "SKIP cgroup limit enforcement: no writable cgroup v2 hierarchy or systemd session"
fi

log "sandbox: bubblewrap"
if command -v bwrap >/dev/null 2>&1 &&
    bwrap --die-with-parent --unshare-user --ro-bind / / --proc /proc -- true >/dev/null 2>&1; then
    "$ROOT/scripts/instance-run.sh" --instance "$INSTANCE" --run-id iso-bwrap \
        --sandbox=bwrap --batch > "$TMP/bwrap.out" 2> "$TMP/bwrap.err"
    python3 - "$ws/run/sessions/iso-bwrap/sandbox.json" "$TMP/bwrap.out" <<'PY'
import json
import sys
from pathlib import Path

meta = json.load(open(sys.argv[1], encoding="utf-8"))
assert meta["backend"] == "bwrap", meta
out = Path(sys.argv[2]).read_text(encoding="utf-8")
assert "ARGV:" in out, out
PY
    python3 - "$ws/config/instance.toml" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
needle = '[run]\nboot = "platform"\n'
assert needle in text
path.write_text(text.replace(needle, needle + 'sandbox = "bwrap"\n', 1), encoding="utf-8")
PY
    "$ROOT/scripts/instance-run.sh" --instance "$INSTANCE" --run-id iso-config-bwrap \
        --batch > "$TMP/config-bwrap.out" 2> "$TMP/config-bwrap.err"
    python3 - "$ws/run/sessions/iso-config-bwrap/sandbox.json" <<'PY'
import json
import sys

meta = json.load(open(sys.argv[1], encoding="utf-8"))
assert meta["backend"] == "bwrap", meta
PY
else
    warn "SKIP bubblewrap test: bwrap unavailable or user namespaces disabled"
fi

log "sandbox: OCI command construction"
cat > "$TMP/fake-runtime" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$FAKE_OCI_LOG"
exit 0
EOF
chmod +x "$TMP/fake-runtime"
FAKE_OCI_LOG="$TMP/oci.log"
CONTAINER_RUNTIME="$TMP/fake-runtime" \
RHETSIM_SANDBOX_IMAGE=test-image \
FAKE_OCI_LOG="$FAKE_OCI_LOG" \
    "$ROOT/scripts/instance-run.sh" --instance "$INSTANCE" --run-id iso-oci \
    --sandbox=oci --mem-limit 64M --pids 16 --batch \
    > "$TMP/oci.out" 2> "$TMP/oci.err"
grep -qx 'run' "$TMP/oci.log" || die "OCI runtime missing run: $(cat "$TMP/oci.log")"
grep -qx -- '--network' "$TMP/oci.log" || die "OCI runtime missing network flag"
grep -qx 'host' "$TMP/oci.log" || die "OCI runtime not using host network"
grep -qx "$ROOT:$ROOT" "$TMP/oci.log" || die "OCI runtime repo mount missing"
grep -qx 'test-image' "$TMP/oci.log" || die "OCI runtime image missing"
grep -qx "$ws/bin/rhetsim" "$TMP/oci.log" || die "OCI runtime command missing"
grep -qx -- '--memory' "$TMP/oci.log" || die "OCI runtime memory flag missing"
grep -qx '64M' "$TMP/oci.log" || die "OCI runtime memory value missing"
grep -qx -- '--pids-limit' "$TMP/oci.log" || die "OCI runtime pids flag missing"
grep -qx '16' "$TMP/oci.log" || die "OCI runtime pids value missing"
python3 - "$ws/run/sessions/iso-oci/sandbox.json" \
    "$ws/run/sessions/iso-oci/limits.json" <<'PY'
import json
import sys

meta = json.load(open(sys.argv[1], encoding="utf-8"))
assert meta["backend"] == "oci" and meta["image"] == "test-image", meta
assert meta["limits"] == {"memory": "64M", "pids": "16"}, meta
limits = json.load(open(sys.argv[2], encoding="utf-8"))
assert limits["backend"] == "oci-runtime", limits
assert limits["limits"] == {"memory": "64M", "pids": "16"}, limits
PY

log "isolation gate passed"
