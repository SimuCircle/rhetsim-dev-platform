---
name: ip-model
description: 组件即插件即 IP 模型入口：两段式生命周期、C ABI v1、IP 交付包与虚拟原型定位（正文已迁到模拟器仓库）
metadata:
  type: project
---

# 组件/插件/IP 模型（入口）

正文已迁到模拟器仓库 `rhetsim:docs/architecture/ip-model.md`；ABI 细则见
`rhetsim:docs/architecture/component-kit-abi.md`。要点：**组件 = 插件 = IP**；
内置组件与外部插件共用同一 `ComponentRegistry` / `ComponentClass`，内置
无特权；生命周期是 **load（注册可被选择）→ select → instantiate → unload**
（有活实例时拒绝 busy）；RhetSim 定位为异构 SoC 虚拟原型平台，与 EDA RTL
互补而不是 QEMU 替代品；没有证据的 IP 不算交付。

**Why:** 平台价值在契约、注册表、验证门禁和分发，而不是内置设备数量；
同时把外部作者独立编译、运行期加载、按需选择变成正式承诺。

**How to apply:** 任何设计不得给内置组件开特权路径；新组件走 Component API
+ ModelDesc + conformance；ABI/IP 包细节遵循模拟器仓库文档。

相关：[[component-platform-vision]]、[[architecture-work-plan]]、
[[manifest-authoring-model]]、[[component-kit-naming]]、[[platform-model]]。
