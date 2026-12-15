---
name: a7-dynamic-topology
description: A7.3a（2026-12-15）：hotplug slot/container 框架、Unit 生命周期 hooks、manifest slots/templates 校验、slot/component add|del 控制面、slot 事件与 slots evidence
metadata:
  type: project
---

# A7.3a：动态拓扑框架（2026-12-15）

**范围：** A7 第三阶段前半：container-owned hotplug slot 框架与 manifest
slot/template 校验、Unit 生命周期 hooks、dev monitor `slot` 家族与
`component add|del`、canonical `slot.*` 事件与 `slots` evidence、最小
endpoint fixture。完整 guest `pciehp`/virtio-pci 热插拔、slot 到 domain
总线映射与 A7.3b 外部 Domain/CXL 留后续。实现分支
`a7-dynamic-topology`（从 `dev` `ba4079a` 创建）。

## 实现内容

- **`foundation/rhetsim-core`**
  - `Unit` 新增默认实现的 `quiesce() -> QuiesceStatus`（Ready/Pending/
    Busy）、`set_power(UnitPowerState)`（Off/On）、`shutdown()`。
- **新 crate `simulator/rhetsim-hotplug`**
  - `SlotSpec`（id/template/BDF/INTx/window/initial_presence/initial_power/
    guest_requests）、`SlotTemplateSpec`、`SlotSnapshot`/`HotplugSnapshot`、
    `SlotRequest`/`SlotAction`、`SlotSubmit`、`SlotCompletion`。
  - `HotplugController`：container-owned `Box<dyn Unit>` child、presence/
    power/attention/lifecycle（Absent/Realizing/Active/PoweredOff/Quiescing）、
    固定资源、submit/step 确定性异步队列。plug 用 catalog 工厂创建并
    realize child；unplug 走 `quiesce → unrealize → shutdown → drop`，
    `quiesce_timeout_steps = 4` 超时返回 `slot.error`，`force` 绕过卡住的
    quiesce 并在 completion 记 `forced=true`；power/attention 更新状态轴；
    precondition/template/pending 冲突返回 accepted=false + reason。
  - 单元测试覆盖生命周期、超时/force、deny、realize/power 失败回滚。
- **manifest**
  - `Manifest.slots: Vec<SlotSpec>`、`Manifest.templates`（复用 UnitDesc）
    作为 slot 模板；`ExpandedManifest` 新增 `slots` 与 `slot_templates`
    (`SlotTemplateDesc { id, kind, backend, timing, fidelity, config }`)；
    layered `MachineDef`/`LayerDef` 也携带 slots。
  - Expander 拒绝未被 slot 引用的 template（保持旧模板测试行为）和未知
    template；validator 校验 slot/template 引用、重复 slot/BDF/INTx、
    MMIO window 零长/重叠/溢出、absent+power-on、未引用 template；
    `validate_expanded_with_catalog` 校验模板 kind 存在、非 executable、
    为 unit class 且 config 合法。
- **组件 fixture**
  - 新 `components/misc/rhetsim-misc-hotplug-endpoint`（builtin 注册）：
    `quiesce = ready|pending|busy`，最小 `Unit` hooks 实现。
- **`rhetsim-control`**
  - `execute::build_platform` 从 expanded slots 构造 `HotplugController`
    （工厂用 catalog/ComponentBuildCtx 创建 slot template unit），初始化
    initial-present slots；`BuiltPlatform.hotplug`。
  - `SessionRuntime` 新增 `hotplug_submit`/`hotplug_step`/
    `hotplug_snapshot`；`SchedulerRuntime` 委托 controller（slot child 当前
    使用独立 `IrqRouter`/`UnitRegistry` realize，未映射 domain 总线）。
  - `slot_commands`：dev 命令 `slot list|status`（Query）、`slot plug|
    unplug|power|attention`（Mutating）与 `component add|del`（Mutating，
    plug/unplug 别名）；args 支持 string/array/object；mutating 返回
    `{accepted, request_id, slot, action, reason}`。
  - `Session::tick`/`advance_step` 推进 `hotplug_step`；completion 写
    canonical `slot.plug.completed`/`slot.unplug.completed`/
    `slot.power.completed`/`slot.attention.completed`/`slot.error` + Dev
    SessionEvent（detail 含 request_id/slot/action/forced/state/detail）；
    `Session::attach_runtime` 抓取初始 snapshot，evidence 新增 `slots` 段
    （initial/current/history），无 slots 时不输出。
  - `EvidenceInput.slots` + `evidence.json` `slots` + report.md 摘要。
- **CLI monitor**
  - `record_start_and_topology` 记录 `topology.slot` canonical 事件。
  - dev monitor 可直接使用上述 slot/component 命令（JSON args）。
- **测试/门禁**
  - `tests/manifest/slots.rs`（`manifest-slots`）：slot 展开/校验、
    unknown/unreferenced/duplicate、BDF/INTx/window 冲突、absent+power、
    catalog 模板 kind/config 负例。
  - `tests/cli/slots.rs`（`cli-slots`）：`validate`/`inspect --print-expanded`
    展示 slots；dev monitor 全流程 component add、slot power/attention、
    component del、slot plug pending + force unplug、denied、事件/evidence/
    timeline 校验；无 slot manifest 的 `slot list` 报错。
  - `scripts/tests/a7-dynamic-topology.sh`，`./run.sh test a7-dynamic-topology`。

## 已验证（实现工作树）

```bash
cargo test -p rhetsim-hotplug -p rhetsim-misc-hotplug-endpoint -p rhetsim-manifest
cargo test -p rhetsim-control
cargo test -p rhetsim-cli --lib
cargo test -p rhetsim-tests --test manifest-slots --test cli-slots \
  --test cli-ip --test cli-plugin --test cli-monitor --test cli-subcommands \
  --test cli-cli_ux
cargo clippy -p rhetsim-core -p rhetsim-hotplug -p rhetsim-manifest \
  -p rhetsim-misc-hotplug-endpoint -p rhetsim-control -p rhetsim-cli \
  -p rhetsim-builtin -p rhetsim-tests --all-targets --no-deps -- -D warnings
./run.sh test a7-dynamic-topology
```

工作树阶段通过（`./run.sh test a7-dynamic-topology`；回归
`./run.sh test a7-ip-package`、`./run.sh test a7-plugin-abi`、
`./run.sh test sim` 均通过）。

- 2026-12-15 clean 门禁：`./run.sh test a7-dynamic-topology` 通过（fmt/clippy、
  `rhetsim-hotplug`/endpoint 单测、`manifest-slots`/`cli-slots`、CLI
  validate/expanded 检查与坏 slot 资源拒绝，日志
  `workspace/instances/riscv-virt/logs/a7-dynamic-topology/`）；rhetsim
  `089f7b70ff834ab8c19d51aa2db5b38ecdc9a1b3`，platform
  `e2b430817ad4ca5b1b67876f43b188b75a914afd`。
- CLI-UX 回归：clean `./run.sh test cli-ux-closeout` `result=passed`，digest
  `fnv1a64:ee9b9f7f36c89c38`（23 步全部通过、14 criteria，`platform_dirty=0`）。
- A6 回归：clean `./run.sh test a6-closeout` `result=passed`，digest
  `fnv1a64:1550b55de34ae4bf`（23 步全部通过、11 criteria，`platform_dirty=0`）。
- A7 回归：clean `./run.sh test a7-ip-package` 与
  `./run.sh test a7-plugin-abi` 均通过。
- 环境注意：`x86_smoke` 需要 `HETERO_CC=/tmp/gcc12/root/usr/bin/gcc-12`。
  本轮 closeout 前根分区一度写满（0 MB free），已删除本工作树生成的
  `src/rhetsim/target` 构建产物后重建完成；共享缓存未动。

## 边界 / 后续

- A7.3a 采用顶层 `[[slots]]`/`[[templates]]`，不是 hotplug-design 原始
  的 root complex typed config + `[[domain_templates]]`；H2 child-domain
  模板留后续。
- slot child 当前未映射到 domain MemBus/IRQ/PCIe 资源；没有 guest 可见的
  PCIe native hotplug（pciehp/Slot Capability/INTx/BAR 路由）与 virtio-pci
  端到端，留 A7.3a 后半/A7.3b。
- 运行时加载统一走 conformance-gated `ip load/unload`；不提供原始
  `plugin load/unload <path>`（已更新架构/组件/IP 文档）。
- evidence/replay：`slots` history 进入 canonical evidence；timeline 含
  `slot.*` 事件；完整 replay 对 hotplug 命令的重放语义留后续。
- A7.3b：外部模拟器 Domain（QEMU/SystemC/RTL）与 CXL/Chiplet boundary
  声明/接口。

相关：[[a7-ip-package]]、[[a7-plugin-abi]]、[[test-layout]]。


## 提交与分支

- rhetsim：`a7-dynamic-topology`（= 本地 `dev`，未推送）`089f7b7`
  `feat(hotplug): add slot lifecycle framework and topology commands`。
- platform `main`：`572ad13` `test(a7): add dynamic topology gate and slot
  framework docs`；`e2b4308` `build: pin rhetsim after the A7.3a dynamic
  topology closeout`；本文件记录 clean digest 的收口提交随后。
