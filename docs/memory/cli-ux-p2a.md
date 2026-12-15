---
name: cli-ux-p2a
description: CLI-UX P2.A（2026-12-15）：测试 flag 立即移出 rhetsim-cli、help/topic 按 binary 过滤、平台构建/脚本迁移到 rhetsim-test、SDK 资产排除 rhetsim-test、测试拆分
metadata:
  type: project
---

# CLI-UX P2.A：测试前端迁移 / CLI 清理（2026-12-15）

**决策：** 按已确认的 P2.A 范围，测试/CI 专用 flag 立即从 `rhetsim-cli`
移出，不再保留隐藏兼容；CLI 遇到即返回 usage exit 2（`unknown option`），
全部迁移到 `rhetsim-test`。

## 落地内容

- **options.toml**：Test hooks 全部（`--k230-media-*`、`--k230-pipeline-frames`、
  `--k230-ai-stop-at-done`、`--no-init-early-stop`、`--child-uart-*`、
  `--uart-input*`、`--aux-uart-input*`、`--child-stop-marker`、`--dump-mem*`）
  与 K230 perf report/label 6 项改为 `binary = "rhetsim-test"`；已有
  `--report-json`/`--report-md`/`--replay` 保持 test-only。CLI 仍保留用户选项、
  inspection 和 `--dev-monitor`。
- **help/topic**：`build.rs` 的 topic 列表按 binary 计算可用 section；CLI
  `--help-all` 不再显示 `Test hooks`，CLI `--help test`/`--help-all test` 返回
  unknown topic；`rhetsim-test --help/--help test` 显示完整测试 flag。
- **平台启动**：`scripts/instance-run.sh` 检测 PASSTHROUGH 中任意 test-driver
  flag 后自动选择 `bin/rhetsim-test`（`RHETSIM_BIN` 仍可覆盖）；直接调用二进制的
  测试脚本（`active-child*`、`boundary-guest`、`power-control`、`em-1`）显式使用
  `bin/rhetsim-test`，K230 脚本经 `run.sh start` 自动选择并检查 test 二进制存在。
- **构建/安装**：`build-simulator.sh` 同时构建 `rhetsim-cli` + `rhetsim-test`
  到缓存；`build-all.sh`/`instance-build.sh`/`build-x86-instance.sh` 安装
  `bin/rhetsim-test` 并写入 runtime manifest；`verify_release_manifest.py`
  明确禁止 release 资产包含 `rhetsim-test`（打包脚本仍只复制 CLI/别名）。
- **测试**：拆分 `tests/cli`：
  - `tests/cli/test.rs`（target `cli-test`）：CLI 用户面边界，逐个断言所有
    test-only flag 被 CLI exit 2 拒绝、help-all/topic 不泄漏测试选项。
  - `tests/cli/test_driver.rs`（target `cli-test_driver`）：test driver 的
    help/version、binary 选项过滤、确定性报告、replay 与已迁移 flag 接受。
  更新 `cli_ux.rs`、`domains.rs`、`entry/rhetsim-cli/src/lib.rs` 与
  `profiles/mod.rs` 单元测试解析（2026-12-16 重做后无 per-machine handler）；`check_cli_ux_p0.py` P0 golden 更新。
- **closeout**：`cli-ux-closeout.sh` 增加 `cli_p2_tests`、
  `test_driver_install`、`test_driver_launch` 步骤与
  `p2_test_flag_migration` criterion；`a6-closeout.sh` 的 CLI evidence step
  同时运行 `cli-test` + `cli-test_driver`。

## 验证

```bash
cargo fmt --all -- --check
cargo clippy -p rhetsim-cli -p rhetsim-test -p rhetsim-tests --all-targets --no-deps -- -D warnings
cargo test -p rhetsim-cli --lib options_tests
cargo test -p rhetsim-tests --test cli-test --test cli-test_driver \
  --test cli-cli_ux --test cli-domains --test cli-run
./run.sh test sim --instance riscv-virt
python3 scripts/lib/check_cli_ux_p0.py <rhetsim-cli> <src> <commit> <pin>
./run.sh test boot riscv-virt
./run.sh test em-1 canmv-k230 --no-build
./run.sh test active-child riscv-virt
```

以上均通过；`instance-run` 的 test flag 自动选择通过
`--print-expanded --dump-mem` 验证，release 打包仅含 `rhetsim`/`rhetsim-cli`。

- 2026-12-15 clean 门禁：`./run.sh test cli-ux-closeout` `result=passed`，
  digest `fnv1a64:fe376a20901ef609`，rhetsim
  `daf850015728447a0cd9e7f994da1a238af5a46f`，platform
  `dca2c7a76e372b33cdd67ff2bf02a98c9aaf6bff`（`platform_dirty=0`），
  21 步全部通过；12 个 exit criteria（含 `p2_test_flag_migration`）全部 passed。
- A6 回归：clean `./run.sh test a6-closeout` 同样通过，digest
  `fnv1a64:ff003d74de5db4ca`，`platform_dirty=0`。
- 环境注意：本机 `x86_smoke` 的 hetero guest driver 需要
  `HETERO_CC=/tmp/gcc12/root/usr/bin/gcc-12`（系统 gcc 11 无法编译 6.8 内核模块）。

## 提交与分支

- rhetsim：`cli-ux-p2`（= 本地 `dev`，未推送）`daf8500`
  `feat(cli): scope test-driver flags to rhetsim-test`。
- platform `main`：`ff062eb` P2.A 平台门禁/脚本/文档/状态；`dca2c7a`
  `build: pin rhetsim after the CLI-UX P2.A closeout`；本文件记录 clean
  digest 的收口提交随后。

## 已知边界 / 后续

- P2.B/C 仍未做：`inspect`/`validate`/`evidence show` 子命令化、
  `--error-json`、JSON 事件流、completion、QMP wiring、A7 后的 `ip` CLI。
- `--aux-uart-log`/`--aux-uart` 仍是用户选项；`--aux-uart-input*` 已归 test
  driver；K230 交互 tmux 经由 `instance-run.sh` 自动选择 test driver。
- `rhetsim-test` 不进入 release 资产；`build-all.sh` 使用外部 `RHETSIM_CLI`
  且旁边没有 `rhetsim-test` 时只会警告并跳过安装（SDK 构建不需要测试前端）。

相关：[[cli-ux-p1-closeout]]、[[cli-options-table]]、[[test-layout]]。
