#!/usr/bin/env python3
"""Check the Phase 5B CPU-MOD architectural invariants in rhetsim."""

import re
import shutil
import sys
import tempfile
from pathlib import Path
from typing import Optional


def strip_tests(text: str) -> str:
    match = re.search(r"^[ \t]*#\[cfg\(test\)\]", text, re.MULTILINE)
    return text[: match.start()] if match else text


def module_text(src: Path, rel: str) -> Optional[str]:
    """Read a source module that may live as a file, a directory tree, or both
    (module root file plus submodule directory next to it)."""
    path = src / rel
    parts = []
    if path.is_file():
        parts.append(path.read_text(encoding="utf-8"))
    dir_path = path.with_suffix("")
    if dir_path.is_dir():
        for child in sorted(dir_path.rglob("*.rs")):
            parts.append(f"// module {child.name}\n" + child.read_text(encoding="utf-8"))
    return "\n".join(parts) if parts else None


def check_no_match(failures, root: Path, src: Path, pattern: re.Pattern, label: str):
    for path in sorted(root.rglob("*.rs")):
        text = path.read_text(encoding="utf-8")
        flow = strip_tests(text)
        for lineno, line in enumerate(flow.splitlines(), 1):
            if pattern.search(line):
                rel = path.relative_to(src).as_posix()
                failures.append(f"{rel}:{lineno}: {label}: {line.strip()}")


def check_root(src: Path) -> list[str]:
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
        check_no_match(
            failures,
            src / rel_root,
            src,
            re.compile(r"\b(?:ArmCpuType|ArmProfileFamily)\b"),
            "platform uses ARM CPU profile type directly",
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
        if "fn shutdown_sink(" in text:
            failures.append("core unit.rs: legacy Unit::shutdown_sink accessor remains")
        if "fn reset_requested(" in text:
            failures.append("core unit.rs: concrete Unit::reset_requested remains")
        if "pub use crate::capability::" not in text:
            failures.append("core unit.rs: missing capability registry exports")
    capability_src = src / "foundation" / "rhetsim-core" / "src" / "capability.rs"
    if not capability_src.is_file():
        failures.append("missing foundation/rhetsim-core/src/capability.rs")
    else:
        text = capability_src.read_text(encoding="utf-8")
        for needle in (
            "pub trait UnitCapabilities",
            "pub trait UnitCapsSchema",
            "pub struct CapabilityTable",
            "ShutdownSinkCapability",
        ):
            if needle not in text:
                failures.append(f"core capability.rs: missing `{needle}`")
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
    x86_devices_text = module_text(src, "components/cpu/rhetsim-cpu-x86/src/devices.rs")
    if x86_devices_text is None:
        failures.append("missing x86 devices source")
    else:
        for needle in ("ComponentRole::Console", "ComponentRole::ShutdownSink"):
            if needle not in x86_devices_text:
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
    attach_text = module_text(src, "entry/rhetsim-cli/src/boot/platform/attach.rs")
    if attach_text is not None:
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
            if needle_text in attach_text:
                failures.append(f"CLI boot attach still uses `{needle_text}`")
        if "as_machine_control(" in attach_text:
            failures.append("CLI boot attach still uses legacy as_machine_control()")
        if "MachineCoreControlCapability" not in attach_text or "capability_mut::<" not in attach_text:
            failures.append("CLI boot attach does not query MachineCoreControlCapability")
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
    execute_text = module_text(src, "simulator/rhetsim-control/src/execute.rs")
    if execute_text is not None:
        for needle_text in (".downcast::<", ".shared_handle(", "ensure_x86_machine_units"):
            if needle_text in execute_text:
                failures.append(f"control execute still uses `{needle_text}`")
        if "validate_with_catalog" not in execute_text or "expand_with_catalog" not in execute_text:
            failures.append("control execute author path does not run through catalog")
        if "find_any_pci_host" not in execute_text:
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

    return failures


def self_test() -> int:
    tmp = Path(tempfile.mkdtemp(prefix="rhetsim-cpu-mod-invariants-"))
    try:
        files = {
            "components/cpu/rhetsim-cpu-riscv/src/isa/profile.rs": (
                "use rhetsim_kit::ProfileDescriptor;\n"
                "pub enum RiscvCpuType { Default }\n"
                "impl RiscvCpuType { pub fn aliases() {} }\n"
                "pub fn profile_descriptors() { let _ = ProfileDescriptor; }\n"
            ),
            "components/cpu/rhetsim-cpu-riscv/src/isa/mod.rs": "pub mod profile;\n",
            "components/cpu/rhetsim-cpu-riscv/src/system/class.rs": (
                "pub fn class() { let _ = builder.profiles(); }\n"
            ),
            "components/cpu/rhetsim-cpu-arm/src/isa/profile.rs": (
                "pub enum ArmProfileFamily { Aarch64 }\n"
                "pub enum ArmCpuType { Default }\n"
                "pub fn profile_descriptors() {}\n"
            ),
            "components/cpu/rhetsim-cpu-arm/src/isa/mod.rs": "pub mod profile;\n",
            "components/cpu/rhetsim-cpu-arm/src/system/class.rs": (
                "pub fn class() { let _ = builder.profiles(); }\n"
            ),
            "components/cpu/rhetsim-cpu-x86/src/devices.rs": (
                "fn roles() { let _ = (ComponentRole::Console, ComponentRole::ShutdownSink); }\n"
            ),
            "components/accel/rhetsim-gpgpu-sagora/src/lib.rs": "pub fn gpgpu() {}\n",
            "components/misc/rhetsim-misc-sifive-test/src/lib.rs": (
                "pub struct SiFiveTest;\n"
                "impl ShutdownSink for SiFiveTest {}\n"
                "fn role() -> ComponentRole { ComponentRole::ShutdownSink }\n"
            ),
            "foundation/rhetsim-tcg/src/lib.rs": "pub fn tcg() {}\n",
            "foundation/rhetsim-kit/src/class.rs": (
                "pub struct ProfileDescriptor;\n"
                "pub struct Class { pub profiles: Vec<ProfileDescriptor> }\n"
            ),
            "foundation/rhetsim-kit/src/system_desc.rs": (
                "pub trait SystemDescriber {}\n"
                "pub trait SystemDescSink { fn bind_unit(&mut self); }\n"
                "pub struct SystemDescCtx;\n"
            ),
            "foundation/rhetsim-kit/src/behavior.rs": (
                "pub enum AttachRole {}\n"
                "pub struct CompanionUnit;\n"
                "pub struct Behavior { pub attach: Option<()> }\n"
            ),
            "foundation/rhetsim-core/src/host.rs": (
                "pub enum ExitKind {}\n"
                "pub struct ExitRequest;\n"
                "pub trait ShutdownSink {}\n"
            ),
            "foundation/rhetsim-core/src/unit.rs": (
                "pub use crate::capability::{CapabilityTable, ShutdownSinkCapability};\n"
                "pub trait Unit {}\n"
            ),
            "foundation/rhetsim-core/src/capability.rs": (
                "pub trait UnitCapabilities {}\n"
                "pub trait UnitCapsSchema {}\n"
                "pub struct CapabilityTable;\n"
                "pub struct ShutdownSinkCapability;\n"
            ),
            "foundation/rhetsim-core/src/boot.rs": "pub trait MachineCoreControl {}\n",
            "simulator/rhetsim-dtb/src/lib.rs": (
                "pub struct DtbWriter;\n"
                "impl SystemDescSink for DtbWriter {}\n"
            ),
            "simulator/rhetsim-dtb/src/overlay.rs": (
                "pub struct DtbOverlay;\n"
                "impl SystemDescSink for DtbOverlay {}\n"
            ),
            "simulator/rhetsim-realizer/src/boot_prepare.rs": (
                "fn boot() { let _ = DtbOverlay; apply_dtb_overlay(); }\n"
            ),
            "simulator/rhetsim-realizer/src/realizer/platform_model.rs": (
                "pub struct Platform { pub services: SharedServices }\n"
            ),
            "simulator/rhetsim-control/src/free_running.rs": (
                "fn f() { let _ = (ComponentRole::Console, ComponentRole::ShutdownSink); }\n"
                "fn reset_on_domain_lifecycle() {}\n"
                "// ShutdownSink\n"
            ),
            "simulator/rhetsim-control/src/manifest_overrides.rs": (
                "fn f() { let _ = AttachRole; }\n"
            ),
            "simulator/rhetsim-control/src/execute.rs": (
                "fn run() { validate_with_catalog(); expand_with_catalog(); find_any_pci_host(); }\n"
            ),
            "simulator/rhetsim-manifest/src/data/layers.rs": "pub fn layers() {}\n",
            "simulator/rhetsim-manifest/src/pipeline/validator.rs": "pub fn validate() {}\n",
            "simulator/rhetsim-manifest/src/plans/dtb.rs": "pub fn dtb() {}\n",
            "entry/rhetsim-cli/src/boot/platform/attach.rs": (
                "fn attach() { let _ = capability_mut::<MachineCoreControlCapability>(); }\n"
            ),
            "entry/rhetsim-cli/src/boot/mod.rs": "pub mod plan;\npub mod platform;\n",
            "entry/rhetsim-cli/src/boot/plan.rs": "pub fn plan() {}\n",
            "entry/rhetsim-cli/src/monitor.rs": "pub fn monitor() {}\n",
            "entry/rhetsim-builtin/src/boot.rs": "pub fn boot() {}\n",
            "tests/fixtures/virtual_cpu/src/lib.rs": "pub fn fixture() {}\n",
            "tests/runtime/cpu_as_unit.rs": "fn test() {}\n",
            "scripts/check-arch-contracts.py": "#!/usr/bin/env python3\n",
        }
        for rel, text in files.items():
            path = tmp / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")

        clean = check_root(tmp)
        if clean:
            print("cpu-mod-invariants self-test: clean fixture failed:", file=sys.stderr)
            for failure in clean:
                print(f"  {failure}", file=sys.stderr)
            return 1

        def expect_violation(label: str, rel: str, text: str, needle: str) -> bool:
            target = tmp / rel
            original = target.read_text(encoding="utf-8") if target.exists() else None
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(text, encoding="utf-8")
            failures = check_root(tmp)
            if original is None:
                target.unlink()
            else:
                target.write_text(original, encoding="utf-8")
            if not any(needle in failure for failure in failures):
                print(
                    f"cpu-mod-invariants self-test: {label} did not report {needle!r}",
                    file=sys.stderr,
                )
                for failure in failures:
                    print(f"  {failure}", file=sys.stderr)
                return False
            return True

        checks = [
            (
                "CPU backend seam",
                "components/cpu/rhetsim-cpu-riscv/src/bad.rs",
                "use host_backends::x86_64;\n",
                "CPU component imports host_backends::x86_64",
            ),
            (
                "CPU constructor",
                "entry/rhetsim-cli/src/bad_ctor.rs",
                "fn bad() { RiscvCpu::new(); }\n",
                "direct CPU constructor outside CPU class factory",
            ),
            (
                "platform architecture type",
                "simulator/rhetsim-manifest/src/bad_arch.rs",
                "fn bad() { let _ = RiscvCpuType::default(); }\n",
                "platform uses RiscvCpuType directly",
            ),
            (
                "platform ARM architecture type",
                "simulator/rhetsim-manifest/src/bad_arm_arch.rs",
                "fn bad() { let _ = ArmCpuType::default(); }\n",
                "platform uses ARM CPU profile type directly",
            ),
            (
                "removed generic profile API",
                "simulator/rhetsim-manifest/src/bad_profile.rs",
                "fn bad() { let _ = CpuArch::Riscv; }\n",
                "platform/foundation uses removed generic profile API",
            ),
            (
                "profile required symbol",
                "components/cpu/rhetsim-cpu-arm/src/isa/profile.rs",
                "pub fn empty() {}\n",
                "missing `ArmProfileFamily`",
            ),
            (
                "boot attach contract",
                "entry/rhetsim-cli/src/boot/platform/attach.rs",
                "fn attach() {}\n",
                "CLI boot attach does not query MachineCoreControlCapability",
            ),
            (
                "execute type escape",
                "simulator/rhetsim-control/src/execute.rs",
                "fn run() { validate_with_catalog(); expand_with_catalog(); find_any_pci_host(); x.downcast::<Y>(); }\n",
                "control execute still uses",
            ),
            (
                "control endpoint type",
                "components/misc/rhetsim-misc-sifive-test/src/lib.rs",
                "pub enum ResetRequest {}\n",
                "SiFiveTest: concrete ResetRequest enum remains",
            ),
        ]
        for label, rel, text, needle in checks:
            if not expect_violation(label, rel, text, needle):
                return 1

        fixture = tmp / "tests/fixtures/virtual_cpu/src/lib.rs"
        original = fixture.read_text(encoding="utf-8")
        fixture.unlink()
        failures = check_root(tmp)
        fixture.write_text(original, encoding="utf-8")
        if not any("missing tests/fixtures/virtual_cpu fixture" in failure for failure in failures):
            print("cpu-mod-invariants self-test: missing fixture was not rejected", file=sys.stderr)
            return 1
        print("cpu-mod-invariants self-test: ok")
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def main() -> int:
    args = sys.argv[1:]
    if args == ["--self-test"]:
        return self_test()
    if len(args) != 1:
        print(f"usage: {sys.argv[0]} [--self-test] <rhetsim-src>", file=sys.stderr)
        return 2
    src = Path(args[0])
    if not src.is_dir():
        print(f"missing rhetsim source directory: {src}", file=sys.stderr)
        return 1
    failures = check_root(src)
    if failures:
        print("Phase 5B CPU-MOD invariant check failed:")
        for failure in failures:
            print(f"  {failure}")
        return 1
    print("Phase 5B CPU-MOD invariants OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
