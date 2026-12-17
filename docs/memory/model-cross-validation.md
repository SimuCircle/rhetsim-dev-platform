---
name: model-cross-validation
description: A2 功能/性能交叉校验契约：canonical MMIO/IRQ/DMA 事件序列、guarantee 消费、ModelTolerance 偏差包络与 control checker 接入
metadata:
  type: project
---

# 功能/性能交叉校验（A2 / A2-CV1）

同一 `ComponentClass` 的多个 fidelity 在同一 workload 下由
`Conformance::cross_model` 统一收集观测并校验：

- canonical 事件序列：`CanonicalEvent { kind: mmio|irq|dma, target, detail }`
  按真实顺序记录（MMIO 包装读写、IRQ 有效电平跳变、组件 `dma` 完成 trace）；
  精确比较，首处分歧带索引。
- guarantee 消费：`io_contract` 控制 canonical 比较，
  `preserves_invariant_metrics` 控制 invariant metrics 比较，
  `latency_modeled` 要求非零纳秒 metric，`deferred_completion` 要求推进时间且
  结束时无 pending timing event。
- 偏差包络：`ModelDesc.tolerances: Vec<ModelTolerance>`，字段
  `metric/reference/relative_pct/absolute`，判定
  `|actual-ref| <= absolute + ceil(ref*relative_pct/100)`；仅非 invariant
  metric，reference/unit/kind 由 `check_models` 校验。内置 KPU/AI2D/NPU
  的 loose/approximate 模型声明精确/100% envelope。
- checker：`rhetsim-control::checker::{cross_model_violations,
  CrossModelChecker}` 把 finding 映射为规则
  `cross_model_canonical_event` / `cross_model_invariant_metric` /
  `cross_model_tolerance` 的 `Violation`，进入 `CheckerBundle` 与 Fail 门禁。
  当前是库 API：在 conformance 阶段使用，运行时接线为后续项
  （[[post-review-work-plan-2026-12-18]] 第 7 步）。

**Why:** 功能模型切到性能模型不能靠“看起来像”；必须同时守住外部可观察行为
和声明好的数值偏差范围。

**How to apply:** 新性能模型在 `ModelDesc` 声明 tolerance 并发出 `dma` 完成
trace；修 conformance/checker 比较逻辑时只改 kit 的共享契约，不在各组件重复
实现。详见 `rhetsim:docs/design/cross-validation.md`、
`rhetsim:docs/design/evidence.md`。相关：[[ip-model]]、
[[architecture-plan-review]]、[[post-review-work-plan-2026-12-17]]。
