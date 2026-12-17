---
name: code-architecture-review-2026-12-17
description: 2026-12-17 代码-架构对照评审（rhetsim e7ea136）：声明式主干已收敛；剩余 CLI RISC-V boot 双路径、simulator→tests 依赖泄漏、确定性元数据与 A1–A3 缺口
metadata:
  type: project
---

# 代码-架构对照评审（2026-12-17）

**评审对象：** `rhetsim` `dev` @ `e7ea136`（在声明式收敛 11 步和
component-kit 改名完成之后；dev-platform pin 同为 `e7ea136`）。
**对照文档：** `rhetsim:docs/architecture/`（`overview.md`、`layering.md`、
`domain-execution-boundary-contract.md`、`platform-model.md`、`ip-model.md`）
与 `rhetsim:docs/design/`（`simulator-control-flow.md`、`evidence.md`、
`security.md`、`control-plane.md`、`cpu.md`、`x86-kvm.md`），以及
dev-platform `docs/status/coverage.md`。
**方法：** 只读静态对照 + 当前依赖门禁结果；未重跑系统 boot 测试。基线评审见
[[architecture-plan-review]]（2026-12-16，`265e21a`）。
**源码侧评审：** [[source-review-2026-12-17]]（源码结构、实现卫生、测试门禁）。
**后续工作计划：** [[post-review-work-plan-2026-12-17]]。

**总体结论：** 声明式架构的主干已经落地且明显收敛；执行主链、组件 catalog、
显式 x86 units、DPU child domain、DMA/IOMMU boundary、ExecutionScope 单一
权威、依赖门禁与命名都成立。但仍有三个结构性缺口会削弱架构承诺：
1. RISC-V boot 仍存在 CLI 专用执行路径，与 control 的通用 FreeRunning 路径并行；
2. `rhetsim-ip`（simulator）生产依赖 `tests/` 层的 conformance crate，层门禁未拦；
3. 确定性/replayable 元数据与实际执行模式不一致。

## 已确认对齐的部分

- **依赖门禁通过**：`scripts/check-layer-deps.sh`（22 checked / 68 packages）
  与 `scripts/check-component-deps.sh`（37 crates）均通过。
- **入口主链**：quick / manifest / scenario 在 Request / Provider /
  `rhetsim-control` `execute` 汇合；CLI 生产代码无 machine 名字分支（静态扫描
  确认）。
- **组件模型**：x86 COM1/CMOS/PM timer/SMI/S5/reset/fw_cfg/KVM service/PCI
  host 为显式 ComponentClass Unit，经 PIO 契约挂接，无 `builtin_devices`
  旁路；DPU child domain 使用真实 generic units（`rhetsim-mem-dram`、
  `rhetsim-intc-clint`、`rhetsim-cpu-riscv` 等）与 FreeRunning scope。
- **运行时契约**：`ExecutionScope` 共享 handle 单一权威、KVM pause/resume 与
  有界 slice；DMA/IOMMU 走 `DmaPortGuestMem`/`TranslationDomain`，主机内存走
  `HostMemory`。
- **生产 catalog 与命名**：mock CPU/hotplug fixture 已移出生产 catalog；
  `rhetsim-kit`、`rhetsim-kit-macros`、`rhetsim-component-conformance` 命名
  已落地。
- **上次评审的源码问题**：`control -> rhetsim-bus-pci` 已消除；manifest 不再
  依赖 hotplug/realizer；CLI 生产依赖不再直接包含组件 crate（但见发现 1 的
  façade 耦合）。

## 主要发现

### 1. [高] RISC-V boot 仍有 CLI 专用执行路径，与通用 FreeRunning 路径并存

文档声明：

- `rhetsim:docs/architecture/layering.md:191`：entry 保持薄（argv → Request、
  Inspect/execute 分发）；`:278-282`：CLI 不实现设备/执行引擎。
- `rhetsim:docs/design/simulator-control-flow.md:159-164`：quick/manifest/
  scenario 共用 `execute`，并称 grep/来源等价检查已在 CI/门禁。

实际代码：

- `entry/rhetsim-cli/src/boot/platform.rs:394-405` 的
  `boot_services_required()` 按 `BootRoute` 分流；RISC-V `route = "firmware"`
  进入 CLI `PreparedBoot`，只有 x86 `route = "platform"` 绕过。
- `platform.rs:576-580` 直接假设 `rhetsim-cpu-riscv`；`:876-899` 从 domain
  取出 unit 并 `downcast::<RiscvCpu>()`；`:1211-1392` 自行组装 MTTCG harts、
  `FreeRunningScope` 与 console hooks；`:1265` 经 CLI `load_image`
  （`entry/rhetsim-cli/src/lib.rs:83-105`）加载 big-core 固件，绕过公共
  `BootProtocol` 资产加载。
- `simulator/rhetsim-control/src/free_running.rs:130-289` 已有基于
  `Unit::into_mttcg_hart`/`HartIrqProvider`/`ConsoleIo` 的通用 FreeRunning
  scope 构建器。
- `entry/rhetsim-builtin/src/boot.rs:4-7` 的 façade 只重导出 `RiscvCpu`/
  `Clint`/`Plic`/`SiFiveTest`；依赖图上满足门禁，但 CLI 对具体 RISC-V 组件的
  强耦合仍在。

**影响：** “统一 Realizer/Scheduler 执行”和“entry 保持薄”只对外层 Request
路径成立；RISC-V boot 的 scope/MTTCG 组装与通用 control 路径并行，pause、
scope 生命周期、证据等能力改动需要在两处同步。

**建议：** 要么把 `attach_boot` 的能力抽象到 foundation/control 通用合约，
让 RISC-V 也走 `rhetsim-control/src/free_running.rs`；要么正式承认 entry 持有
RISC-V boot runtime，并修正 layering/control-flow 文档与门禁。

### 2. [高] `simulator -> tests` 依赖泄漏，门禁未覆盖

- `simulator/rhetsim-ip/Cargo.toml:9` 生产依赖
  `rhetsim-component-conformance`；`simulator/rhetsim-ip/src/lib.rs:18,692`
  在 IP install conformance gate 中直接使用 `Conformance`。
- `tests/rhetsim-component-conformance/Cargo.toml:10` 又依赖
  `../../simulator/rhetsim-realizer`。
- `docs/architecture/layering.md:47-51` 规定 `tests/ -> 所有层`，实际形成
  `simulator(rhetsim-ip) -> tests -> simulator(realizer)`。
- `scripts/check-layer-deps.sh:95-104` 的 simulator 规则只拒绝
  `components`/`entry`，未拒绝 `tests`，因此门禁显示通过。

**建议：** 将 conformance harness 拆为纯契约/检查引擎放 foundation（或
`rhetsim-kit`），集成部分留 simulator/tests，或通过注入 runner 运行；同时
收紧 `check-layer-deps.sh` 禁止 simulator normal/build 依赖 `tests/`。

### 3. [中高] 确定性/replayable 元数据与实际执行模式不一致

1. **KVM 模型错误声明确定性**：`components/cpu/rhetsim-cpu-x86/src/lib.rs:51,72`
   的 `ModelDesc::new("kvm", FidelityLevel::Functional)` 使用默认
   `ModelGuarantees::FUNCTIONAL`（`foundation/rhetsim-kit/src/class.rs:115-121`，
   `deterministic: true`）；但 KVM 是 HostDriven，
   `docs/design/evidence.md:127-129` 与
   `docs/architecture/domain-execution-boundary-contract.md:104` 规定宿主时间
   observed、不承诺确定性。`simulator/rhetsim-control/src/metrics.rs:364-373`
   又用该字段标注 canonical 样本。
2. **`replayable` 忽略 FreeRunning scope**：`entry/rhetsim-cli/src/monitor.rs:523-540`
   只判断 `!document_uses_kvm(document) && !parsed.flag("--mttcg")`。manifest
   声明 `execution = { local = "free_running" }`（如 DPU child domain）或
   RISC-V boot 路径构造的 FreeRunning scope，在未传 `--mttcg` 时仍会标记
   `replayable: true`，与 FreeRunning “v1 best-effort、不承诺全局 digest”
   不一致。

**建议：** KVM class 显式设 `deterministic: false`；按最终解析的
`ExecutionScope` 模式/后端计算 `replayable`；metrics 不要对缺少模型声明的组件
默认视为 deterministic canonical。

### 4. [高设计债] A1/A2/A3：证据义务未落地、交叉校验只做了一部分、QoS 仍是声明

- **A1 fidelity 证据义务**：`ModelDesc` 只有
  `name/fidelity/guarantees/metrics`（`foundation/rhetsim-kit/src/class.rs:148-157`），
  无校准/RTL 对拍/证据类型/置信度字段；conformance `check_models` 只校验声明
  结构。
- **A2 交叉校验**：`tests/rhetsim-component-conformance/src/conformance.rs:62-70`
  已有 `cross_model`，`:122-213` 精确比较各 fidelity 的 invariant metrics，
  已被 perf-ai2d/perf-kpu/npu 测试使用；但缺 canonical 事件序列比对
  （MMIO/IRQ/DMA 完成顺序）、偏差包络/tolerance、`preserves_invariant_metrics`
  实际消费以及 `rhetsim-control` checker 接入。
- **A3 timing/QoS**：`FabricQosDesc` 仍是声明元数据（validator 在
  `simulator/rhetsim-manifest/src/realize/validator.rs:1273` 提示 declaration
  only），没有 timing/QoS 注入契约文档，coverage QoS 行仍为 `◐`。

### 5. [中] 遗留占位组件绕过 ComponentClass

- `components/cache/rhetsim-cache/src/lib.rs:62` 只有空 `pub fn register() {}`，
  无 ComponentClass/`register_component!`，不在 `rhetsim-builtin` 生产依赖。
- `components/io/rhetsim-io-dma/src/lib.rs:11` 同样空 `register()`；
  `DmaEngine` 仅由测试直接 `new` 构造。

与 `docs/architecture/overview.md:16` 的“组件即插件、内置组件共用
ComponentClass”不一致；当前门禁也没有“组件是否已注册且 exactly-once 链接”的
检查。

### 6. [中] 控制流不变量门禁的覆盖小于文档声明

`docs/design/simulator-control-flow.md:153-164` 声称 CI/门禁包含 grep 与来源
等价检查。实际只有 `scripts/lib/check_5a_invariants.py`，且仅在
`scripts/tests/5a-closeout.sh:117` 调用，未进入常规 CI；其机器名正则只匹配
`"(x86-kvm|k230|virt)"`（`check_5a_invariants.py:27`），不覆盖
`canmv-k230`/`riscv-virt`/`visionfive2`；也没有 quick/manifest/scenario 来源
等价、backend 选择、按 unit kind 构造的检查。当前生产 CLI 确实没有机器名
分支，但自动化门禁强度未达文档口径。

### 7. [低] 文档漂移

- `docs/architecture/overview.md:19` 仍无条件写“每次运行产出确定性时间线……
  可复现证据”，与 `evidence.md:127-129`/contract 的 KVM/FreeRunning 区分不符。
- `docs/architecture/platform-model.md:40` 仍说 `scenario.toml` “后续细化”，
  而 `simulator/rhetsim-control/src/scenario.rs` 已实现 schema v1
  （`schema_version`、`markers`、`[scenario.run]`）；`platform-model.md:175`、
  `ip-model.md:116,188` 仍引用已不存在的 `ComponentRegistry`/`ComponentDesc`/
  `list-kinds`（代码为 `ComponentCatalog`/`ComponentDescriptor`）；
  `control-plane.md:128` 仍写 scenario provider “随后补”。
- `docs/architecture/layering.md:85` 把 `Boundary` 契约列在 `rhetsim-core`，
  实际 `Boundary`/`BoundaryKind` 定义在
  `foundation/rhetsim-kit/src/boundary.rs`。

## 2026-12-16 评审项状态

| 上次项 | 当前状态 |
|---|---|
| control → bus-pci 层违规 | ✅ 已消除 |
| CLI 直接依赖组件/测试 fixture | ✅ 依赖上收敛（经 `rhetsim-builtin::boot` façade；CLI 仍深度耦合 `RiscvCpu`，见发现 1） |
| manifest 依赖 realizer/hotplug | ✅ 已消除 |
| 双注册表 | ✅ 运行时统一为 `ComponentCatalog` + `ScopedUnitRegistry`（包装 core `UnitRegistry`）；部分文档仍写旧名 |
| EM-1 per-machine adapter / A4 | ❌ `entry/rhetsim-cli/src/composition/adapters/em1.rs:162-218` 仍把 `little`/`big` 折叠为 Passive，与 contract `EM-1: Deterministic / Local` 和“无 per-machine handler”原则冲突 |
| A1 fidelity 证据义务 | ❌ 未落地 |
| A2 交叉校验 | ◐ invariant metrics 精确比对已有；缺 canonical 事件/偏差包络/checker |
| A3 timing/QoS 契约 | ❌ 仅声明元数据 |
| B1 scenario 契约 | ◐ schema v1/parser/Provider 已有，marker 判定与 IP 版本约束不完整，文档滞后 |
| B2 组合优先级 | ❌ 仍无单一优先级表/validator 文档 |
| B3 Passive 升级路径 | ❌ 未定义 MCU/固件升级路径 |
| B4 叙事措辞 | ◐ evidence 已区分，overview 仍无条件表述 |
| B5 插件威胁模型 | ✅ `docs/design/security.md:213` 已写明受信 native 代码、非安全沙箱 |
| 链接纪律 | ◐ 生产 catalog 已去 fixture；`rhetsim-cache`/`rhetsim-io-dma` 未迁移且无强制门禁 |

## 建议优先级

1. 修依赖方向与确定性口径：`rhetsim-ip -> conformance` 泄漏、
   KVM `ModelGuarantees`/`replayable`、收紧 `check-layer-deps.sh`。
2. 决定 RISC-V boot 路径统一方向（control `free_running` vs CLI boot
   runtime），处理 EM-1 adapter 与 A4 时钟/共享设备域。
3. 成批设计 A1–A3：fidelity 证据义务、cross-model canonical 事件/容差校验、
   timing/QoS 注入点。
4. 补自动门禁：control-flow 不变量进 CI 并扩大覆盖；增加组件注册/
   exactly-once 链接检查，清理 `cache`/`io-dma` 占位。
5. 清理文档旧术语与职责描述。

相关：[[architecture-plan-review]]、[[rhetsim-framework-review]]、
[[declarative-convergence]]、[[machine-profile]]、[[entry-control-layering]]、
[[component-dependencies]]、[[layer-gate-docs]]。
