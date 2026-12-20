---
name: msi-route
description: MSI-ROUTE 收口（2026-12-20）：manifest IrqDomain 路由接线、通用 PciHost 生产 virtio-pci、MSI addr/data 语义、MSI-X mask/pending/原子表写
metadata:
  type: project
---

# MSI-ROUTE 收口：非 x86 MSI/MSI-X 真实路由（2026-12-20）

**范围：** 2026-12-20 模拟器评审 simulator-closeout track 第 8 项
（§5.2 M1、§5.5 C1/M1/M9；依赖 PLIC-SPEC 的 pulse 自清除）。

## 实施

- **IrqDomain 路由接线**：
  - manifest `IrqDomainDesc` 的 `route.irq_sink` 按侧 A（host/controller）
    域解析；realizer 在该域单元 realize 后绑定 `IrqLine::new(sink, intid)`。
  - `IrqDomainState::bind_line` / `deliver` 以 routed INTID 调
    `IrqSink::pulse`；缺失 `irq_sink` 或非法 route 返回 `InvalidConfig`，
    不再静默丢弃；`PcieFunctionRouting::msi_sender()` 输出该 function
    stream 的 `RemapMsiSender`。
  - manifest validator 校验 route `irq_sink` 必须指向侧 A 域 unit 且类声明
    `IRQ_SINK`。
- **MSI addr/data 语义（IRQ-MSG1）**：
  - 非 x86 无 ITS/IMSIC 平台不做地址/数据硬件译码；平台 MSI 窗口为
    `0xFEE0_0000` 起 1 MiB，`data` 承载目标 INTID/中断号。
  - `RemapMsiSender`/`IrqDomainState::deliver_msi` 校验地址窗口与
    `data == routed INTID`；`IrqSinkMsiSender` 校验地址窗口，并将 MSI 路由
    到固定 target line（`data` 必须匹配该 line）或 `data` 直接指定 line，
    以 pulse 投递。
- **生产 virtio-pci 接入通用 `PciHost`**：
  - 移除 `VirtioPciUnit` 对通用 `PciHost` 的拒绝；blk/net/console/rng/iommu
    PCI 组件均支持通用 `PciHost`，可配置 `irq_domain` + `stream_id` 走
    `RemapMsiSender`，否则按 manifest IRQ line 以 pulse 投递；legacy INTx 仍
    可用。
  - 新增 `VirtioPciBindings` 携带 iommu/irq_domain/stream_id 绑定；virtio-api
    提供 generic PCI host 查找、MSI sender 包装与 attach helper（保持层边界）。
- **MSI-X 语义修复**：
  - MSI-X Enable 置位但 function mask（Message Control bit14）激活时，vector
    记入 PBA pending，不回落 INTx；清除 function mask 重放 pending。
  - 保留只读 table-size 位，仅 bit15:14 可写；entry mask 清除或配置 enable/
    unmask 时重放 pending。
  - BAR 表写整次访问原子应用后再判定 mask→unmask 重放，避免半写条目触发；
    PBA 读写按 `vector/8` 字节索引；reset 清 pending。
- **文档**：更新 `docs/design/interrupt.md`（IRQ-MSG1/IRQ-MSIX1、路由接线
  与通用 PciHost/virtio-pci 语义）及 `docs/design/hotplug.md`。

## 测试与验证

- 新增端到端 runtime 测试 `tests/runtime/msi_route.rs`：
  manifest `IrqDomain` → generic `PciHost` → 生产 `virtio-blk-pci` → PLIC
  source 5；覆盖 function mask 期间 PBA pending、unmask 重放、PLIC claim
  edge pulse 自清除。
- 新增/更新单测：
  - `tests/unit/rhetsim-pci/tests.rs`：MSI addr 窗口、data/固定 line 校验、
    pulse 语义。
  - `tests/unit/rhetsim-realizer/boundary_ext/tests.rs`：route line 绑定、
    deliver 以 INTID pulse、addr/data 非法校验、无 `irq_sink` 报错、
    `PcieFunctionRouting::msi_sender` 与 FLR 失效。
  - `tests/unit/rhetsim-virtio/pci/tests.rs`：通用 `PciHost` 接受生产
    virtio-pci、function mask pending/replay、表写原子性、table-size 保留。
  - `tests/manifest/cross_cutting.rs`：route `irq_sink` 域/unit 校验。
- 全量 `cargo test --workspace`、fmt、clippy（改动 crates + 改动测试
  targets，`-D warnings`）、component/layer/arch/doc/5A gates 全部通过。

## 提交

- rhetsim `msi-route` / `dev`：`13f7e116` `feat(irq): wire manifest MSI
  routing and generic PCI virtio-pci`；`main` 合并 `dev`（`62e546ae`）。
