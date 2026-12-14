---
name: cli-ux-p1-closeout
description: CLI-UX P1 收口（2026-12-14）：run 场景主路径、--run-time/错误退出码、rhetsim-test 前端与确定性报告；P1.D 门禁不新增 Python golden，由 Rust 测试 + cli-ux-closeout 覆盖
metadata:
  type: project
---

# CLI-UX P1 收口（2026-12-14）

**结论：** CLI-UX P1 分四段落地并收口：

- **P1.A** — `rhetsim run <scenario|manifest>`，scenario = manifest + 可选
  `[scenario]`/`[scenario.run]`；`ManifestSource::Scenario` /
  `Request::Scenario`；场景名解析 `RHETSIM_SCENARIOS`、`./scenarios/`、
  `./<name>.toml`；TTY 默认 monitor、非 TTY 默认 batch；`RunContext`
  共享。rhetsim `c5a1a9c`、`edcfa9d`。
- **P1.B** — 规范 `--run-time <ns>` 并保留 `--time` 别名；mode→预算明确：
  固件启动 `--steps`、Platform/manifest `--run-time`/`--quantum`（manifest
  默认 10 µs、bzImage 10 s/100 ms）、x86 `--boot-timeout <s>` 映射到
  `--run-time`；`CliError { Usage, Runtime }` 统一错误与退出码 0/1/2，boot
  路径只向 CLI 顶层返回错误，仅 `run_cli` 保留 `process::exit`。rhetsim
  `e45dbd6`。
- **P1.C** — `tools/rhetsim-test` 薄入口共享 `rhetsim_cli` frontend/control；
  `options.toml` 的 `binary = "rhetsim-cli" | "rhetsim-test" | "both"` 由
  `build.rs` 生成按 binary 过滤的 OPTIONS/help/usage/version/quick 校验，
  `ParsedArgs::parse_for`；测试专用 `--report-json <path>`（别名 `--report`）
  和 `--report-md <path>` 输出确定性 JSON/Markdown + FNV-1a64 digest（无绝对
  路径/时间戳）；退出码 0 pass/1 fail/2 usage，3 保留 skip/partial；P1 阶段
  现有测试 flag 仍对 CLI 兼容。rhetsim `09e6036`。
- **P1.D** — 不新增 `check_cli_ux_p1.py`；P1 黑盒契约由 Rust 集成测试覆盖，
  `scripts/tests/cli-ux-closeout.sh` 扩展为 P0+P1 gate（clippy 含
  `rhetsim-test`、构建两套 bin、新增 `cli_p1_tests` 步骤与 P1 exit criteria）。

## 验证

```bash
# rhetsim worktree
cargo fmt --all -- --check
cargo clippy -p rhetsim-control -p rhetsim-cli -p rhetsim-test -p rhetsim-tests \
  --all-targets --no-deps -- -D warnings
cargo test -p rhetsim-tests --test cli-cli_ux --test cli-domains \
  --test cli-run --test cli-monitor --test cli-test

# platform gate
./run.sh test cli-ux-closeout --source-ref 387e335b70db27928ecc6f4b76adda1e12bf7ed3
```

- 门禁报告：`workspace/instances/riscv-virt/logs/cli-ux-closeout/cli-ux-closeout.{json,md}`
  （`closeout: rhetsim-cli-ux-p1`，含 P0 criteria + P1 criteria）。
- 2026-12-14 clean 验证：`result=passed`，18 步全通过，digest
  `fnv1a64:2e4428d924c78f49`，rhetsim
  `387e335b70db27928ecc6f4b76adda1e12bf7ed3`，platform
  `afe15be44257561cb6fe512c29706877b0db2b62`（`platform_dirty=0`）。
- 本轮 rhetsim `dev` = `387e335`（已推送 `origin/dev`），平台 pin 更新为
  `387e335b70db27928ecc6f4b76adda1e12bf7ed3`。

## 提交与分支

- rhetsim `cli-ux-p1`（= 本地 `dev`，未推送）：`c5a1a9c`、`edcfa9d`（P1.A）、
  `e45dbd6`（P1.B）、`09e6036`（P1.C）、`387e335`（P1.D quick/discovery test）。
- platform `main`：`ea8c7eb`（rhetsim alias + both CLI bins）、`afe15be`
  （P1.D extended closeout gate + docs/status/memory；clean gate digest 基于此
  commit）；本文件记录 clean digest 的收口提交随后。

## 已知边界

- P2 才迁移平台脚本测试调用、移出/隐藏 CLI 的已迁移 test flag、确认 SDK
  release 不含 `rhetsim-test`；当前 `rhetsim-test` 不进 release 资产但 CLI
  仍接受旧测试 flag。
- 报告 digest 使用 FNV-1a64（与现有 closeout 摘要一致），A6 evidence 门禁
  接入后切 SHA-256；报告字段/规范以 `report/test_run.rs` 为准。
- `--report-json` 依赖报告目录可写；写入失败按 runtime failure 退出 1。
- 交互 monitor 的 P1 生命周期由 `cli-monitor` 测试与既有控制面覆盖；QMP
  wiring 属 P2/A6。

相关：[[cli-options-table]]、[[test-layout]]、[[platform-model]]。
