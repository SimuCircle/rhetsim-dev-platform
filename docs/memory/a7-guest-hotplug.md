---
name: a7-guest-hotplug
description: A7.4b（2026-12-15）：RISC-V 启动路径 slot controller/PciHost 接线、guest 可见 PCIe hotplug（pciehp/virtio-pci）端到端与 a7-guest-hotplug 门禁
metadata:
  type: project
---

# A7.4b：guest 可见 PCIe 热插拔端到端（2026-12-15）

**范围：** A7.4 收口：把 A7.4a 的 slot/PciHost 模型接入 RISC-V firmware
启动路径，驱动 guest `pciehp` 枚举、virtio-pci/virtio-blk 驱动绑定、
platform plug/unplug/replug 与 guest power off/on 重新枚举，并完成 A7 生态
里程碑（真实外部进程适配器与 CXL 数据面仍留后续）。实现分支
`a7-guest-hotplug-boot`（从 `dev` `29adb22` 创建）。

## 实现内容

- **启动路径**
  - `BootPlan` 携带 expanded `slots`/`slot_templates`；`RootConfig` 保存
    `slot_specs`/`slot_templates`/`slot_actions`。
  - `boot/hotplug.rs` 新增 `BootSlotService`：以共享
    `PciHost` 作为 host、域内存总线作为子组件 DMA 视图，构造
    `HotplugController`（组件 catalog 工厂）并初始化 initial-present
    slots；boot loop 每轮在 step 边界处理 scheduled actions、drain
    `GuestSlotRequest` 转 `submit_guest`、推进 controller 并打印
    `slot.event kind=...` 日志。
  - `machine.rs`/`root.rs` 通过 Realizer 构造的 `PciHost` 单元准备 slot（通用 `boot/hotplug.rs` 服务）（无 legacy
    `pci_devices` 也创建），声明 slot BDF/window/guest_requests，映射
    ECAM/MMIO 到启动内存总线，安装 endpoint IRQ sink 与 root-port INTx
    handler；DTB `pci-host-ecam-generic` 的 root port 数量覆盖 slot bus。
  - boot 路径要求 slot 显式 `domain = "root"` + 固定 BDF；无 slot 的启动
    行为不变；每次 boot 重新构造 controller，回到 manifest 初始状态。
- **INTx 与 PCIe slot 语义**
  - `rhetsim-bus-pci`：root port 修正 Slot Implemented 位（PCIe
    Capabilities bit 8 / config 0x43 bit0）；root port 槽位广告 INTB
    （pin 2），endpoint INTA 保持 pin 1，Linux interrupt-map 分离为两个
    PLIC source，避免 pciehp 与 virtio-pci 共享 threaded INTx 时
    `synchronize_irq` 死锁。
  - Link Status DLLLA 随 presence+power 门控；unplug 时保持 host power
    controller 状态直到 guest pciehp 写 power off；guest power off 对
    absent slot 直接清理 host power。`PciHost` 新增
    `set_endpoint_irq_sink`/`endpoint_msi_sender_for`（固定 slot IRQ 源，
    忽略 Linux 写入的虚拟 IRQ 号）。
  - `rhetsim-misc-hotplug-virtio-pci` 用 `DeferredMsiSender` 在 attach 时
    获取 endpoint sender；`SlotEndpoint::attach` 清理残余 host power 以
    保证 guest pciehp 的 power-on 流程。
- **test-only 调度**
  - `entry/rhetsim-cli/options.toml` 新增 repeatable
    `--slot-action-at <ms>:<slot>:<action>`（`binary = "rhetsim-test"`，
    action = plug|unplug|power-on|power-off|attention-on|attention-off）；
    `rhetsim-cli` 拒绝，CLI lib 单测覆盖解析/未知 slot/非法 action/作用域。
  - guest-time ms 与现有 timed UART 输入一致；动作按（tick, request_id）
    排序，由 boot loop 确定性调度。
- **guest 内核与门禁**
  - `env/instances/riscv-virt/kernel.fragment` 增加 `CONFIG_PCI=y`、
    `CONFIG_PCI_HOST_GENERIC=y`、`CONFIG_PCIEPORTBUS=y`、
    `CONFIG_HOTPLUG_PCI=y`、`CONFIG_HOTPLUG_PCI_PCIE=y`、
    `CONFIG_VIRTIO_PCI=y`、`CONFIG_VIRTIO_BLK=y`（复用现有 BusyBox
    initramfs）。
  - `scripts/tests/a7-guest-hotplug.sh`：构建 `riscv-virt` 实例，生成
    absent slot + virtio-blk 模板（4 MiB window，intx=32）的 manifest，
    用 `rhetsim-test --batch --no-init-early-stop --uart-input-at ...
    --slot-action-at ...` 两跑：
    - plug → guest `pciehp` Card present → mediated power-on → `/dev/vda`
      + virtio-pci driver；
    - unplug → Link Down/Card not present → driver remove、sysfs/vda 消失；
    - replug → 重新绑定；guest 写 `/sys/bus/pci/slots/1/power` 0/1 →
      power off/on 重新枚举；
    - 断言 `slot.event`/guest markers/无 FAIL/error，并比较两次运行的
      marker+event 摘要（确定性）；负例覆盖未知 slot action、
      `rhetsim-cli` 选项越界、未知 domain。
  - 文档：`rhetsim:docs/design/hotplug.md` §14、`docs/status/roadmap.md`、
    `rhetsim:docs/architecture/platform-model.md`、
    `rhetsim:docs/architecture/ip-model.md`、
    `rhetsim:docs/architecture/component-kit-abi.md`、`docs/memory/test-layout.md`。

## 已验证（实现工作树）

```bash
./run.sh test a7-guest-hotplug
./run.sh test boot riscv-virt
./run.sh test a7-slot-resources
./run.sh test a7-dynamic-topology
./run.sh test a7-ip-package
```

全部通过。CLI-UX `cli-ux-closeout` 在提交前的 23 个执行步骤均通过（仅
`source_pin` 因工作树未提交失败，属预期）；clean 结果见下方收口记录。

## clean closeout

- 2026-12-15 clean 门禁：`./run.sh test a7-guest-hotplug` 通过（fmt/clippy、
  core/hotplug/bus-pci/virtio/virtio-pci 单测、cli lib 单测、manifest-slots/
  cli-slots/cli-hotplug、`riscv-virt` 实例构建、`rhetsim-test` 两次 guest
  plug/unplug/replug/power-off/on 端到端与确定性比较、CLI scope/bad-domain
  负例，日志 `workspace/instances/riscv-virt/logs/a7-guest-hotplug/`）；
  rhetsim `0917da899e140bc457cbeac88871a3a30ab5951d`，platform
  `0c578867d26d6755b3d21c7b7baf590872c77a76`。
- CLI-UX 回归：clean `./run.sh test cli-ux-closeout` `result=passed`，digest
  `fnv1a64:3bbf55211f2b8f63`（23 步全部通过、14 criteria，
  `platform_dirty=0`）。
- A6 回归：clean `./run.sh test a6-closeout` `result=passed`，digest
  `fnv1a64:2fd8dadfa47008ac`（23 步全部通过、11 criteria，
  `platform_dirty=0`）。
- A7 回归：clean `a7-slot-resources`、`a7-dynamic-topology`、
  `a7-ip-package`、`a7-plugin-abi`、`a7-external-boundaries` 均通过。
- 环境注意：`cli-ux-closeout` 的 `x86_smoke` 需要
  `HETERO_CC=/tmp/gcc12/root/usr/bin/gcc-12`。

## 提交与分支

- rhetsim：`a7-guest-hotplug-boot`（= 本地 `dev`，未推送）`0917da8`
  `feat(hotplug): wire guest-visible PCIe hotplug into RISC-V boot`。
- platform `main`：`74ffbcf` `test(a7): add guest hotplug gate and A7.4b
  docs`；`0c57886` `build: pin rhetsim for A7.4b`；本文件记录 clean
  digest 的收口提交随后。

## 边界 / 后续

- H1（slot-owned unit）收口；H2 child-domain 热插拔、MSI/MSI-X 中断
  控制器、x86 KVM、真实外部进程适配器、CXL/coherency 数据面未做。
- guest 可见的 power off/on 重新枚举通过 guest 写 pciehp sysfs power
  触发 mediated `GuestSlotRequest`；平台权威 power-off 时 Linux pciehp
  可能按 presence 重新上电。
- RISC-V guest 仍使用 INTx；MSI/MSI-X 路径未接入 PLIC/ITS。
- A7 生态里程碑收口：A7.1–A7.4b 已完成；真实外部进程适配器与 CXL
  数据面继续作为后续生态工作。

相关：[[a7-dynamic-topology]]、[[a7-external-boundaries]]、
[[a7-slot-resources]]、[[test-layout]]。
