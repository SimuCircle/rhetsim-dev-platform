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

    # 5. System description is contract-driven: architecture DTB modules are
    #    gone and the DTB container is a generic SystemDescSink.
    contract = src / "foundation" / "rhetsim-kit" / "src" / "system_desc.rs"
    if not contract.is_file():
        failures.append("missing system description contract: foundation/rhetsim-kit/src/system_desc.rs")
    else:
        text = contract.read_text(encoding="utf-8")
        for needle in ("pub trait SystemDescriber", "pub trait SystemDescSink", "pub struct SystemDescCtx"):
            if needle not in text:
                failures.append(f"system_desc.rs: missing `{needle}`")
    for rel in (
        "simulator/rhetsim-dtb/src/riscv.rs",
        "simulator/rhetsim-dtb/src/aarch64.rs",
    ):
        if (src / rel).exists():
            failures.append(f"architecture DTB module remains: {rel}")
    dtb_lib = src / "simulator" / "rhetsim-dtb" / "src" / "lib.rs"
    if not dtb_lib.is_file():
        failures.append("missing simulator/rhetsim-dtb/src/lib.rs")
    else:
        text = dtb_lib.read_text(encoding="utf-8")
        if "impl SystemDescSink for DtbWriter" not in text:
            failures.append("rhetsim-dtb: DtbWriter is not a SystemDescSink")
        for needle in ("CpuArch", "rhetsim_cpu_profile"):
            if needle in text:
                failures.append(f"rhetsim-dtb: architecture coupling `{needle}` remains")
    manifest_dtb = src / "simulator" / "rhetsim-manifest" / "src" / "plans" / "dtb.rs"
    if manifest_dtb.is_file() and "riscv,isa" in manifest_dtb.read_text(encoding="utf-8"):
        failures.append("manifest/plans/dtb.rs: platform still reads riscv,isa")
    validator = src / "simulator" / "rhetsim-manifest" / "src" / "pipeline" / "validator.rs"
    if validator.is_file() and "read_dts_isa" in validator.read_text(encoding="utf-8"):
        failures.append("validator: platform still reads board DTS ISA")

    if failures:
        print("Phase 5B CPU-MOD invariant check failed:")
        for failure in failures:
            print(f"  {failure}")
        return 1
    print("Phase 5B CPU-MOD invariants OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
