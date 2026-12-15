---
name: architecture-work-plan
description: 架构工作计划入口：阶段范围见 docs/architecture-work-plan.md，live 状态只由 docs/status.json 生成块表达
metadata:
  type: project
---

# 架构工作计划（入口）

2026-12-07 起从“增加设备”转向“搭建架构”；A0–A7 已收口（收口记录见
[[a2-closeout]]、[[a3-closeout]]、[[a4-closeout]]、[[a5-closeout]]、
[[a6-closeout]]、[[a7-guest-hotplug]] 等），5A/5B 与 CLI-UX P0–P2 也已完成。

- 阶段范围、验收与依赖：`docs/architecture-work-plan.md`（历史决策记录）。
- live 状态：只读 `docs/status.json`；`./run.sh status render` 生成
  `README.md`、`docs/roadmap.md`、`docs/architecture-work-plan.md`、
  `docs/memory/current-plan.md` 的状态块，`./run.sh status check` 校验。
- 后续增强方向：真实外部模拟器适配器与 CXL/coherency 数据面。

**Why:** 旧版本把阶段状态抄进 memory，很快过期（例如 5A 仍写“进行中”）；
状态应留在 `docs/status.json` 的生成块，memory 只保留入口和背景。

**How to apply:** 更新阶段状态时改 `docs/status.json` 并跑 `status render`；
新组件仍以 Component API + ModelDesc + conformance 为入口。

相关：[[docs-status-single-source]]、[[current-plan]]、[[a7-guest-hotplug]]、
[[platform-model]]、[[ip-model]]。
