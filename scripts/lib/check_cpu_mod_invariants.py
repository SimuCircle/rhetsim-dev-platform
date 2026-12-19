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

    # 3. Profile contract: profile tables are owned by CPU components; the
    #    generic profile crate / CpuArch dispatch is gone.
    if (src / "foundation" / "rhetsim-cpu-profile").exists():
        failures.append("generic CPU profile crate remains: foundation/rhetsim-cpu-profile")
    if (src / "components" / "cpu" / "rhetsim-cpu-riscv" / "src" / "frontend" / "profile.rs").exists():
        failures.append(
            "RISC-V profile module remains under frontend/: components/cpu/rhetsim-cpu-riscv/src/frontend/profile.rs"
        )
    riscv_profile = (
        src / "components" / "cpu" / "rhetsim-cpu-riscv" / "src" / "isa" / "profile.rs"
    )
    if not riscv_profile.is_file():
        failures.append(
            "missing component-owned RISC-V profile module: components/cpu/rhetsim-cpu-riscv/src/isa/profile.rs"
        )
    else:
        text = riscv_profile.read_text(encoding="utf-8")
        for needle in (
            "pub enum RiscvCpuType",
            "fn aliases(",
            "pub fn profile_descriptors(",
            "ProfileDescriptor",
        ):
            if needle not in text:
                failures.append(f"rhetsim-cpu-riscv/src/isa/profile.rs: missing `{needle}`")
    arm_profile = (
        src / "components" / "cpu" / "rhetsim-cpu-arm" / "src" / "isa" / "profile.rs"
    )
    if not arm_profile.is_file():
        failures.append(
            "missing component-owned ARM profile module: components/cpu/rhetsim-cpu-arm/src/isa/profile.rs"
        )
    else:
        text = arm_profile.read_text(encoding="utf-8")
        for needle in (
            "ArmProfileFamily",
            "pub enum ArmCpuType",
            "pub fn profile_descriptors(",
        ):
            if needle not in text:
                failures.append(f"rhetsim-cpu-arm/src/isa/profile.rs: missing `{needle}`")
    for kind in ("rhetsim-cpu-riscv", "rhetsim-cpu-arm"):
        isa_mod = src / "components" / "cpu" / kind / "src" / "isa" / "mod.rs"
        if isa_mod.is_file() and "pub mod profile;" not in isa_mod.read_text(encoding="utf-8"):
            failures.append(f"{kind}: isa/mod.rs does not expose profile module")
    kit_class = src / "foundation" / "rhetsim-kit" / "src" / "class.rs"
    if not kit_class.is_file():
        failures.append("missing component class contract: foundation/rhetsim-kit/src/class.rs")
    else:
        text = kit_class.read_text(encoding="utf-8")
        for needle in (
            "pub struct ProfileDescriptor",
            "pub profiles: Vec<ProfileDescriptor>",
        ):
            if needle not in text:
                failures.append(f"rhetsim-kit/src/class.rs: missing `{needle}`")
    for kind in ("rhetsim-cpu-riscv", "rhetsim-cpu-arm"):
        class_file = src / "components" / "cpu" / kind / "src" / "system" / "class.rs"
        if not class_file.is_file():
            failures.append(f"{kind}: missing system/class.rs component class definition")
        elif ".profiles(" not in class_file.read_text(encoding="utf-8"):
            failures.append(f"{kind}: component class does not register profiles")

    # 4. Platform/foundation code does not depend on per-arch profile types or
    #    the removed generic CpuArch dispatch.
    generic_profile_re = re.compile(
        r"\b(?:rhetsim_cpu_profile|CpuArch|CpuProfileDesc|from_unit_kind|has_profiles)\b"
    )
    for rel_root in ("simulator", "entry", "foundation"):
        check_no_match(
            failures,
            src / rel_root,
            src,
            generic_profile_re,
            "platform/foundation uses removed generic profile API",
        )
    for rel_root in ("simulator", "entry"):
        check_no_match(
            failures,
            src / rel_root,
            src,
            re.compile(r"\bRiscvCpuType\b"),
            "platform uses RiscvCpuType directly",
        )
    layers = src / "simulator" / "rhetsim-manifest" / "src" / "data" / "layers.rs"
    if layers.is_file():
        text = layers.read_text(encoding="utf-8")
        if "materialize_cpu_profile" in text:
            failures.append("manifest/layers.rs: layer cpu_profile still materialized into CPU units")
    validator = src / "simulator" / "rhetsim-manifest" / "src" / "pipeline" / "validator.rs"
    if validator.is_file():
        text = validator.read_text(encoding="utf-8")
        for needle in ("effective_profile", "check_x86_unit_config"):
            if needle in text:
                failures.append(f"validator.rs: platform profile/arch logic remains `{needle}`")
    boot_plan = src / "entry" / "rhetsim-cli" / "src" / "boot" / "plan.rs"
    if boot_plan.is_file() and "detect_root_arch" in boot_plan.read_text(encoding="utf-8"):
        failures.append("boot/plan.rs: architecture root detection remains")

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

    # 6. Control-plane endpoints (B6): generic ShutdownSink/Console contracts
    #    replace RISC-V finisher/console specialization in platform code.
    host = src / "foundation" / "rhetsim-core" / "src" / "host.rs"
    if not host.is_file():
        failures.append("missing foundation/rhetsim-core/src/host.rs")
    else:
        text = host.read_text(encoding="utf-8")
        for needle in ("pub enum ExitKind", "pub struct ExitRequest", "pub trait ShutdownSink"):
            if needle not in text:
                failures.append(f"core host.rs: missing `{needle}`")
    unit_src = src / "foundation" / "rhetsim-core" / "src" / "unit.rs"
    if unit_src.is_file():
        text = unit_src.read_text(encoding="utf-8")
        if "fn shutdown_sink(" not in text:
            failures.append("core unit.rs: missing Unit::shutdown_sink accessor")
        if "fn reset_requested(" in text:
            failures.append("core unit.rs: concrete Unit::reset_requested remains")
    sifive = src / "components" / "misc" / "rhetsim-misc-sifive-test" / "src" / "lib.rs"
    if not sifive.is_file():
        failures.append("missing SiFiveTest component source")
    else:
        text = sifive.read_text(encoding="utf-8")
        for needle in ("impl ShutdownSink for SiFiveTest", "ComponentRole::ShutdownSink"):
            if needle not in text:
                failures.append(f"SiFiveTest: missing `{needle}`")
        if "ResetRequest" in text:
            failures.append("SiFiveTest: concrete ResetRequest enum remains")
    for rel_root in ("simulator", "entry"):
        check_no_match(
            failures,
            src / rel_root,
            src,
            re.compile(r"\b(?:ResetRequest|SiFiveTest)\b"),
            "platform uses RISC-V shutdown finisher type",
        )
    free_running = src / "simulator" / "rhetsim-control" / "src" / "free_running.rs"
    if not free_running.is_file():
        failures.append("missing simulator/rhetsim-control/src/free_running.rs")
    else:
        text = free_running.read_text(encoding="utf-8")
        for needle in ("ComponentRole::Console", "ComponentRole::ShutdownSink", "ShutdownSink"):
            if needle not in text:
                failures.append(f"control free_running.rs: missing `{needle}` endpoint discovery")
    monitor = src / "entry" / "rhetsim-cli" / "src" / "monitor.rs"
    if monitor.is_file() and "uart0" in monitor.read_text(encoding="utf-8"):
        failures.append("CLI monitor still hardcodes the uart0 console id")
    x86_devices = src / "components" / "cpu" / "rhetsim-cpu-x86" / "src" / "devices.rs"
    if not x86_devices.is_file():
        failures.append("missing x86 devices source")
    else:
        text = x86_devices.read_text(encoding="utf-8")
        for needle in ("ComponentRole::Console", "ComponentRole::ShutdownSink"):
            if needle not in text:
                failures.append(f"x86 devices: missing `{needle}` role")
    if (src / "entry" / "rhetsim-builtin" / "src" / "boot.rs").is_file():
        text = (src / "entry" / "rhetsim-builtin" / "src" / "boot.rs").read_text(encoding="utf-8")
        for needle in ("ResetRequest", "SiFiveTest"):
            if needle in text:
                failures.append(f"builtin boot façade still exports `{needle}`")

    # 7. P0 acceptance closure (B7): generic machine-core control, catalog
    #    driven overrides, DTB overlay, and no concrete platform adaptation.
    boot_contract = src / "foundation" / "rhetsim-core" / "src" / "boot.rs"
    if not boot_contract.is_file():
        failures.append("missing foundation/rhetsim-core/src/boot.rs")
    elif "pub trait MachineCoreControl" not in boot_contract.read_text(encoding="utf-8"):
        failures.append("core boot.rs: missing MachineCoreControl contract")
    behavior = src / "foundation" / "rhetsim-kit" / "src" / "behavior.rs"
    if not behavior.is_file():
        failures.append("missing foundation/rhetsim-kit/src/behavior.rs")
    else:
        text = behavior.read_text(encoding="utf-8")
        for needle_text in ("pub enum AttachRole", "pub struct CompanionUnit", "pub attach:"):
            if needle_text not in text:
                failures.append(f"kit behavior.rs: missing `{needle_text}`")
    system_desc = src / "foundation" / "rhetsim-kit" / "src" / "system_desc.rs"
    if system_desc.is_file():
        text = system_desc.read_text(encoding="utf-8")
        if "fn bind_unit(" not in text:
            failures.append("kit system_desc.rs: missing SystemDescSink::bind_unit hook")
    overlay = src / "simulator" / "rhetsim-dtb" / "src" / "overlay.rs"
    if not overlay.is_file():
        failures.append("missing simulator/rhetsim-dtb/src/overlay.rs")
    else:
        text = overlay.read_text(encoding="utf-8")
        if "pub struct DtbOverlay" not in text or "impl SystemDescSink for DtbOverlay" not in text:
            failures.append("rhetsim-dtb overlay.rs: missing DtbOverlay SystemDescSink")
    attach = src / "entry" / "rhetsim-cli" / "src" / "boot" / "platform" / "attach.rs"
    if attach.is_file():
        text = attach.read_text(encoding="utf-8")
        for needle_text in (
            "RiscvCpu",
            "Clint",
            "Plic",
            "find_shared",
            "find_pci_host",
            "take_cpus",
            "into_any(",
            "downcast::<",
            "rhetsim-cpu-riscv",
        ):
            if needle_text in text:
                failures.append(f"CLI boot attach still uses `{needle_text}`")
        if "as_machine_control(" not in text:
            failures.append("CLI boot attach does not use MachineCoreControl")
    boot_mod = src / "entry" / "rhetsim-cli" / "src" / "boot" / "mod.rs"
    if boot_mod.is_file() and "find_shared" in boot_mod.read_text(encoding="utf-8"):
        failures.append("entry boot module still exposes find_shared type downcast")
    boot_prepare = src / "simulator" / "rhetsim-realizer" / "src" / "boot_prepare.rs"
    if not boot_prepare.is_file():
        failures.append("missing simulator/rhetsim-realizer/src/boot_prepare.rs")
    else:
        text = boot_prepare.read_text(encoding="utf-8")
        for needle_text in (
            "first_of_kind",
            "plic_phandle",
            "riscv,plic0",
            '"rhetsim-',
            "test@",
        ):
            if needle_text in text:
                failures.append(f"boot_prepare still contains `{needle_text}`")
        if "DtbOverlay" not in text or "apply_dtb_overlay" not in text:
            failures.append("boot_prepare does not use the generic DtbOverlay path")
    overrides = src / "simulator" / "rhetsim-control" / "src" / "manifest_overrides.rs"
    if not overrides.is_file():
        failures.append("missing simulator/rhetsim-control/src/manifest_overrides.rs")
    else:
        text = overrides.read_text(encoding="utf-8")
        for needle_text in ("unit.kind ==", "unit.kind !=", "ensure_x86_machine_units", '"rhetsim-'):
            if needle_text in text:
                failures.append(f"manifest_overrides still contains kind logic `{needle_text}`")
        if "AttachRole" not in text:
            failures.append("manifest_overrides does not use catalog AttachRole metadata")
    free_running = src / "simulator" / "rhetsim-control" / "src" / "free_running.rs"
    if free_running.is_file():
        text = free_running.read_text(encoding="utf-8")
        if "BOUNDARY_VIEW_KIND" in text or "guard.kind() ==" in text:
            failures.append("free_running still uses boundary unit kind judgment")
        if "reset_on_domain_lifecycle" not in text:
            failures.append("free_running does not honor Unit lifecycle reset policy")
    execute = src / "simulator" / "rhetsim-control" / "src" / "execute.rs"
    if execute.is_file():
        text = execute.read_text(encoding="utf-8")
        for needle_text in (".downcast::<", ".shared_handle(", "ensure_x86_machine_units"):
            if needle_text in text:
                failures.append(f"control execute still uses `{needle_text}`")
        if "validate_with_catalog" not in text or "expand_with_catalog" not in text:
            failures.append("control execute author path does not run through catalog")
        if "find_any_pci_host" not in text:
            failures.append("control execute does not use generic PCI host service lookup")
    platform_model = src / "simulator" / "rhetsim-realizer" / "src" / "realizer" / "platform_model.rs"
    if platform_model.is_file() and "pub services: SharedServices" not in platform_model.read_text(encoding="utf-8"):
        failures.append("Platform does not expose SharedServices")
    fixture = src / "tests" / "fixtures" / "virtual_cpu" / "src" / "lib.rs"
    if not fixture.is_file():
        failures.append("missing tests/fixtures/virtual_cpu fixture")
    runtime_test = src / "tests" / "runtime" / "cpu_as_unit.rs"
    if not runtime_test.is_file():
        failures.append("missing tests/runtime/cpu_as_unit.rs virtual CPU acceptance test")
    arch_gate = src / "scripts" / "check-arch-contracts.py"
    if not arch_gate.is_file():
        failures.append("missing scripts/check-arch-contracts.py static gate")

    if failures:
        print("Phase 5B CPU-MOD invariant check failed:")
        for failure in failures:
            print(f"  {failure}")
        return 1
    print("Phase 5B CPU-MOD invariants OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
