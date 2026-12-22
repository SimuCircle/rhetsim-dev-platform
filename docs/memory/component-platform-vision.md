---
name: component-platform-vision
description: 项目初心入口：8 条目标（积木化/可插拔/统一接口/原生异构/功能性能切换/证据/可观测/贡献者优先）与 9 条原则（正文见 docs/reference/vision.md）
status: active
metadata:
  type: project
---

# 异构 SoC 建模平台初心（入口）

正文见 `docs/reference/vision.md`。8 条初心：组件积木化、可插拔、统一编程
接口、原生异构、功能/性能无缝切换、验证与证据、可观测与调试、贡献者优先；
9 条设计原则：单一事实源、能力优先、显式边界、无特例、确定性优先、可观测
默认、保真是契约、增量兼容、可验证。2026-12-08 补充“组件即插件即 IP”，
见 `rhetsim:docs/architecture/ip-model.md`。

**Why:** 可插拔需要可信（验证/证据）；异构系统最大痛点是调试（可观测）；
API 成败应由外部贡献者检验（贡献者优先）。

**How to apply:** 新设计/组件对照初心与原则；能力缺口看
`docs/status/coverage.md`，核心组合看
`rhetsim:docs/architecture/domain-execution-boundary-contract.md`。

相关：[[simulator-review]]、[[component-kit-naming]]、
[[docs-status-single-source]]、[[dev-platform-architecture]]。
