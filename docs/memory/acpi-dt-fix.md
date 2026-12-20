---
name: acpi-dt-fix
description: ACPI-DT-FIX 收口（2026-12-21）：fw_cfg ACPI XSDT 校验和/FACS/FADT 指针修正，PCI DT interrupt-map 按控制器泛化、mask 0xf800/7、64 位 prefetchable 窗口
metadata:
  type: project
---

# ACPI-DT-FIX 收口：ACPI fw_cfg 布局与 PCI DT 描述（2026-12-21）

**范围：** 2026-12-20 模拟器评审 simulator-closeout track 第 12 项
（ACPI/DT 修复：XSDT/FACS/FADT 与 PCI interrupt-map/ranges）。

## 实施

- **ACPI fw_cfg 表布局（`foundation/rhetsim-acpi`）**：
  - `firmware_layout` 将所有表（含 FACS）对齐放入 fw_cfg blob，
    `xsdt_indices` 排除 FACS/RSDP/RSDT/XSDT；XSDT 相对条目仅列 XSDT
    可索引表。
  - 保留 FACS 内容原样（不把 byte 9 当表校验和清零、不生成 FACS
    checksum 命令）；FADT 相对指针写到 `X_FIRMWARE_CTRL`（0x84）与
    `X_DSDT`（0x8c），32 位 legacy 字段清零；loader 命令按字段长度与
    表存在性保护，避免短 FADT 截断/panic。
  - 在 XSDT 条目与 FADT 的 `ADD_POINTER` 之后追加 XSDT
    `ADD_CHECKSUM(offset 9, start 0, len xsdt_len)`，再对其余表发
    per-table checksum（跳过 FACS）；`LOADER_ADD_CHECKSUM` 对外暴露，
    x86 ACPI 复用。
  - `memory_layout` 的 FADT 补丁按字段边界分级校验（`>=0x2c` 覆盖
    0x24/0x28，`>=0x8c` 覆盖 0x84，`>=0x94` 覆盖 0x8c）。
- **PCI DT（`components/bus/rhetsim-bus-pci`、`rhetsim-kit`、realizer）**：
  - `SystemDescriptionBehavior.interrupt_spec` 声明父中断控制器
    specifier 编码（`InterruptSpecEncoding::Linear` 1 cell / `ArmGicV3`
    3 cells：SPI type 0 从 32、PPI type 1 从 16、SGI type 2、flags 4）；
    PLIC class 声明 `Linear`，GICv3 class 声明 `ArmGicV3`，
    `SystemDescUnit`/`SystemDescCtx::interrupt_spec_for` 传递到 realizer。
  - PCI host 保持 `#interrupt-cells = <1>`（INTx pin）；`interrupt-map`
    按 `ROOT_PORT_DEVICES = [0x04,0x08,0x0c,0x10,0x14,0x18,0x1c]`
    （cell0 = `dev << 11`）与 pin 1..=4 输出设备条目、父 phandle，
    再接父控制器声明 cell 数的 specifier；`interrupt-map-mask` 修正为
    `<0xf800 0 0 7>`。
  - `ranges` 现有 32/64 位 memory window 按末端地址选择 flag
    `0x02000000`/`0x03000000`；`PciHostConfig` 新增可选
    `mmio64_base`/`mmio64_size`（成对、非零、无溢出、不与 ECAM/MMIO
    重叠校验，`PciHostUnit` 读写与该 64 位窗口路由，span 覆盖窗口端点），
    配置后额外发出 7-cell prefetchable 范围 `0x43000000`。
- **文档**：`docs/design/interrupt.md` §7 与决策 `IRQ-IX2`；
  `docs/design/x86-kvm.md` 新增「ACPI 表与 fw_cfg loader」小节与决策
  `X86-ACPI-A`。

## 测试与验证

- 新增/更新测试：
  - `tests/unit/rhetsim-acpi/tests.rs`：loader 命令解析 helper；
    XSDT 长度不含 FACS、FACS 字节保留（byte 9/40）、FADT
    0x84/0x8c 相对偏移与 legacy 字段清零、loader 8 条命令顺序与
    XSDT checksum 参数。
  - `tests/unit/rhetsim-cpu-x86/acpi/tests.rs`：VIOT 场景 loader 14 条
    命令（7 指针、6 校验和含 XSDT）、FACS 在 blob 内。
  - `tests/unit/rhetsim-bus-pci/class/tests.rs`：`mmio64` 成对/非零/
    重叠校验。
  - `tests/unit/rhetsim-realizer/system_desc/tests.rs`：PLIC PCI DT
    （1-cell map、mask 0xf800、ranges 7 cells）与 GICv3 + 64 位窗口
    （3-cell map、`0x43000000` range）。
- 验证门禁：`cargo fmt --all -- --check`、`cargo test --workspace
  --no-fail-fast`（417 result ok）、改动 crates 与测试 targets clippy
  `-D warnings`、component/layer/arch/doc 脚本、dev-platform 5A
  invariants、`./run.sh verify-lock`、`./run.sh status check` 全部通过。

## 提交

- rhetsim `acpi-dt-fix` / `dev`：`690c5e96` `feat(acpi): close fw_cfg ACPI
  layout and PCI DT description`；`main` 合并 `dev`（`5c409e48`）。
- dev-platform pin rhetsim `690c5e96`。
