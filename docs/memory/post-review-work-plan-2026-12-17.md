---
name: post-review-work-plan-2026-12-17
description: 基于 2026-12-17 两份评审的后续工作计划：阶段 0 架构决策 + 10 步分层修复/契约补全/源码卫生
status: completed
metadata:
  type: project
---

# 评审后工作计划（2026-12-17）

依据 [[code-architecture-review-2026-12-17]] 与 [[source-review-2026-12-17]]
整理。原则：先修门禁与元数据正确性，再收敛架构路径，然后补 A1–A3/B1–B4
契约，最后做源码卫生与可维护性拆分。每步单独提交与验证。

## 阶段 0：先定两个架构决策

1. **Boot/FreeRunning 路径统一方向**
   - 方案 A（推荐）：以 `simulator/rhetsim-control/src/free_running.rs` 为唯一
     FreeRunning 组装路径，把 RISC-V interactive/console/big-core/child
     domain 能力抽成通用契约，CLI 只留薄 adapter。
   - 方案 B：正式承认 entry 持有 RISC-V boot runtime，保留 `attach_boot`，
     更新架构文档、拆分文件并加门禁约束。
2. **EM-1 adapter / A4 时钟粒度处理**
   - 方案 A：实现通用共享设备域/时钟模型，移除 `em1.rs` 折叠。
   - 方案 B（短期）：在契约/覆盖矩阵冻结“v1 单 scope 单时钟、共享设备域走
     adapter”的限制，给 `em1.rs` 明确归属与退出条件。

## 阶段 1：修复架构硬伤（优先）

### 第 1 步：消除 `simulator → tests` 依赖泄漏（S）

- 将 `rhetsim-component-conformance` 拆出纯契约/检查引擎（下沉
  foundation/kit），需要 `Realizer` 的集成部分留 simulator 或由 simulator
  注入 runner。
- `rhetsim-ip` 不再直接依赖 `tests/` crate。
- 收紧 `scripts/check-layer-deps.sh`：simulator normal/build 依赖禁止指向
  `tests/`。
- 验收：layer gate 通过并补负例测试；`rhetsim-ip` 生产依赖检查通过。

### 第 2 步：修正确定性/replayable 元数据（S）

- KVM CPU class 显式 `deterministic: false`（或对应 guarantee）。
- `replayable` 根据最终解析的 `ExecutionScope` 模式/后端计算，覆盖 manifest
  `free_running`、多 hart、MTTCG，不再只看 `--mttcg` flag。
- metrics canonical 判定区分“无模型声明”和“明确 deterministic 模型”。
- 补 KVM/FreeRunning/replay 测试。
- 验收：KVM 与 FreeRunning manifest 的 evidence/metadata 符合 `evidence.md`
  与 contract。

### 第 3 步：按阶段 0 决策收敛 Boot/FreeRunning 路径（M/L）

- 统一 scope/MTTCG 组装入口，避免两套实现。
- big-core 固件迁到公共 `BootProtocol`/资产加载路径；移除 CLI `load_image`/
  `downcast RiscvCpu` 具体类型耦合，或按方案 B 明确隔离并文档化。
- 拆分 `entry/rhetsim-cli/src/boot/platform.rs`；迁移
  `apply_boot_overrides` 中按组件 kind 的 legacy 注入路径。
- 验收：RISC-V Linux / KVM / DPU / active child 回归；workspace check、
  CLI/runtime 集成测试；控制流文档与实际一致。

### 第 4 步：处理 EM-1 adapter 与 A4 时钟/共享设备域（M）

- 按阶段 0 决策落地，消除 contract 表 `EM-1: Local` 与运行时折叠为
  `Passive` 的矛盾。
- 若冻结限制：更新 contract/coverage/doc 注释并加 validator/test 固定行为；
  若实现通用能力：补 scope 内 per-domain clock/共享设备域组合规则与测试。

## 阶段 2：补齐性能/场景契约（A1–A3、B1–B4）

### 第 5 步：A1 fidelity 证据义务（M）

- 扩展 `ModelDesc`/`ModelGuarantees` 的 evidence/校准/置信度元数据（或新契约）。
- conformance 对高 fidelity 声明的证据要求纳入准入；IP install gate 同步。
- 补文档说明并更新 coverage。

### 第 6 步：A2 functional/perf 交叉校验（M）

- 在现有 `cross_model` invariant metrics 比对基础上增加：
  - canonical 事件序列比对（MMIO/IRQ/DMA 完成顺序）；
  - 声明式偏差包络/tolerance；
  - `preserves_invariant_metrics` 等 guarantee 实际消费；
  - `rhetsim-control` checker 接入。
- 验收：perf-ai2d / perf-kpu / npu conformance 覆盖通过/拒绝反例。

### 第 7 步：A3 timing/QoS 契约（M）

- 新增 `docs/design/timing-qos.md`：延迟注入点、仲裁/队列/带宽语义、与
  `TimingCoordinator`/`ClockDomain` 关系、fidelity 默认参数。
- 定义 foundation 契约/test double；决定 `FabricQosDesc` 从 metadata-only
  到执行语义的落点。

### 第 8 步：B1–B4 文档/schema 收敛（S）

- B1：补全 `scenario.toml` marker 判定语义、IP 版本引用/证据记录；更新
  `platform-model.md`/`control-plane.md`。
- B2：冻结多层组合优先级表并加 validator 测试。
- B3：补 Passive domain 升级路径/限制。
- B4：`overview.md` 等“确定性”措辞限定到 deterministic scope（B5 已完成）。

## 阶段 3：源码卫生、门禁与可维护性

### 第 9 步：清理 legacy 与命名（S）

- 移除 20 个空 `register()` / 未使用 `ComponentSource::Legacy`；统一 link
  anchor 规则。
- 迁移或明确标记 `rhetsim-cache`、`rhetsim-io-dma`（ComponentClass 化或归档）。
- `kpu-vm-run` 迁到 `tools/`；`rhetsim-manifest/src/realize/` 重命名为更准确
  的模块名。
- 清理 `ComponentRegistry`/`ComponentDesc`/`list-kinds` 等文档旧名；统一
  `layering.md`/代码中的 Boundary 归属描述。

### 第 10 步：门禁/CI 与热点拆分（M）

- 将 control-flow 不变量检查接入常规 CI，扩展机器名、来源等价
  （quick/manifest/scenario 共用 execute）、backend 选择检查。
- 增加“组件均已注册且 exactly-once 链接”检查。
- KVM 测试在具备 `/dev/kvm` 的 runner 上作为必跑门禁，不再静默跳过。
- 拆分热点文件：`boot/platform.rs`、`riscv/cpu.rs`、`manifest/validator.rs`、
  `x86/kvm.rs`、`control/session.rs` 等；统一锁 poisoning/错误处理策略，
  补插件 ABI `unsafe` 安全测试。

## 建议执行顺序

```text
阶段 0 决策
  → 第 1 步（依赖泄漏）
  → 第 2 步（确定性元数据）
  → 第 3–4 步（boot/EM-1 架构决策落地）
  → 第 5–7 步（A1/A2/A3 契约批次）
  → 第 8 步（B1–B4 文档/schema）
  → 第 9–10 步（源码清理/门禁/拆分）
```

## 每步验证

`cargo fmt --all -- --check`、`scripts/check-layer-deps.sh`、
`scripts/check-component-deps.sh`、workspace check/tests、dev-platform
`./run.sh status check` / `./run.sh test a6-coverage`；涉及 pin 时按现有流程
更新锁文件。

相关：[[code-architecture-review-2026-12-17]]、[[source-review-2026-12-17]]、
[[declarative-convergence]]、[[architecture-plan-review]]、[[layer-gate-docs]]。
