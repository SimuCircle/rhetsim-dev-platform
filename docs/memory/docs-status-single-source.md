---
name: docs-status-single-source
description: docs/status/status.json is the single source of repository status; status.py renders three blocks and checks docs index/links/pins, memory index/status consistency, plan_id registry and cross-repo doc refs
metadata:
  type: project
---

# 文档状态单一事实源（2026-12-07；2026-12-15 文档重构）

`docs/status/status.json` 是仓库状态的唯一手写来源。`scripts/status.py` 把它
渲染到三个带标记的块：`README.md`、`docs/status/roadmap.md`、
`docs/memory/current-plan.md`。机器可读字段：`release.tag`、
`platform.headline/summary/focus`、`phases[]`、`pinned{}`、`updated`。

命令（`run.sh`）：

- `./run.sh status render` — 重新生成三个块。
- `./run.sh status check` — 校验三块是否过期、pin-review latch、`docs/README.md`
  是否链接所有非 memory 的 `docs/**/*.md`，`README.md` / `README.zh-CN.md` /
  `docs/**/*.md`（`docs/memory/archive/` 除外）的相对链接是否可解析；校验所有
  非 archive memory 文档被 `MEMORY.md` 索引、计划/路线/愿景 frontmatter
  `status` 合法且与索引标签一致；校验 `docs/plans/**` 与带 `plan_id` 的
  memory 文档的 `plan_id`（`PLAN-<AREA>[-<ROLE>]` 格式、唯一、已在
  `docs/plans/README.md` 注册表登记）；在 `repos/rhetsim` 存在时校验
  `rhetsim:docs/...` 跨仓库引用存在。
- `./run.sh status accept-pins` — 审阅状态后记录当前 pin 并把 `updated`
  设为当天，然后自动渲染。

`status check` 已接入 `scripts/tests/smoke.sh`（CI 每个 push/PR 跑）和
各 closeout 门禁（p1、a2–a7、cli-ux 等），因此状态块、文档索引与链接
不会静默分叉。文档分层与权威性规则见 `docs/README.md`。

**Why:** 2026-12-07 评审发现三处状态源漂移；2026-12-15 又出现
`architecture-work-plan.md` 手写阶段状态与 `status.json` 不一致，以及
设计文档头部/正文重复“实现状态”段落。文档重构后架构/设计文档迁到
模拟器仓库，dev-platform 只维护唯一状态源、计划与归档收口记录。

**How to apply:** 只编辑 `docs/status/status.json`，不要手改生成块；改完跑
`./run.sh status render`。升级任何组件 pin 后，先复核 README/roadmap 的
状态描述，再跑 `./run.sh status accept-pins`；不要绕过 latch。新增 dev-platform
非 memory 文档时在 `docs/README.md` 登记；实现/收口细节写 memory，不写回
设计文档。新增/移动 memory 文档时同步 `MEMORY.md`（一行 hook 与
`[status]` 标签），计划/路线文档补 `status` frontmatter，并跑
`./run.sh status check`。

相关：[[simulator-review]]、[[current-plan]]、[[dev-platform-layout]]。
