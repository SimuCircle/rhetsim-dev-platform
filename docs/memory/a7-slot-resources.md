---
name: a7-slot-resources
description: A7.4a（2026-12-15）：slot 域资源绑定、共享 PciHost slot 模型、slot-owned virtio-pci endpoint 与 a7-slot-resources 门禁
metadata:
  type: project
---

# A7.4a：slot 资源绑定与 PCIe slot 模型（2026-12-15）

**范围：** A7 第四阶段前半：slot 到域运行时资源绑定（`SlotSpec.domain`、
`SlotEndpoint` hooks、动态 `MemBus` 映射、共享 `PciHost` slot 模型）、
root port 原生 PCIe hotplug 寄存器/门控/BAR window/INTx/mediated guest
requests，以及 slot-owned `rhetsim-misc-hotplug-virtio-pci` 参考 endpoint。
guest `pciehp`/Linux 端到端与 RISC-V 启动路径接线属于 A7.4b。

## 实现内容

- **slot 资源绑定**
  - `SlotSpec` 新增可选 `domain`；声明后该 slot 的固定 BDF/INTx/MMIO
    window 绑定到指定域（默认仅根域/单 mem bus 的显式绑定；未声明
    `domain` 的 slot 保持 A7.3a 的纯生命周期语义）。
  - `HotplugController` 在 attach/detach/power/attention 边界调用 child 的
    `SlotEndpoint` hook（`foundation/rhetsim-core` 的 `SlotBinding`/
    `SlotEndpoint`）；control 层使用共享 `PciHost` 作为 container host，
    slot 的 ECAM/MMIO target 通过 `MemBus::map_dynamic` 挂入域总线。
    `SlotSnapshot`/evidence 记录 `domain`。
- **PCIe slot 模型**
  - `rhetsim-bus-pci` 的 `PciHost` 新增 `declare_slot`、
    `bind_slot_function`/`detach_slot_function`、`set_slot_presence`/
    `set_slot_power`/`set_slot_attention`、`slot_state` 与
    `take_guest_slot_requests`。
  - root port 暴露 PCIe Slot Implemented、Slot Capabilities（HPC/HPS/
    attention/power indicator/power controller/NCCS）、Slot Control/Status
    （Presence Detect State/Changed、Power Controller、Attention
    Indicator、Hot-Plug interrupt enable、W1C change bits）。
  - absent 或 power-off 时 config 读回全 `F`、BAR 不路由；BAR 必须落在
    slot window 内；root-port hotplug INTx 通过可安装 handler 输出。
  - guest 写 Slot Control 只产生 mediated `GuestSlotRequest`，由 control
    在 step 边界转成 `HotplugController::submit_guest` 动作；guest 不能
    改变物理 presence。
- **virtio-pci 参考 endpoint**
  - 新 builtin 组件 `rhetsim-misc-hotplug-virtio-pci`（`device = blk|net`，
    复用 `VirtioPci`+`VirtioBlk`/`VirtioNet`）在 `SlotEndpoint::attach`
    把 `PciFunction` adapter 绑定到 slot BDF；power cycle 调
    `VirtioPci::reset_slot` 清 config/BAR/MSI-X 状态。该组件使用槽位声明
    域总线做 guest DMA 视图。

## 验证 / 门禁

- `rhetsim-bus-pci` slot 寄存器/门控/guest request 单测；
- `rhetsim-hotplug` endpoint hook 顺序与失败回滚单测；
- `rhetsim-misc-hotplug-virtio-pci` attach/power 单测；
- `tests/manifest/slots.rs` 的 domain 校验、`tests/cli/hotplug.rs`
  （`cli-hotplug`）domain-bound virtio-pci 全生命周期 monitor 流程；
- 门禁：`./run.sh test a7-slot-resources`。

## 边界

仍为 H1 前半；guest `pciehp`/Linux initramfs 端到端、CLI RISC-V 固件启动
路径的 slot controller/PLIC 接线、virtio endpoint INTx/MSI-X 到域中断
控制器、H2 child-domain 热插拔均在 A7.4b 或后续处理。

相关：[[a7-dynamic-topology]]、[[a7-guest-hotplug]]、[[current-plan]]。
