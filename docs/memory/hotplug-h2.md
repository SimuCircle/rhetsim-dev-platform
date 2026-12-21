---
name: hotplug-h2
description: HOTPLUG-H2 收口（2026-12-21）：slot 不变式、生产 virtio-pci E1、HotplugContainer/ReadyGate、domain templates 与 H2 child-domain 热插拔
metadata:
  type: project
---

# HOTPLUG-H2 收口（2026-12-21）

**范围：** 按 [[hotplug-h2-plan]] 实施阶段 A（slot 不变式 + 生产 E1）与
阶段 B（H2 child-domain 热插拔 + ready gate）。实现分支 `hotplug-h2`（基于
`dev` `a9536b15`）；本记录写作时改动未提交，`env/versions.toml` 未更新 pin。

## 实施内容

### 阶段 A：slot 不变式与生产 E1

- **默认 root 与校验**：`SlotSpec::effective_domain()` 统一 `None` →
  `root`；validator、`build_hotplug`、boot prepare、snapshot 使用同一
  helper；所有 slot 要求 effective domain 存在且恰好一条 memory bus；
  迁移测试/脚本 manifest 补根 mem bus。
- **root-port secondary bus 权威化**：`RootPort.host_bus` 为宿主分配值，
  `secondary()` 与路由使用它；`BridgeConfig` 不再接受 guest 对
  `0x19/0x1a` 的写入；BDF bus 必须匹配 root-port 总线。
- **SR-IOV VF 门控**：`PciHost::port_visible` 统一 gate PF/VF config
  fallback、VF MMIO 与 `poll_rx`；隐藏时 config 读全 1、写忽略。
- **真实环境接线**：
  - `build_hotplug` 在 slot 初始化前安装 `PciHost::wire_irq_sink`
    （endpoint sink + root-port INTx handler）并把 slot 固定 INTx 注册到
    根域真实 `IrqRouter`；移除 CLI `attach_root` 的重复 PCI IRQ 接线与旧
    `PCI_INTX_*` 常量。
  - `root_irq_sink` 优先取根域 IRQ bus connection 的 target，其次取非
    timer source 的 `IrqSinkCapability`，避免误选同样暴露 `irq_sink` 的
    CLINT。
  - `SlotRealizeEnv` 使用真实根域 `UnitRegistry`/`IrqRouter`/平台
    `SharedServices`/`Clock` 及 effective domain 的 mem bus/world；
    `BuiltPlatform::hotplug_step` 拆分借用传入。
  - `GuestSlotRequest.allowed` 保留禁止策略的写尝试；`hotplug_step` 先
    drain guest 请求并把拒绝/状态冲突转为显式 error completion。
- **rollback / timeout**：attach 失败 best-effort detach+unrealize，
  power 失败恢复 unit 与 host 状态；`SlotSpec.quiesce_timeout_steps`
  可配置（默认 4，校验 >0）。
- **生产 E1**：`SlotEndpoint::prepare_slot` 默认钩子；扩展
  `VirtioPciUnit`：slot 模式准备共享 `VirtioPci`/backend/mem/`SharedVirtioPci`/
  `DeferredMsiSender`，attach 绑定固定 BDF、INTx/MSI sender、presence；
  实现 detach/power/attention/quiesce/shutdown；power cycle 调
  `reset_slot`。`rhetsim-io-virtio-blk-pci`/net 经 transport 工厂获得 slot
  能力。
- **guest 可见卸载**：`PciHostUnit` 对隐藏/不存在 slot 的 MMIO 访问返回
  0 读并忽略写（不向 guest 抛出 `AddressNotMapped`），使 Linux 卸载
  `virtio-pci` 时 `vp_reset` 的状态轮询完成；新增单测覆盖隐藏/上电切换。

### 阶段 B：H2 + ready gate + `HotplugContainer`

- **`HotplugContainer`**（`rhetsim-hotplug`）：抽象 child 生命周期；
  `UnitContainer` 适配 H1 unit；controller 持有 `Box<dyn HotplugContainer>`。
- **状态机**：`SlotLifecycle` 增加 `WaitingReady`/`Detaching`；
  `step_plug` 返回 `Vec<SlotCompletion>`，H2 ready 转换先发
  `slot.ready` 再发 `slot.plug.completed`；`unplug` 对
  `needs_detach_step()` 容器先进入 `Detaching` 再 detach/unrealize。
- **`ReadyGate`**：generation latch + register/value/timeout 配置；
  `arm()` 递增 generation，每 step probe 首次匹配锁存；Pending/Timeout/
  Ready 结果驱动 `WaitingReady`、超时清理与错误 completion。
- **manifest domain template**：`DomainTemplateDesc`（execution/
  pcie_function/inline ready channel/units/buses）；expander 合并模板 id
  并检查重复/引用；validator 校验结构、catalog kind、slot 资源、ready
  timeout/register 与 boundary/unit id 冲突；expanded v2 兼容缺省空表。
- **H2 runtime**：`Realizer::realize_hotplug_domain` 合成 root+child
  expanded manifest，构建平台持有 ready `ChannelBoundary`（只把 child view
  映射进 child 域，root view 丢弃），复用 `realize_domain_with_bindings`
  携带 `SlotBinding`；`plan_hotplug_domain` 分配独立 scope。
  `DomainSlotContainer`（`rhetsim-control`）持有 `HotplugDomainRuntime`
  + ready gate + function unit，按 step 轮询 child `HostPoll` units 并
  probe Channel，实现 attach/power/attention/quiesce/detach/unrealize/
  shutdown；unplug 走 `Detaching` 两步；power on/off 调 function unit 与
  host slot 电源。
- **最小 fixture**：`rhetsim-misc-hotplug-ready` 通过 `HostPoll` 向 ready
  channel DATA0 写期望值（按 `after_polls` 延迟）；H2 测试用生产
  `rhetsim-io-virtio-blk-pci` 作为 `pcie_function`。
- **语义**：plug 等待 ready 后才 presence=present；ready timeout 保持
  absent；initial present 异步经同一状态机 ready 后自动 power on；replug
  新建 child domain 与 ready generation；unplug 两阶段（Quiescing/Detaching）。

### 文档

- `rhetsim:docs/design/hotplug.md`、`docs/architecture/layering.md`、
  `docs/design/interrupt.md` 更新为实际实现口径。
- dev-platform A7 脚本迁移生产 E1 模板：`a7-dynamic-topology.sh`
  补根 mem bus；`a7-slot-resources.sh`/`a7-guest-hotplug.sh` 切到
  `rhetsim-io-virtio-blk-pci`；guest gate 在 `HOTPLUG_GUEST_END` 后用
  `busybox poweroff -f` 正常结束 batch run。

## 验证（实现工作树，未提交）

- `cargo fmt --all -- --check`：通过。
- `cargo clippy` 受改 crate（core/pci/bus-pci/virtio/misc-hotplug-endpoint/
  hotplug/control/manifest/realizer/cli/component-conformance/tests，
  `--all-targets --no-deps -- -D warnings`）：通过。
- `cargo test --workspace --no-fail-fast`：通过（417 个 `test result: ok`，
  无 `FAILED`）。
- 静态门禁：`check-arch-contracts.py`、`check-component-deps.sh`、
  `check-layer-deps.sh`、`check-doc-crates.py`：通过；dev-platform
  `check_5a_invariants.py`、`check_cpu_mod_invariants.py`、`./run.sh status
  check`：通过。
- A7 门禁：`a7-dynamic-topology`、`a7-slot-resources`、`a7-guest-hotplug`
  均通过（guest gate 含 guest pciehp Card present/Link Down/Card not
  present、virtio-pci/virtio-blk 绑定/移除/重绑、guest power off/on
  重新枚举两次及确定性摘要比较；日志在
  `workspace/instances/riscv-virt/logs/a7-*`）。
- 新增/加强测试：`tests/runtime/boot_slot_pci.rs`（host 共享、root slot
  IRQ 注册 + root-port INTx 真正落到 PLIC 而非 CLINT、H2 ready/timeout/
  detach/replug/power/initial present）、PCI bus 权威/VF 门控、hotplug
  rollback/timeout/guest denial、manifest domain template 校验、production
  virtio-pci slot attach/power/reset 单测、`PciHostUnit` 隐藏 slot MMIO 单测。

## 边界 / 后续

- H2 v1 范围保持：每个 domain template 一个 `pcie_function` + 一个 inline
  ready channel；child domain 的 `HostPoll` 由容器每 step 轮询满足 ready
  门控，完整 child scope 调度/动态 scheduler add-remove、嵌套 boundary、
  snapshot 与 H2 内生产 virtio-pci guest-DMA 留后续。
- 未实现 PCIe switch/多级 bridge/ARI/ACS；不新增独立 PCIe root complex
  组件（现有 `PciHostUnit` + `PciHost` 即 root complex）。
- 本轮未 commit / push / 更新 `env/versions.toml` pin，等待确认。

相关：[[hotplug-h2-plan]]、[[a7-slot-resources]]、[[a7-guest-hotplug]]、
[[a7-dynamic-topology]]、[[unit-cap]]、[[error-rename]]。
