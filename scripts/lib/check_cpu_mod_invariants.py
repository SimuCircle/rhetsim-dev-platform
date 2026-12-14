#!/usr/bin/env python3
"""Check the Phase 5B CPU-MOD architectural invariants in rhetsim."""

import re
import sys
from pathlib import Path


def strip_tests(text: str) -> str:
    match = re.search(r"^[ \t]*#\[cfg\(test\)\]", text, re.MULTILINE)
    return text[: match.start()] if match else text


def check_no_match(failures, root: Path, src: Path, pattern: re.Pattern, label: str):
    for path in sorted(root.rglob("*.rs")):
        text = path.read_text(encoding="utf-8")
        flow = strip_tests(text)
        for lineno, line in enumerate(flow.splitlines(), 1):
            if pattern.search(line):
                rel = path.relative_to(src).as_posix()
                failures.append(f"{rel}:{lineno}: {label}: {line.strip()}")


def main() -> int:
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} <rhetsim-src>", file=sys.stderr)
        return 2
    src = Path(sys.argv[1])
    if not src.is_dir():
        print(f"missing rhetsim source directory: {src}", file=sys.stderr)
        return 1

    failures = []
    entry = src / "entry"
    cpu = src / "components" / "cpu"
    accel = src / "components" / "accel"
    tcg_src = src / "foundation" / "rhetsim-tcg" / "src"
    profile_src = src / "foundation" / "rhetsim-cpu-profile" / "src"

    # 1. Host-backend seam: CPU components do not import the x86_64 backend
    #    directly and no host/JIT code hardcodes SystemV.
    check_no_match(
        failures,
        cpu,
        src,
        re.compile(r"host_backends::x86_64"),
        "CPU component imports host_backends::x86_64",
    )
    check_no_match(
        failures,
        cpu,
        src,
        re.compile(r"CallConv::SystemV"),
        "guest JIT hardcodes CallConv::SystemV",
    )
    check_no_match(
        failures,
        tcg_src,
        src,
        re.compile(r"CallConv::SystemV"),
        "host backend hardcodes CallConv::SystemV",
    )

    # 2. CPU CK: entry and accelerator components do not call raw CPU
    #    constructors; construction goes through the CPU component factories.
    ctor_re = re.compile(r"\b(?:RiscvCpu|ArmCpu)::(?:new|with_bus|with_bus_type)\b")
    for root in (entry, accel):
        check_no_match(
            failures,
            root,
            src,
            ctor_re,
            "direct CPU constructor outside CPU class factory",
        )

    # 3. Generic profile crate: per-arch modules + generic descriptor/lookup.
    for name in ("riscv.rs", "arm.rs", "aarch64.rs"):
        if not (profile_src / name).is_file():
            failures.append(f"missing CPU profile module: {name}")
    profile_lib = (profile_src / "lib.rs").read_text(encoding="utf-8")
    for needle in ("pub struct CpuProfileDesc", "pub fn lookup("):
        if needle not in profile_lib:
            failures.append(f"rhetsim-cpu-profile/src/lib.rs: missing `{needle}`")

    # 4. Manifest and DTB consume the generic profile interface, not the
    #    RISC-V-specific selector type.
    for rel_root in (
        "simulator/rhetsim-manifest/src",
        "simulator/rhetsim-dtb/src",
    ):
        check_no_match(
            failures,
            src / rel_root,
            src,
            re.compile(r"\bRiscvCpuType\b"),
            "manifest/DTB uses RiscvCpuType directly",
        )

    # 5. Boot and DTB are dispatched per architecture.
    for rel in (
        "entry/rhetsim-cli/src/boot/arch/mod.rs",
        "entry/rhetsim-cli/src/boot/arch/riscv/mod.rs",
        "entry/rhetsim-cli/src/boot/arch/riscv/child_dtb.rs",
        "simulator/rhetsim-dtb/src/riscv.rs",
        "simulator/rhetsim-dtb/src/aarch64.rs",
    ):
        if not (src / rel).is_file():
            failures.append(f"missing arch module: {rel}")

    if failures:
        print("Phase 5B CPU-MOD invariant check failed:")
        for failure in failures:
            print(f"  {failure}")
        return 1
    print("Phase 5B CPU-MOD invariants OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
