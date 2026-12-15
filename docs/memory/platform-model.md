---
name: platform-model
description: 平台模型入口：两类用户、IP→场景→实例、QEMU 式单实例与双通道 monitor（正文已迁到模拟器仓库）
metadata:
  type: project
---

# 平台模型（入口）

正文已迁到模拟器仓库 `rhetsim:docs/architecture/platform-model.md`。要点：
两类用户（软件用户 / 组件开发者），IP 库 → 场景 → 实例，install/load/add
三动作分离；QEMU 式单实例 + 双通道 monitor（`--monitor stdio` /
`--dev-monitor unix:...`，命令带 audience 标签）；`run/stop/shutdown`
生命周期与确定性证据约束。运行时控制面细节见
`rhetsim:docs/design/control-plane.md`。

**Why:** 产品面必须让软件用户只学一个入口；复杂度留给组件开发者。

**How to apply:** 以模拟器仓库文档为准；monitor 命令保持 user/dev audience
分离，多实例管理只作为外层后加。

相关：[[ip-model]]、[[component-platform-vision]]、
[[component-kit-naming]]、[[architecture-work-plan]]。
