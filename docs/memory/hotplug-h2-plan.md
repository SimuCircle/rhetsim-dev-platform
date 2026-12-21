---
name: hotplug-h2-plan
description: HOTPLUG-H2 实施方案（2026-12-21）：slot 不变式、生产 E1、HotplugContainer、ready gate 与 H2 child-domain 热插拔
status: completed
metadata:
  type: project
---

# HOTPLUG-H2 实施方案（2026-12-21）

依据 `docs/reviews/2026-12-20-simulator-review.md` §5.5 与
`docs/status/status.json` 的 `HOTPLUG-H2` 条目，收口 H2 热插拔与 slot
不变式：

- H2 热插拔 + ready gate；
- 生产 E1 路径（生产 virtio-pci 走 slot）；
- SR-IOV VF 受 slot presence/power 门控；
- root-port secondary bus 权威化；
- 热插拔子设备接入真实 `IrqRouter` / `UnitRegistry` / `SharedServices`；
- 随路补齐 guest 请求留痕、rollback 与可配置 timeout。

> 状态：已实施完成（2026-12-21，分支 `hotplug-h2`，未提交）；收口记录见
> [[hotplug-h2]]。本文件保留为方案记录。

## 0. 范围与非目标

**不做**：

- 不新增独立的 PCIe root complex 组件。现有
  `rhetsim-bus-pci::PciHostUnit` + `rhetsim-pci::PciHost`（host bridge、
  root port 表、slot 寄存器、固定 BDF/ECAM/MMIO、slot IRQ hook）就是
  root complex 的实现；设计文档中的“root complex 是一个 unit，slot 是其
  内部状态”对应这组对象。旧的重复 `PcieRootComplex` 模型已在 `UNIT-CAP`
  删除。
- 不实现 PCIe switch：H2 是 root port 后的单级 device domain 热插拔，
  现有“每个 root port 直接挂 endpoint（device 0，function 0..7）”足够。
  多级 bridge / downstream slot / ARI/ACS 属于后续新拓扑能力。
- H2 v1 只支持每个 domain template 一个 `pcie_function` unit、一个 inline
  ready channel；不支持嵌套 boundary、snapshot 或 H2 内生产 virtio-pci
  的 guest-memory/DMA 边界（H2 验收用最小 child-domain fixture；生产
  virtio-pci 的 slot 化属于阶段 A 的 H1 E1）。
- 不把评审 §5.5 的 M7–M10（PCI DT/ACPI、MSI-X mask 细节、command
  寄存器等）并入本项。

## 1. 调研结论

| 目标项 | 现状 | 缺口 |
|---|---|---|
| 生产 E1 | `VirtioPciUnit::realize` 已支持通用 `PciHost` 冷插（`MSI-ROUTE`）；`tests/unit/rhetsim-virtio/pci/tests.rs` 有覆盖 | 生产 virtio-pci 不是 `SlotEndpoint`，不能绑定 slot 固定 BDF/进行 presence/power 门控；E1 CLI 测试使用的是 `tests/fixtures/hotplug-virtio-pci` + fixture CLI |
| H2 / ready gate / `HotplugContainer` | 只有 H1 unit 控制器；`step_plug`/`step_unplug` 单步完成；`SlotLifecycle` 无 `WaitingReady`/`Detaching` | 无 `HotplugContainer` 抽象、无 domain template、无 generation latch；boot `WaitReady` 是一次阻塞 probe |
| slot 默认 root（M3） | `SlotSpec::domain` 文档称默认 root，但 `build_hotplug` 以 `any(domain.is_some())` 决定 host/declare_slot；boot `prepare.rs` 拒绝 `None` | `domain=None` 静默无 `PciHost`、无 slot 注册；validator 跳过默认 root 检查 |
| VF 门控（M4） | `PciHost::sriov_vf()` 不检查 owning slot；ECAM/IO fallback 与 VF MMIO 循环均绕过门控 | absent/powered-off slot 下 VF config/MMIO 仍可达 |
| secondary bus（M5） | `RootPort::secondary()` 读取 guest 可写 `config.data[0x19]`；`BridgeConfig::is_writable` 允许写 `0x19/0x1a` | guest 重编号可移动/孤立端点，违反 slot 固定资源不变式 |
| 真实 env（M6） | `execute/hotplug.rs` 与 `execute.rs` 每次新建空 `IrqRouter`/`UnitRegistry`；factory `services: Default::default()`；host IRQ sink 只在 CLI boot `attach_root` 中延迟安装 | 子设备 realize 看不到真实根域环境；初始 present slot 拿不到 MSI sender；session/普通平台没有 root-port IRQ 接线；`let _ = submit_guest(...)` 丢弃拒绝结果 |
| rollback / timeout | attach 失败不 `detach`；`timeout_steps` 硬编码 4 | 需补齐失败回滚与配置项 |

## 2. 阶段 A：slot 不变式 + 生产 E1

建议先独立完成并可单独验证。

### A1. slot 默认 root 与校验（M3）

- `rhetsim-core::slot` 增加统一 effective-domain helper（`None` → `root`）；
  `build_hotplug`、factory `DomainPath`/world 查找、boot `prepare.rs`、
  validator、snapshot 全部使用它。
- validator 对所有 slot（含 `domain=None`）校验 effective domain 存在且
  恰好一条 memory bus；PCI slot 要求固定 BDF/window。
- `build_hotplug` 只要存在 slot 就解析/复用 `PciHost` 并 `declare_slot`，
  不再以 `domain.is_some()` 为条件。
- 迁移最小测试 manifest（如 `tests/cli/slots.rs`）补根 mem bus。

### A2. root-port secondary bus 权威化（M5）

- `RootPort` 增加不可变宿主分配 `host_bus`；`secondary()` 返回它。
- `BridgeConfig` 的 `0x19/0x1a` 改为只读/忽略 guest 写入；读回保持宿主
  分配值。
- 所有路由（`device`、`add_device`、`next_bdf`、`slot_port_index`、
  ECAM/IO 解码）只使用 `host_bus`/slot BDF。
- 测试改为：guest 写 secondary/subordinate 后读回不变；端点仍只在原 bus
  可达，目标 bus 全 1，不移动/孤立。

### A3. SR-IOV VF 门控（M4）

- `PciHost` 提取 `port_visible(port)`：无 slot 恒 true；有 slot 要求
  `present && power_on`。
- `sriov_vf()`、ECAM/IO VF fallback、VF MMIO 读写及 poll 路径统一走门控：
  隐藏时 config 读全 1、写忽略、MMIO 不路由。
- 测试覆盖：slot 上 PF/VF present+powered → 可见；power off/absent →
  config 与 MMIO 均隐藏；重新上电恢复；非 slot 端口不受影响。

### A4. 真实 IRQ/registry/services 接线、guest 请求留痕与 rollback（M6）

- **统一 IRQ 接线**：在 `build_platform`/`build_hotplug` 初始化前完成：
  - 从根域按 `IrqSinkCapability` 发现 primary IRQ sink，安装到 `PciHost`
    endpoint sink 与 root-port handler；把 `intx_irq_base` 收敛到
    `PciHostUnit`/`PciHost` 配置，移除 boot `attach_root` 的延迟/重复
    接线，使 boot 与 session 路径一致。
  - 根域存在 IRQ sink 时，把 slot 固定 `intx` 注册到根域真实
    `IrqRouter` 的 `(slot_id, "irq")`；固定资源跨 plug/unplug 复用。
    fixture 无 sink 的场景保留现有行为；生产 PCI slot 需 fail-closed
    或给出校验诊断。
- **真实 env**：
  - `SlotRealizeEnv` 使用真实根域 `UnitRegistry`、`IrqRouter`、
    `SharedServices`、平台 `Clock`，以及 effective domain 的 `mem_bus`/
    world；`BuiltPlatform::hotplug_step` 通过拆分借用提供同一 env。
  - child 仍由 controller 唯一持有（O1），不长期注册进根 registry。
- **guest 请求**：
  - 先 drain `take_guest_slot_requests()` 再 `controller.step`，不忽略
    `submit_guest` 的拒绝结果。
  - 拒绝原因（pending、状态冲突、未知 slot、`guest_requests=false` 策略）
    通过 completion/notice 进入 session/boot 日志、timeline、evidence；
    建议 `guest_requests=false` 的写尝试也记录 denied 事件而非完全静默。
- **rollback / timeout**：
  - attach 失败路径（`initialize` 与 `step_plug`）先 best-effort
    `detach_child` 再 `unrealize`。
  - power 失败恢复 unit 与 host 状态；unplug 中途失败保持确定性可观察
    状态，不先清空 `slot.child`/presence。
  - `timeout_steps` 改为 manifest/slot 配置项（默认 4，校验 >0）。

### A5. 生产 E1 路径

- `SlotEndpoint` 增加默认 prepare/bind 钩子；controller 在 `realize` 前
  传入 `SlotBinding`。
- 扩展生产 `VirtioPciUnit`：
  - 普通路径保持现状（`ctx.registry` 找 host → `next_bdf` → `add_device`）。
  - slot 模式（收到 binding）在 `realize` 准备 backend/mem/共享
    `VirtioPci`；在 `attach` 绑定固定 slot BDF、设置 interrupt line、
    获取 `endpoint_msi_sender_for(binding.intx)`、置 present/power off；
    实现 `detach`/`power`/`attention`/`quiesce`/`shutdown`，power cycle
    调 `reset_slot`。
  - 生产 `rhetsim-io-virtio-blk-pci` / `rhetsim-io-virtio-net-pci` 经
    transport 工厂自动获得 slot 能力。
- `tests/cli/hotplug.rs` 与 `scripts/tests/a7-guest-hotplug.sh` 的 E1 路径
  改为 stock `rhetsim`/`rhetsim-test` + 生产 virtio-pci 模板；fixture
  组件保留用于 E2 故障/lifecycle 单测，或后续删除 fixture CLI。

## 3. 阶段 B：H2 + ready gate + `HotplugContainer`

### B1. 容器契约与多步状态机

- 定义 `HotplugContainer` 契约（按 layering 放 foundation/core 或
  `rhetsim-hotplug`；H2 实现放 `rhetsim-control`/realizer 侧，避免组件
  反向依赖 realizer），抽象 child 的 realize/attach/power/attention/
  quiesce/poll-ready/detach/unrealize/shutdown。
- `HotplugController` 只保留队列、策略、状态机、completion；H1
  `UnitSlotContainer` 承载现有 hooks，H2 `DomainSlotContainer` 在
  control 层实现。
- `SlotLifecycle` 增加 `WaitingReady`、`Detaching`（按需加 `Booting`）；
  plug 拆成发起 → 等待 ready → 完成，unplug 拆成 Quiescing → Detaching →
  完成；`force` 只跳过卡住的 quiesce 并记录 evidence。

### B2. ready gate

- 统一 ready 契约：一个 domain 一个 ready 条件（READY-M1），引用非
  declarative Channel boundary 的 side/register/expected value +
  timeout_steps。
- runtime gate 带 generation latch：`arm/reset` 清 latch 并递增
  generation；每 step `probe(DataRegister)`，首次匹配锁存；重新 plug/
  reboot 开新 generation 重新 arm。
- 现有 boot `WaitReady` 复用同一 probe/latch helper，避免两套语义。
- validator 校验 timeout/register 范围、非零 timeout、channel 类型与
  ready 条件唯一性。

### B3. Manifest domain template + H2 runtime

- 增加顶层 `[[domain_templates]]`（可选字段保持 expanded v2 兼容）：
  execution/boot/units/buses、`pcie_function = "<unit id>"`、
  `[domain_templates.ready]`（inline ready channel：boundary id/side/
  register/value/window_base/window_size/timeout_steps）。
- slot 的 `template` 可在 unit template 与 domain template 二选一，重复 id
  拒绝；`SlotTemplateSpec`/snapshot 区分 template kind。
- H2 child domain 运行时：
  - 从 template 构造独立 child domain + 单个 ready `ChannelBoundary`
    （child side view 映射进 child 域；root side view 归平台，不映射进
    guest 地址空间，满足 GATE-A）。
  - 复用现有 realizer pipeline 完成 units/buses/boot/IRQ，并接入平台
    `SharedServices`/clock/catalog。
  - Platform/Scheduler 增加动态 scope/domain 的 add/remove（或由 H2
    container 持有 `DomainRuntime` + scope handle 并完整回收）；每次
    plug 分配 scope，unplug 停止并移除 units/sync buses/free-running/
    lifecycle，确保多次 plug/unplug 不泄漏。
  - `hotplug_step` 与 scheduler 联动（`PlatformHooks::after_quantum` 与
    `SchedulerRuntime::step` 均可推进 child scope）。
- H2 生命周期：
  - **plug**：Realizing → 创建/realize child domain、启动 scope、arm
    ready gate → WaitingReady；gate latch 后 attach `pcie_function` 到
    slot 固定 BDF、presence=present（slot power 仍遵循 guest/policy），
    发 `slot.ready`/`slot.plug.completed`。timeout：停 scope、unrealize、
    保持 absent，发确定性错误。
  - **unplug**：quiesce function → Detaching → 停 child domain scope/
    power off → detach → presence=absent（触发 guest hotplug）→
    unrealize/回收 domain；`force` 绕过卡住的 quiesce 并记录。
  - **slot power**：复用 PW1；power off 停 child scope/丢状态但保留
    domain realized，power on 重启/复位。
  - **initial_present / reboot**：initial present 的 H2 slot 在 platform
    start 后进入同一 plug 状态机（不同步阻塞初始化），ready 后才置
    present；reboot 回到 manifest 初始状态。

## 4. 测试与验证

- 单测：
  - `rhetsim-pci`：bus 权威、VF gating、slot 注册；
  - `rhetsim-hotplug`：真实 env、guest 拒绝事件、rollback、可配置
    timeout、WaitingReady/Detaching；
  - `rhetsim-virtio`：生产 slot endpoint attach/power/reset/MSI-X；
  - manifest：slot 默认 root、domain template/ready 校验、template id 冲突。
- 集成：
  - `tests/runtime/boot_slot_pci.rs`；
  - 新增 H2 child-domain 生命周期、ready timeout、replug、power off/on、
    reboot 测试；
  - `tests/cli/hotplug.rs` 改生产 E1；
  - `tests/cli/slots.rs` 与 `tests/manifest/slots.rs` 默认 root 迁移。
- 门禁：
  - `cargo fmt --all -- --check`、workspace tests、受改 crate 的
    clippy `-D warnings`；
  - arch/layer/component/doc gates；
  - `./run.sh test a7-slot-resources`、`a7-dynamic-topology`、
    `a7-guest-hotplug` 及新的 H2 门禁；
  - 提交/收口后按约定 `./run.sh verify-lock` / `./run.sh status check`
    （仅在用户要求提交/pin 时执行）。

## 5. 实施拆分建议

1. **提交批次 1（A1–A3）**：slot 默认 root、secondary bus 权威化、VF
   presence/power 门控与对应测试。
2. **提交批次 2（A4–A5）**：真实 IRQ/registry/services 接线、guest 请求
   留痕、rollback/timeout、生产 virtio-pci E1 与测试/门禁迁移。
3. **提交批次 3（B1–B3）**：`HotplugContainer`、多步生命周期、ready gate
   generation latch、domain template 与 H2 child-domain 运行时及测试。
4. 收口文档：实现完成后更新 `rhetsim:docs/design/hotplug.md`、
   `docs/architecture/layering.md`、`docs/design/interrupt.md` 相关段落，
   并在本目录新增 `hotplug-h2.md` closeout 记录；本计划保留为方案记录。

## 6. 待确认点

- 阶段 A/B 是否按上述三次提交推进；
- H2 v1 是否接受“最小 child-domain fixture（一个 `pcie_function` + 一个
  inline ready channel），生产 virtio-pci 只做 H1 E1”的范围；
- `guest_requests=false` 时 guest 写 Slot Control 的拒绝是否要在
  session/timeline 中显式记录为 denied 事件（本方案推荐记录）。

相关：[[a7-slot-resources]]、[[a7-guest-hotplug]]、[[unit-cap]]、
[[error-rename]]、[[simulator-review]]。
