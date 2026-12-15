# 平台模型阶段映射与分期（2026-12，归档快照）

> 来源：模拟器仓库 `rhetsim:docs/` 清理前的历史内容（基线 commit `a95b6c9`）。当前设计/规范以对应文档和 dev-platform `docs/status/roadmap.md` 为准。
> 原文：`rhetsim:docs/architecture/platform-model.md` §7、§8.4。

## 7. 与架构计划的对应

| 阶段 | 平台模型中的角色 |
|---|---|
| **A1** | 注册表 + ComponentClass：两个 monitor 的 `list`/`schema` 数据来源 |
| **A2** | Domain/Boundary 运行时与实例生命周期（run/stop/shutdown 的底座） |
| **A3** | Component API + conformance：开发者入口与证据门禁 |
| **A6** | 可观测/证据：monitor 的 trace/timeline/check 面 |
| **A7** | IP 安装/分发、动态加载、控制面与开发者 monitor |
| **CLI-UX** | 用户入口的 help/version/发现/退出码/monitor 体验见 `docs/design/cli-ux.md` |

### 8.4 分期

在 §6 的 v1 范围之上，完整分期为：

- **v1（A1–A3）**：静态插件 + 场景/实例 + `run/stop/shutdown` + 用户
  monitor + 证据报告；
- **v2（A4–A6）**：IP 包格式 + 本地安装/load、开发者 monitor、槽位级
  动态 `add`、时间线可视化、静态 HTML 证据；
- **v3（A7）**：C ABI 动态插件、IP 分发/注册表、多实例管理、Web 控制台、
  agent API。

分期不是砍功能；愿景保留，用 §6 的非目标和本节试金石保护焦点。
