---
name: post-review-work-plan-2026-12-18
description: 基于 2026-12-18 评审的后续修复工作计划：A2/A3 先 B 后 A（文档诚实化先行、运行时接线随后），kind 特判元数据方案待定；11 步覆盖契约门禁、分层/双路径收敛、运行时接线与源码卫生
status: completed
metadata:
  type: project
---

# 评审后修复工作计划（2026-12-18）

依据 [[simulator-review-2026-12-18]] 整理。原则：先闭合契约与门禁（让证据
可信），再收敛分层与双路径，再做运行时接线与源码卫生。每步单独提交与验证；
大步骤（L）按 git-workflow 从最新 `dev` 切任务分支、PR 回合 `dev`。

## 阶段 0：决策（已定两项，待定一项）

1. **A2 `CrossModelChecker`：两者都要，先 B 后 A（已定）**
   - B 先行：文档诚实化——coverage/`cross-validation.md` 改为
     “conformance 阶段门禁 + control 提供可复用 checker 库”，运行时接线
     标注为待做项；`CrossModelChecker` 库 API 补边界测试。
   - A 随后：运行时接线取**多趟运行**形态（同一 workload 换 fidelity
     重跑、全部结束后统一比较）；Deterministic scope 比 canonical 事件
     序列，FreeRunning/KVM 只比 invariant metric/tolerance；做成独立入口
     （`--cross-model`），默认不挂在每次 `--checker fail` 运行上。
   - 落地后把 B 阶段降级的文档口径升回来。
2. **A3 QoS：先 B 后 A（已定）**
   - B 先行：coverage 与 `timing-qos.md` 修正为“查询接口 + 确定性 test
     double，自动调度接线为后续项”，与 A3-TQ2 原边界一致。
   - A 随后：实现 timed adapter（`SharedTimingModel` 包 `QosModel`，
     `ready_ns → next_event_ns`）并设计流量入口（v1 FabricPort 无事务
     数据路径，需定义“哪些流量算一次 fabric 事务”——跨域 MMIO？边界
     DMA？）；`SyncBus`/`TimingCoordinator` 仍是唯一时间推进者。
3. **simulator 层 kind 特判的元数据方案（已定，三条推荐全部采纳）**
   - **字段形态**：以可序列化纯数据字段为主（内存容量解析键、boot 角色、
     边界合成声明等，`--list-units`/descriptor 可见）；kit 提供标准解析
     helper（如 `memory_size_from_config`），不放闭包钩子，保持
     descriptor 纯数据性。
   - **x86 author sugar 下移**：`synthesize_x86_machine_units` 的默认
     设备集由 provider/entry/platform 数据声明，不作为 manifest 通用
     机制。
   - **改造范围**：先做最高价值的 validator + boot_plan（内存容量解析
     与 boot 角色选择）；`rhetsim-control/src/providers.rs` 属于 machine
     策略层，保留 kind 知识，不迁移。

## 阶段 1：契约与门禁闭合（高优先级）

### 第 1 步：A1 证据义务全链路门禁（M）

- `ComponentClassBuilder::build` 或 `ComponentCatalog::insert` 统一调用
  `check_models`/`check_model_evidence`；`builtin_catalog()`、`--plugin`、
  `--ip` 与 `register_extra_component_class` 全部走同一准入。
- `--plugin` 原始加载路径纳入证据校验（或改为安装时 conformance 门禁）。
- 验收：构造“无 ModelDesc 的非 Functional class”经各入口均被拒绝（单测 +
  CLI 集成测试）；builtin 测试保持通过。

### 第 2 步：A2 文档诚实化 + 库 API 测试（B，S）

- coverage/`cross-validation.md` 措辞降级为“conformance 阶段门禁 +
  `rhetsim-control` 提供可复用 `CrossModelChecker` 库”；运行时接线标注为
  待做项（见第 7 步）。
- `CrossModelChecker`/`cross_model_violations` 补边界测试（Warn/Fail/Off、
  空观测、规则映射），保持库 API 稳定。
- 验收：文档口径与实现一致；库 API 测试通过；coverage A2 行标注与现状
  相符。

### 第 3 步：A3 QoS 口径修正（B，S）

- coverage 与 `timing-qos.md` 的“提供执行语义”改为“查询接口 + 确定性
  test double，未接自动调度（待第 8 步 timed adapter）”。
- 验收：coverage A3 行与文档表述和实现一致。

### 第 4 步：锁策略漏网修复（S）

- `reset_bus.rs` 的 `Condvar::wait/wait_timeout` 改用 poison 恢复；
  `i2c-dw` 的 `get_mut().expect("i2c state lock")` 改 `get_mut_or_recover`。
- `rhetsim-core::sync` 增加 `get_mut_or_recover` 与 Condvar 恢复 helper。
- dev-platform `check_5a_invariants.py` 锁扫描覆盖 `get_mut`/Condvar 并
  决定 `tools/` 口径；补 `--self-test` 负例。
- 验收：新增“刻意 poison 后继续运行”回归测试；gate 能捕获上述两类漏网
  写法（负例验证）。

## 阶段 2：架构收敛

### 第 5 步：simulator 层 kind 特判迁移（L）

- 按阶段 0 决策 3：给 `ComponentClass`/descriptor 加**可序列化纯数据
  字段**（内存容量解析键、boot 角色、边界合成声明等），kit 提供标准
  解析 helper；validator 只依赖 capability；x86 默认设备集下移
  provider/entry 数据。
- 范围：`expander.rs` `synthesize_x86_machine_units`/io-mmu 注入、
  `boot_plan.rs` 默认 RISC-V 策略、`validator.rs` 内存容量解析、
  `manifest_overrides.rs` override 注入、`frontend.rs` `--kpu-model`/
  `--ai2d-model`、`quick.rs` dram 查找；`providers.rs` 属 machine 策略层，
  保留 kind 知识，不迁移。
- 验收：新增“虚拟组件 kind”不修改 `simulator/` 即可通过校验与 boot plan
  （正例/负例测试）；公共流程与 boot 回归全绿。

### 第 6 步：boot/FreeRunning 路径收敛（L）

- `control::free_running` 接受 boot adapter 注入的 hooks/console/boot
  context；`attach.rs` 的 scope 组装与 lifecycle 迁移为共享 builder；CLI
  只保留 RISC-V 配置适配（big-core handoff、JIT 开关、`local_core_view`
  等），不再 `downcast::<RiscvCpu>` 组装 scope。
- 收敛 `MttcgConfig`/steps/timeline/console/lifecycle 处理的一致性；补
  两路径 parity 回归测试。
- 验收：boot/root/child/shared-device/MTTCG/reboot 全部走同一构造器；
  CLI boot adapter 显著瘦身；`free_running.rs` 与 `attach.rs` 无重复配置。

## 阶段 3：运行时接线与源码卫生

### 第 7 步：A2 CrossModelChecker 运行时接线（A，L）

- 多趟运行形态：同一 workload 换 fidelity 重跑、全部结束后统一比较；
  运行时收集 `CrossModelObservation` 并复用 kit 比较逻辑；violations 汇入
  `CheckerBundle`，`checker.json` 出现 `cross_model_*` 规则。
- Deterministic scope 比 canonical 事件序列；FreeRunning/KVM 只比
  invariant metric/tolerance；独立入口（`--cross-model`），默认不挂每次
  运行。
- 完成后把第 2 步降级的文档口径升回来。
- 验收：KPU/AI2D/NPU 双模型运行证据含 cross-model 规则；Fail 门禁反例
  测试；`checker.json` digest 稳定。

### 第 8 步：A3 QoS timed adapter 接线（A，L）

- 设计流量入口（跨域 MMIO？边界 DMA？）并实现 timed adapter：
  `SharedTimingModel` 包 `QosModel`，`ready_ns → next_event_ns`，
  `advance_ns` 越过 deadline 时 `take_events()` 返回完成；接线
  `SyncBus`/`TimingCoordinator`。
- `Busy`（队列溢出）映射进现有错误模型；到达顺序确定性保证；完成后把
  第 3 步的文档口径升回来。
- 验收：FabricPort QoS manifest 端到端测试产生确定性 `ready_ns` 分解并
  进入 timeline/evidence；coverage A3 行升级。

### 第 9 步：测试/CI 门禁盲区（S/M）

- `pit_timer.rs` required 模式下 `pit_available()` 为 false 改为失败而非
  `return`；x86-smoke workflow 增加 push/PR 触发的必跑路径（保留
  self-hosted 标签条件）；统一外部资产测试（dpu_child/spike difftest/isa
  compliance）的 skip 报告，使 skip 在 evidence/报告中可识别。
- clippy 门禁覆盖补齐（manifest/realizer/runtime/components/plugin）；
  dev-platform `check_5a_invariants.py` 增加 `--self-test`。
- 验收：CI/门禁负例触发红；skip 可由 evidence/报告查询统计。

### 第 10 步：剩余热点与 API/legacy 清理（M/L）

- 继续拆分：`kpu-model-api/src/isa.rs`、`cpu-riscv/frontend/jit.rs`、
  `realizer/realizer.rs`、`pci/lib.rs`、`cli/lib.rs`（inline 测试模块外移）。
- 整理 550 处 `rhetsim_kit::rhetsim_core::` 嵌套路径（kit prelude 扩展）与
  `too_many_arguments` 上下文结构体。
- 清理 legacy：`run_dir.rs` legacy evidence path、`scheduler.rs` legacy
  default scope API、`fidelity.rs` legacy model kinds、`expander.rs` x86
  author sugar、`virtio-console` `MmioConsole` legacy stub（改测试 fixture
  或删除）。
- 修复文档漂移：`layering.md` 组件树移除 `cache/`；`class.rs`
  “Validate and finish the class.” 注释归位 `build()`。
- 验收：热点清单收缩；workspace check/tests、layer/component gates、
  a6-coverage 全绿。

### 第 11 步：插件 ABI unsafe 卫生（S/M）

- `RhStr::to_str/to_string_lossy` 生命周期契约修正（绑定调用生命周期或
  owned `String`），同步 C header 注释。
- 补 `plugin-host`/`plugin`/`plugin-abi` 与 JIT/KVM unsafe 的 `SAFETY`
  注释与负向安全测试（重点 JIT/KVM 不变式：内存布局、指针生命周期）。
- 验收：unsafe 文件 `SAFETY` 覆盖显著提升；新增安全测试通过；ABI 集成
  测试全绿。

## 建议执行顺序

```text
阶段 0（三项决策已定）
  → 第 1–4 步（契约/门禁闭合；2/3 为 B 文档诚实化）
  → 第 5–6 步（分层/双路径收敛，任务分支）
  → 第 7–8 步（A 运行时接线，任务分支）
  → 第 9–11 步（门禁盲区/源码卫生）
```

第 5–8 步为大任务，按 git-workflow 用任务分支从最新 `dev` 切出、PR 回合
`dev`；其余步骤可直接在 `dev` 上小步提交。

## 每步验证

`cargo fmt --all -- --check`、`scripts/check-layer-deps.sh`、
`scripts/check-component-deps.sh`、dev-platform
`scripts/lib/check_5a_invariants.py`、workspace check/tests、定向 clippy
`-D warnings`、`./run.sh status check` / `./run.sh test a6-coverage`；
涉及 pin 时按现有流程更新锁文件（`./run.sh pin` + `status accept-pins`）。

## 相关

[[simulator-review-2026-12-18]]、[[post-review-work-plan-2026-12-17]]、
[[code-architecture-review-2026-12-17]]、[[source-review-2026-12-17]]、
[[architecture-plan-review]]、[[declarative-convergence]]、
[[layer-gate-docs]]、[[component-dependencies]]、[[machine-profile]]、
[[simulator-review]]。
