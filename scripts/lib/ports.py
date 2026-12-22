#!/usr/bin/env python3
"""Per-instance TCP port allocation and `{port:NAME}` placeholder expansion.

The registry lives in `workspace/locks/ports.json` and is mutated under an
exclusive flock on `workspace/locks/ports.lock`, so parallel instance runs can
allocate without racing. Leases whose owner PID is gone are reclaimed
automatically. Each run records its mapping in
`workspace/instances/<name>/run/sessions/<run-id>/ports.json`.
"""
from __future__ import annotations

import argparse
import contextlib
import datetime
import fcntl
import hashlib
import json
import os
import re
import socket
import sys
import tempfile
from pathlib import Path

PLACEHOLDER_RE = re.compile(r"\{port:([A-Za-z0-9_.-]+)\}")
NAME_RE = re.compile(r"^[A-Za-z0-9_.-]+$")
DEFAULT_START = 40000
DEFAULT_END = 49999


def now_iso() -> str:
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def atomic_write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(text)
        os.replace(tmp, path)
    except BaseException:
        with contextlib.suppress(FileNotFoundError):
            os.unlink(tmp)
        raise


def pid_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError:
        return False
    try:
        stat = Path(f"/proc/{pid}/stat").read_text(encoding="utf-8")
    except OSError:
        return True
    # The state follows the parenthesized command name.
    tail = stat.rsplit(")", 1)[-1].strip().split()
    return bool(tail) and tail[0] != "Z"


@contextlib.contextmanager
def locked_registry(locks_dir: Path):
    locks_dir.mkdir(parents=True, exist_ok=True)
    lock_path = locks_dir / "ports.lock"
    state_path = locks_dir / "ports.json"
    with lock_path.open("a+", encoding="utf-8") as lock:
        fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
        try:
            data = json.loads(state_path.read_text(encoding="utf-8"))
        except (FileNotFoundError, ValueError):
            data = {"schema_version": 1, "leases": []}
        leases = data.get("leases")
        if not isinstance(leases, list):
            leases = []
        data = {"schema_version": 1, "leases": leases}
        data["leases"] = [lease for lease in leases if pid_alive(int(lease.get("pid", 0)))]
        try:
            yield data, state_path
        finally:
            atomic_write(state_path, json.dumps(data, indent=2, sort_keys=True) + "\n")


def port_range() -> tuple[int, int]:
    def parse(name: str, default: int) -> int:
        raw = os.environ.get(name, "").strip()
        if not raw:
            return default
        try:
            value = int(raw)
        except ValueError:
            raise SystemExit(f"ports: {name} must be an integer, got {raw!r}")
        if not 1 <= value <= 65535:
            raise SystemExit(f"ports: {name} must be within 1..65535, got {value}")
        return value

    start = parse("RHETSIM_PORT_START", DEFAULT_START)
    end = parse("RHETSIM_PORT_END", DEFAULT_END)
    if start > end:
        raise SystemExit(f"ports: RHETSIM_PORT_START ({start}) is greater than RHETSIM_PORT_END ({end})")
    return start, end


def port_available(port: int) -> bool:
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        sock.bind(("0.0.0.0", port))
        return True
    except OSError:
        return False
    finally:
        sock.close()


def allocate(args: argparse.Namespace) -> int:
    names: list[str] = []
    for raw in args.name:
        for name in raw.split(","):
            name = name.strip()
            if not name:
                continue
            if not NAME_RE.fullmatch(name):
                raise SystemExit(f"ports: invalid port name {name!r}")
            if name not in names:
                names.append(name)

    locks_dir = Path(args.locks_dir)
    pid = args.pid if args.pid is not None else os.getpid()
    with locked_registry(locks_dir) as (data, _state):
        leases = data["leases"]
        leases[:] = [
            lease
            for lease in leases
            if not (lease.get("instance") == args.instance and lease.get("run_id") == args.run_id)
        ]
        used = {
            int(port)
            for lease in leases
            for port in (lease.get("ports") or {}).values()
        }
        start, end = port_range()
        span = end - start + 1
        ports: dict[str, int] = {}
        for name in names:
            seed = hashlib.sha256(f"{args.instance}:{name}".encode("utf-8")).digest()
            offset = int.from_bytes(seed[:8], "big") % span
            chosen = None
            for i in range(span):
                candidate = start + (offset + i) % span
                if candidate in used or candidate in ports.values():
                    continue
                if port_available(candidate):
                    chosen = candidate
                    break
            if chosen is None:
                raise SystemExit(
                    f"ports: no free TCP port in {start}..{end} for {args.instance}/{name}"
                )
            ports[name] = chosen
            used.add(chosen)
        if names:
            leases.append(
                {
                    "instance": args.instance,
                    "run_id": args.run_id,
                    "pid": pid,
                    "ports": ports,
                    "acquired_at": now_iso(),
                }
            )

    payload = {
        "schema_version": 1,
        "instance": args.instance,
        "run_id": args.run_id,
        "pid": pid,
        "ports": ports,
        "acquired_at": now_iso(),
    }
    text = json.dumps(payload, indent=2, sort_keys=True) + "\n"
    if args.output:
        atomic_write(Path(args.output), text)
    if args.latest_output:
        atomic_write(Path(args.latest_output), text)
    if args.print_json:
        sys.stdout.write(text)
    return 0


def release(args: argparse.Namespace) -> int:
    locks_dir = Path(args.locks_dir)
    state_path = locks_dir / "ports.json"
    if not state_path.exists() and not (locks_dir / "ports.lock").exists():
        return 0
    with locked_registry(locks_dir) as (data, _state):
        kept = []
        for lease in data["leases"]:
            if lease.get("instance") != args.instance:
                kept.append(lease)
                continue
            if args.run_id and lease.get("run_id") != args.run_id:
                kept.append(lease)
        data["leases"] = kept
    return 0


def load_ports(path: Path) -> dict:
    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        raise SystemExit(f"ports: missing ports file {path}")
    except ValueError as exc:
        raise SystemExit(f"ports: invalid JSON in {path}: {exc}")
    ports = payload.get("ports")
    if not isinstance(ports, dict):
        raise SystemExit(f"ports: {path} has no ports mapping")
    return ports


def expand(args: argparse.Namespace) -> int:
    ports = load_ports(Path(args.file))
    values = args.args
    if args.env:
        keys = set()
        for name, value in sorted(ports.items()):
            key = "RHETSIM_PORT_" + re.sub(r"[^A-Za-z0-9]", "_", name).upper()
            if key in keys:
                raise SystemExit(f"ports: port names collide on env var {key}")
            keys.add(key)
            sys.stdout.write(f"{key}={int(value)}\n")
        return 0

    out: list[bytes] = []
    for value in values:
        def repl(match: re.Match) -> str:
            name = match.group(1)
            if name not in ports:
                raise SystemExit(f"ports: placeholder {match.group(0)} is not allocated")
            return str(ports[name])

        out.append(PLACEHOLDER_RE.sub(repl, value).encode("utf-8") + b"\0")
    sys.stdout.buffer.write(b"".join(out))
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    sub = ap.add_subparsers(dest="cmd", required=True)

    alloc = sub.add_parser("allocate")
    alloc.add_argument("--locks-dir", required=True)
    alloc.add_argument("--instance", required=True)
    alloc.add_argument("--run-id", required=True)
    alloc.add_argument("--pid", type=int, default=None)
    alloc.add_argument("--name", action="append", default=[])
    alloc.add_argument("--output")
    alloc.add_argument("--latest-output")
    alloc.add_argument("--print-json", action="store_true")
    alloc.set_defaults(func=allocate)

    rel = sub.add_parser("release")
    rel.add_argument("--locks-dir", required=True)
    rel.add_argument("--instance", required=True)
    rel.add_argument("--run-id")
    rel.set_defaults(func=release)

    exp = sub.add_parser("expand")
    exp.add_argument("--file", required=True)
    exp.add_argument("--env", action="store_true")
    exp.add_argument("args", nargs="*")
    exp.set_defaults(func=expand)

    ns = ap.parse_args()
    if ns.cmd == "expand" and ns.env:
        if ns.args:
            ap.error("expand --env does not take positional arguments")
    return ns.func(ns)


if __name__ == "__main__":
    sys.exit(main())
