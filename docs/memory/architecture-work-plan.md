---
name: architecture-work-plan
plan_id: PLAN-ARCH
description: 架构工作计划入口：统一阶段计划见 docs/status/roadmap.md，live 状态只由 docs/status/status.json 生成块表达
status: active
metadata:
  type: project
---

# 架构工作计划（入口）

A0–A7、5A/5B 与 CLI-UX P0–P2 已收口；当前阶段计划与剩余 open items 见
[`../status/roadmap.md`](../status/roadmap.md)，完整历史快照归档在
[`archive/architecture-work-plan-2026-12.md`](archive/architecture-work-plan-2026-12.md)。

- 阶段范围、验收与依赖：`docs/status/roadmap.md`。
- live 状态：只读 `docs/status/status.json`；`./run.sh status render` 生成
  `README.md`、`docs/status/roadmap.md`、`docs/memory/current-plan.md`
  的状态块，`./run.sh status check` 校验。
- Planned backlog：ARM-M6G（`plans/projects/arm-m6g.md`）与 DPU-SAPPHIRE（`plans/projects/dpu.md` / `dpu-requirements.md`），在 `docs/status/roadmap.md` 与 `docs/status/status.json` 中登记。
- 后续增强方向：真实外部模拟器适配器与 CXL/coherency 数据面。
- 架构/设计文档已迁到模拟器仓库 `rhetsim:docs/INDEX.md`。

**Why:** 旧版本把阶段状态与收口流水抄进 memory/计划，很快过期；状态应留在
`docs/status/status.json` 的生成块，历史流水归档，memory 只保留入口和背景。

**How to apply:** 更新阶段状态时改 `docs/status/status.json` 并跑
`status render`；设计/架构变更去模拟器仓库；实现证据写 memory。

相关：[[docs-status-single-source]]、[[current-plan]]、[[a7-guest-hotplug]]、
[[platform-model]]、[[ip-model]]。
