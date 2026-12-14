---
name: cli-ux-p2b
description: CLI-UX P2.B（2026-12-15）：inspect/validate/evidence show 用户子命令、--json 总览、evidence 工件校验、全局 --error-json 结构化错误
metadata:
  type: project
---

# CLI-UX P2.B：用户子命令 / 结构化错误（2026-12-15）

**范围：** 按已确认的 P2.B 范围实现三个用户面子命令与全局
`--error-json`，保留 legacy inspection flag 和 `rhetsim run` 行为；
`conformance`/`component new`/`ip` 子命令、JSON monitor 事件流、shell
completion、QMP wiring 留 P2.C/A7。

## 落地内容（rhetsim worktree，分支 `cli-ux-p2b`）

- **`rhetsim inspect <source> [--json] [legacy inspection flags]`**
  - 默认文本总览：summary、Domains、Execution scopes、Boundaries、
    Power domains/grants、Boot asset plan + Boot sequence。
  - `--json`：`name`、`domain_count`、`scope_count`、`boundary_count`、
    `power_grant_count`、`boot_step_count`、`domains`、`scopes`、`boundaries`、
    `power_grants`、`boot_plan`、`warnings {scopes,boot}`。
  - `--json` 只允许默认总览；与 legacy inspection flag 组合为 usage exit 2。
    任意 legacy inspection flag（`--print-manifest`/`--print-expanded`/
    `--list-domains/scopes/boundaries/power`/`--print-boot-plan`/`--flatten`/
    `--manifest-out`/`--tree`）仍走原 `inspect::run`，输出与 legacy 入口相同。
  - 应用 `frontend::apply_document_overrides`，与 run/inspect 路径一致。
- **`rhetsim validate <source> [--json]`**
  - 共用 `ScenarioProvider::resolve_path/load`、`expand_document`、
    `canonicalized`、`Validator::validate_expanded_with_catalog`。
  - 有效文本 `valid: <name> (N domain(s), N boundary(ies), N warning(s))` +
    warning 行；JSON `{name, valid, domains, boundaries, warnings}`。
  - 无效 manifest 返回 runtime error（exit 1）；缺失 source / 额外参数 usage
    exit 2。
- **`rhetsim evidence show <run-dir> [--json]`**
  - 接受 run 目录（`<dir>/evidence.json`）或文件；`ReplayEvidence::load`
    校验 schema v1、canonical SHA-256、timeline digest/seed。
  - 按 `artifacts` 重算文件大小与 `sha256_prefixed`，存在 `observed.artifacts`
    时按 path 覆盖（混合 observed 工件）；拒绝绝对路径与 `..` 逃逸。
  - 文本/JSON 摘要含 `complete`/`replayable`、`digest`/`schema_version`、
    manifest/replay/session/checker/metrics/timeline、`artifact_count` 与
    `artifacts_verified`/`digest_verified`。
- **全局 `--error-json`（`rhetsim-cli` 与 `rhetsim-test`）**
  - 选项表 `options.toml` `--error-json`（`binary = "both"`, user, general）。
  - `run_cli_for` 从 raw args 识别该 flag；错误写 stderr 单行 JSON：
    `{"error":{"binary":"rhetsim-cli|rhetsim-test","kind":"usage|runtime|skip","exit_code":N,"message":"..."}}`；
    退出码保持 0 success / 1 runtime / 2 usage / 3 skip。
  - 无 flag 时文本错误格式与 usage 输出不变；`run_manifest_mode` 缺 manifest
    path 在 `--error-json` 下只输出 JSON（不额外打印 usage）。
  - 子命令分发改用 `parsed.positionals().first()`，支持
    `rhetsim --error-json validate ...` 这类全局 flag 在前的调用。
- **测试/门禁**
  - 新增 `tests/cli/subcommands.rs`（target `cli-subcommands`）：inspect
    总览/JSON/legacy 兼容、validate 有效/无效/scenario、evidence 摘要/工件与
    canonical digest 篡改、`--error-json` usage/runtime 与双二进制。
  - `scripts/lib/check_cli_ux_p0.py` golden 纳入 `Subcommands` 段与
    `--error-json`/子命令 usage 文本。
  - `scripts/tests/cli-ux-closeout.sh` 增加 `cli_p2b_tests` 与
    `p2_subcommands_and_error_json` criterion。
  - 文档：`docs/cli-ux.md`、`docs/status.json`（render README/roadmap/
    current-plan）、`docs/memory/cli-options-table.md`、`test-layout.md`。

## 验证（实现工作树）

```bash
cargo fmt --all -- --check
cargo clippy -p rhetsim-cli -p rhetsim-test -p rhetsim-tests --all-targets --no-deps -- -D warnings
cargo test -p rhetsim-cli --lib
cargo test -p rhetsim-tests --test cli-subcommands --test cli-test --test cli-test_driver \
  --test cli-cli_ux --test cli-domains --test cli-run --test cli-monitor
python3 scripts/lib/check_cli_ux_p0.py <rhetsim-cli> <src> <commit> <pin>
```

以上在实现阶段通过（P0 golden 以当前 HEAD/pin 验证）。

## 待办

- 尚未提交、更新 pin 或运行 clean `cli-ux-closeout`；待用户确认提交后再
  记录 clean digest 与 pin。

相关：[[cli-ux-p2a]]、[[cli-options-table]]、[[test-layout]]。
