---
name: error-rename
description: error rename（2026-12-21）：全 workspace OmniError/OmniResult → RhetError/RhetResult，保留兼容别名，插件 ABI 不变
metadata:
  type: project
---

# Error rename：OmniError/OmniResult → RhetError/RhetResult（2026-12-21）

独立机械重命名轮，不混入 UNIT-CAP 语义改动：

- `foundation/rhetsim-core/src/error.rs` 定义 `RhetError` / `RhetResult`，保留
  `OmniError = RhetError` / `OmniResult<T> = RhetResult<T>` 兼容别名。
- 全仓 Rust 代码、测试、模板和 active docs 机械替换（292 文件，约 2700 处）；
  `docs/archive/legacy/` 历史规格保留旧名。
- 插件 ABI 未动：`foundation/rhetsim-plugin-abi` diff 为 0，`RhErrorV1` 与
  `RH_ERR_*` 不变；插件 host/fixtures 的内部 Rust 类型同步改名。
- 验证：`cargo fmt --all -- --check`、`cargo test --workspace --no-fail-fast`
  （417 result ok）、`cargo clippy --workspace --all-targets -- -D warnings`、
  arch/layer/component/doc gates、dev-platform 5A / CPU-MOD invariants、
  `templates/timer` test、`templates/plugin-timer-rs` check 全部通过。

## 提交

- rhetsim `error-rename` / `dev`：`a9536b15` `refactor(core): rename OmniError
  and OmniResult to RhetError and RhetResult`；`main` 合并 `dev`（`8b44bd62`）。
- dev-platform pin rhetsim `a9536b15`。
