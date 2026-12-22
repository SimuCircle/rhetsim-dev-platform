#!/usr/bin/env python3
"""Run an instance command under cgroup v2 resource limits.

Supported limits map to cgroup v2 files (or systemd-run scope properties):

  cpus       CPUQuota=<percent>% / cpu.max
  memory     MemoryMax=<bytes> / memory.max
  pids       TasksMax=<n> / pids.max
  io-weight  IOWeight=<w> / io.weight ("default <w>")

On a root/direct-writable cgroup v2 hierarchy the helper creates a dedicated
per-run cgroup, writes the limits, forks the command into it and removes the
cgroup on exit. With a rootless user session it uses `systemd-run --user
--scope --collect`; a tiny scope-side verifier checks that the requested
controllers were actually delegated, so limits fail closed instead of being
silently ignored.
"""
from __future__ import annotations

import argparse
import contextlib
import datetime
import decimal
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

CONTROLLERS = {
    "cpus": "cpu",
    "memory": "memory",
    "pids": "pids",
    "io_weight": "io",
}
MEMORY_RE = re.compile(r"^\s*(\d+(?:\.\d+)?)\s*([KMGTPE]?)(?:i?B)?\s*$", re.IGNORECASE)
FACTORS = {
    "": 1,
    "K": 1024,
    "M": 1024**2,
    "G": 1024**3,
    "T": 1024**4,
    "P": 1024**5,
    "E": 1024**6,
}


class LimitError(Exception):
    pass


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


def parse_limits(opts: argparse.Namespace) -> tuple[dict, dict]:
    """Return (normalized limits, metadata limits)."""
    normalized: dict = {}
    meta: dict = {}
    if opts.cpus:
        raw = opts.cpus.strip()
        try:
            cpus = decimal.Decimal(raw.rstrip("%"))
        except decimal.InvalidOperation:
            raise LimitError(f"invalid cpus value {opts.cpus!r}")
        if raw.endswith("%"):
            cpus = cpus / 100
        if cpus <= 0:
            raise LimitError("cpus must be positive")
        quota_us = int((cpus * 100000).to_integral_value(rounding=decimal.ROUND_HALF_UP))
        if quota_us <= 0:
            raise LimitError("cpus value is too small")
        percent = (cpus * 100).normalize()
        percent_text = format(percent, "f").rstrip("0").rstrip(".")
        normalized["cpus"] = {
            "decimal": cpus,
            "quota_us": quota_us,
            "period_us": 100000,
            "percent": percent_text,
        }
        meta["cpus"] = raw

    if opts.memory:
        raw = opts.memory.strip()
        match = MEMORY_RE.fullmatch(raw)
        if not match:
            raise LimitError(f"invalid memory size {opts.memory!r} (use e.g. 512M or 2G)")
        value = decimal.Decimal(match.group(1)) * FACTORS[match.group(2).upper()]
        memory_bytes = int(value)
        if memory_bytes <= 0:
            raise LimitError("memory limit must be positive")
        normalized["memory"] = {"bytes": memory_bytes}
        meta["memory"] = raw

    if opts.pids:
        just_digits = opts.pids.strip().isdigit()
        if not just_digits or int(opts.pids) <= 0:
            raise LimitError(f"invalid pids value {opts.pids!r}")
        normalized["pids"] = {"value": int(opts.pids)}
        meta["pids"] = opts.pids.strip()

    if opts.io_weight:
        if not opts.io_weight.strip().isdigit():
            raise LimitError(f"invalid io-weight value {opts.io_weight!r}")
        weight = int(opts.io_weight)
        if not 1 <= weight <= 10000:
            raise LimitError("io-weight must be within 1..10000")
        normalized["io_weight"] = {"value": weight}
        meta["io_weight"] = str(weight)

    return normalized, meta


def requested_controllers(normalized: dict) -> list[str]:
    return [CONTROLLERS[key] for key in ("cpus", "memory", "pids", "io_weight") if key in normalized]


def write_file(path: Path, value: str) -> None:
    try:
        path.write_text(value, encoding="utf-8")
    except OSError as exc:
        raise LimitError(f"failed to write {path}: {exc}")


def enable_controllers(cgdir: Path, controllers: list[str]) -> None:
    available = set((cgdir / "cgroup.controllers").read_text(encoding="utf-8").split())
    wanted = [controller for controller in controllers if controller in available]
    missing = sorted(set(controllers) - set(wanted))
    if missing:
        raise LimitError(
            f"cgroup controllers unavailable in {cgdir}: {', '.join(missing)}"
        )
    if not wanted:
        return
    try:
        (cgdir / "cgroup.subtree_control").write_text(
            " ".join(f"+{controller}" for controller in wanted) + "\n",
            encoding="utf-8",
        )
    except OSError as exc:
        raise LimitError(
            f"failed to enable controllers in {cgdir}/cgroup.subtree_control: {exc} "
            "(the cgroup may contain processes or not be delegated)"
        )


def direct_base_path() -> tuple[Path, bool] | None:
    """Return (writable base cgroup directory, needs_root_enable) or None."""
    env_base = os.environ.get("RHETSIM_CGROUP_BASE", "").strip()
    if env_base:
        base = Path(env_base)
        if not base.exists():
            try:
                base.mkdir(parents=True, exist_ok=True)
            except OSError:
                return None
        if not (base / "cgroup.controllers").is_file() or not os.access(base, os.W_OK):
            return None
        return base, False
    root = Path("/sys/fs/cgroup")
    if not (root / "cgroup.controllers").is_file() or not os.access(root, os.W_OK):
        return None
    base = root / "rhetsim"
    try:
        base.mkdir(exist_ok=True)
    except OSError:
        return None
    if not (base / "cgroup.controllers").is_file() or not os.access(base, os.W_OK):
        return None
    return base, True


def sanitize_unit(text: str) -> str:
    return re.sub(r"[^A-Za-z0-9_.-]", "_", text)


def systemd_run_command(instance: str, run_id: str, normalized: dict) -> list[str]:
    binary = shutil.which("systemd-run")
    if not binary:
        raise LimitError("systemd-run is not available")
    prefix = [binary]
    if os.getuid() != 0:
        prefix.append("--user")
    unit = sanitize_unit(f"rhetsim-{instance}-{run_id}")[:200]
    args = prefix + ["--scope", "--collect", "-q", "--unit", unit]
    if "cpus" in normalized:
        args += ["-p", f"CPUQuota={normalized['cpus']['percent']}%"]
    if "memory" in normalized:
        args += ["-p", f"MemoryMax={normalized['memory']['bytes']}"]
    if "pids" in normalized:
        args += ["-p", f"TasksMax={normalized['pids']['value']}"]
    if "io_weight" in normalized:
        args += ["-p", f"IOWeight={normalized['io_weight']['value']}"]
    return args, unit


def systemd_available() -> bool:
    binary = shutil.which("systemd-run")
    if not binary:
        return False
    if os.getuid() != 0:
        if not (os.environ.get("XDG_RUNTIME_DIR") or os.environ.get("DBUS_SESSION_BUS_ADDRESS")):
            return False
    probe = [binary]
    if os.getuid() != 0:
        probe.append("--user")
    probe += ["--scope", "--collect", "-q", "--", "true"]
    try:
        result = subprocess.run(
            probe, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10
        )
    except (OSError, subprocess.TimeoutExpired):
        return False
    return result.returncode == 0


def current_cgroup_dir() -> Path | None:
    try:
        text = Path("/proc/self/cgroup").read_text(encoding="utf-8")
    except OSError:
        return None
    for line in text.splitlines():
        if line.startswith("0::"):
            rel = line[3:].strip()
            root = Path("/sys/fs/cgroup")
            candidate = root / rel.lstrip("/") if rel not in ("", "/") else root
            return candidate
    return None


def verify_scope_limits(normalized: dict) -> None:
    cgdir = current_cgroup_dir()
    if cgdir is None or not cgdir.is_dir():
        raise LimitError("cannot locate the systemd scope cgroup")
    if "cpus" in normalized:
        path = cgdir / "cpu.max"
        if not path.is_file():
            raise LimitError(
                f"cpu controller is not delegated to the scope ({path} missing); "
                "CPU limits need a writable cgroup v2 hierarchy or delegated cpu controller"
            )
        tokens = path.read_text(encoding="utf-8").split()
        if len(tokens) < 2 or tokens[0] == "max":
            raise LimitError(f"CPU limit was not applied to the scope ({path} = {' '.join(tokens)})")
        try:
            quota = decimal.Decimal(tokens[0])
            period = decimal.Decimal(tokens[1])
            actual = quota / period
        except (decimal.InvalidOperation, ZeroDivisionError):
            raise LimitError(f"unexpected cpu.max content in {path}: {' '.join(tokens)}")
        requested = normalized["cpus"]["decimal"]
        tolerance = max(decimal.Decimal("0.01"), requested * decimal.Decimal("0.01"))
        if abs(actual - requested) > tolerance:
            raise LimitError(
                f"CPU limit mismatch in {path}: requested {requested}, got {actual}"
            )
    if "memory" in normalized:
        path = cgdir / "memory.max"
        if not path.is_file():
            raise LimitError(f"memory controller is not delegated to the scope ({path} missing)")
        expected = str(normalized["memory"]["bytes"])
        actual = path.read_text(encoding="utf-8").strip()
        if actual != expected:
            raise LimitError(f"memory limit mismatch in {path}: requested {expected}, got {actual!r}")
    if "pids" in normalized:
        path = cgdir / "pids.max"
        if not path.is_file():
            raise LimitError(f"pids controller is not delegated to the scope ({path} missing)")
        expected = str(normalized["pids"]["value"])
        actual = path.read_text(encoding="utf-8").strip()
        if actual != expected:
            raise LimitError(f"pids limit mismatch in {path}: requested {expected}, got {actual!r}")
    if "io_weight" in normalized:
        path = cgdir / "io.weight"
        if not path.is_file():
            raise LimitError(f"io controller is not delegated to the scope ({path} missing)")
        expected = str(normalized["io_weight"]["value"])
        if expected not in path.read_text(encoding="utf-8").split():
            raise LimitError(f"io.weight limit mismatch in {path}: requested {expected}")


def run_direct(
    base: Path,
    needs_root_enable: bool,
    instance: str,
    run_id: str,
    normalized: dict,
    meta_limits: dict,
    meta_path: str | None,
    command: list[str],
) -> int:
    controllers = requested_controllers(normalized)
    if needs_root_enable:
        root = base.parent
        root_controllers = set((root / "cgroup.controllers").read_text(encoding="utf-8").split())
        enable = [controller for controller in controllers if controller in root_controllers]
        missing = sorted(set(controllers) - set(enable))
        if missing:
            raise LimitError(f"cgroup controllers unavailable at {root}: {', '.join(missing)}")
        try:
            (root / "cgroup.subtree_control").write_text(
                " ".join(f"+{controller}" for controller in enable) + "\n",
                encoding="utf-8",
            )
        except OSError as exc:
            raise LimitError(f"failed to enable controllers at {root}/cgroup.subtree_control: {exc}")
    enable_controllers(base, controllers)

    name = sanitize_unit(f"run-{instance}-{run_id}")
    cgdir = base / name
    if cgdir.exists():
        try:
            cgdir.rmdir()
        except OSError:
            raise LimitError(f"cgroup directory already exists and is in use: {cgdir}")
    try:
        cgdir.mkdir()
    except OSError as exc:
        raise LimitError(f"failed to create cgroup {cgdir}: {exc}")

    try:
        if "cpus" in normalized:
            info = normalized["cpus"]
            write_file(cgdir / "cpu.max", f"{info['quota_us']} {info['period_us']}\n")
        if "memory" in normalized:
            write_file(cgdir / "memory.max", f"{normalized['memory']['bytes']}\n")
        if "pids" in normalized:
            write_file(cgdir / "pids.max", f"{normalized['pids']['value']}\n")
        if "io_weight" in normalized:
            write_file(cgdir / "io.weight", f"default {normalized['io_weight']['value']}\n")

        metadata = {
            "schema_version": 1,
            "backend": "direct-cgroup-v2",
            "instance": instance,
            "run_id": run_id,
            "cgroup": str(cgdir),
            "limits": meta_limits,
            "started_at": now_iso(),
        }
        if meta_path:
            atomic_write(Path(meta_path), json.dumps(metadata, indent=2, sort_keys=True) + "\n")

        child = os.fork()
        if child == 0:
            try:
                for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
                    signal.signal(sig, signal.SIG_DFL)
                (cgdir / "cgroup.procs").write_text(f"{os.getpid()}\n", encoding="utf-8")
                os.execvp(command[0], command)
            except BaseException as exc:  # pragma: no cover - child error path
                print(f"cgroup: failed to exec in cgroup: {exc}", file=sys.stderr)
                os._exit(127)

        def forward_term(signum, _frame):
            with contextlib.suppress(ProcessLookupError):
                os.kill(child, signum)

        # Terminal-generated SIGINT/SIGHUP already reach the child in the same
        # foreground process group; the parent stays alive for cgroup cleanup.
        signal.signal(signal.SIGINT, signal.SIG_IGN)
        signal.signal(signal.SIGHUP, signal.SIG_IGN)
        signal.signal(signal.SIGTERM, forward_term)

        status = 0
        while True:
            try:
                _, status = os.waitpid(child, 0)
                break
            except InterruptedError:
                continue

        if os.WIFEXITED(status):
            rc = os.WEXITSTATUS(status)
        elif os.WIFSIGNALED(status):
            rc = 128 + os.WTERMSIG(status)
        else:
            rc = 1
    finally:
        cleanup_cgroup(cgdir)

    metadata["ended_at"] = now_iso()
    metadata["exit_code"] = rc
    if meta_path:
        atomic_write(Path(meta_path), json.dumps(metadata, indent=2, sort_keys=True) + "\n")
    return rc


def cleanup_cgroup(cgdir: Path) -> None:
    if not cgdir.exists():
        return
    try:
        cgdir.rmdir()
        return
    except OSError:
        pass
    with contextlib.suppress(OSError):
        (cgdir / "cgroup.kill").write_text("1\n", encoding="utf-8")
    for _ in range(20):
        time.sleep(0.05)
        try:
            cgdir.rmdir()
            return
        except OSError:
            continue
    print(f"cgroup: warning: could not remove {cgdir}", file=sys.stderr)


def parse_args(argv: list[str]) -> tuple[argparse.Namespace, list[str]]:
    parser = argparse.ArgumentParser(prog="cgroup_exec.py")
    parser.add_argument("--instance", default="instance")
    parser.add_argument("--run-id", default="run")
    parser.add_argument("--cpus")
    parser.add_argument("--memory")
    parser.add_argument("--pids")
    parser.add_argument("--io-weight")
    parser.add_argument("--meta")
    parser.add_argument("--mode", default=os.environ.get("RHETSIM_CGROUP_MODE", "auto"))
    parser.add_argument("--verify-scope", action="store_true")
    parser.add_argument("--validate", action="store_true")
    if "--" in argv:
        index = argv.index("--")
        options = argv[:index]
        command = argv[index + 1 :]
    else:
        options = argv
        command = []
    ns = parser.parse_args(options)
    if ns.validate:
        return ns, command
    if "--" not in argv or not command:
        parser.error("a command is required after --")
    return ns, command


def main(argv: list[str] | None = None) -> int:
    ns, command = parse_args(sys.argv[1:] if argv is None else argv)
    try:
        normalized, meta_limits = parse_limits(ns)
        if ns.validate:
            summary = {
                "limits": meta_limits,
                "cpus_quota_us": normalized.get("cpus", {}).get("quota_us"),
                "memory_max_bytes": normalized.get("memory", {}).get("bytes"),
                "pids_max": normalized.get("pids", {}).get("value"),
                "io_weight": normalized.get("io_weight", {}).get("value"),
            }
            print(json.dumps(summary, sort_keys=True))
            return 0
        if not normalized:
            return exec_command(command)
        if ns.verify_scope:
            verify_scope_limits(normalized)
            os.execvp(command[0], command)
        mode = ns.mode
        if mode not in ("auto", "direct", "systemd"):
            raise LimitError(f"unknown cgroup mode {mode!r} (expected auto, direct or systemd)")

        if mode == "direct":
            base = direct_base_path()
            if base is None:
                raise LimitError(
                    "direct cgroup mode requested but no writable cgroup v2 hierarchy exists; "
                    "set RHETSIM_CGROUP_BASE to a delegated cgroup directory"
                )
            return run_direct(base[0], base[1], ns.instance, ns.run_id, normalized,
                              meta_limits, ns.meta, command)

        if mode == "systemd":
            if not systemd_available():
                raise LimitError("systemd-run user/system session is not available")
            return run_systemd(ns, normalized, meta_limits, command)

        base = direct_base_path()
        if base is not None:
            return run_direct(base[0], base[1], ns.instance, ns.run_id, normalized,
                              meta_limits, ns.meta, command)
        if systemd_available():
            return run_systemd(ns, normalized, meta_limits, command)
        raise LimitError(
            "cgroup limits requested but no writable cgroup v2 hierarchy or systemd "
            "session is available; set RHETSIM_CGROUP_BASE to a delegated cgroup directory"
        )
    except LimitError as exc:
        print(f"cgroup: {exc}", file=sys.stderr)
        return 1


def exec_command(command: list[str]) -> int:
    os.execvp(command[0], command)
    return 127  # pragma: no cover


def run_systemd(
    ns: argparse.Namespace,
    normalized: dict,
    meta_limits: dict,
    command: list[str],
) -> int:
    prefix, unit = systemd_run_command(ns.instance, ns.run_id, normalized)
    verifier = [sys.executable, os.path.abspath(__file__), "--verify-scope"]
    if "cpus" in normalized:
        verifier += ["--cpus", meta_limits["cpus"]]
    if "memory" in normalized:
        verifier += ["--memory", meta_limits["memory"]]
    if "pids" in normalized:
        verifier += ["--pids", meta_limits["pids"]]
    if "io_weight" in normalized:
        verifier += ["--io-weight", meta_limits["io_weight"]]
    verifier += ["--"] + command
    metadata = {
        "schema_version": 1,
        "backend": "systemd-run",
        "instance": ns.instance,
        "run_id": ns.run_id,
        "unit": f"{unit}.scope",
        "limits": meta_limits,
        "started_at": now_iso(),
    }
    if ns.meta:
        atomic_write(Path(ns.meta), json.dumps(metadata, indent=2, sort_keys=True) + "\n")
    os.execvp(prefix[0], prefix + ["--"] + verifier)
    return 127  # pragma: no cover


if __name__ == "__main__":
    sys.exit(main())
