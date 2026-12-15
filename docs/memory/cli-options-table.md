---
name: cli-options-table
description: "rhetsim-cli 选项单一来源：apps/rhetsim-cli/options.toml + build.rs 生成 OPTIONS 表、--help、quick 模式检测、未知选项校验；args::ParsedArgs 统一解析与类型化访问（阶段 2，rhetsim ba31144）"
metadata:
  node_type: memory
  type: project
---

# rhetsim-cli 选项表（阶段 1/2，2026-12-07）

## 结论

参考 QEMU `qemu-options.hx`，CLI 的选项元数据从 `main.rs` 提取到
`apps/rhetsim-cli/options.toml`（rhetsim commit `1df3132`）：

- `[[option]]`：`name`、`aliases`、`arg`（帮助里的 metavar）、`help`、
  `help_section`、`selects_quick`、`repeatable`（后两项供生成器/后续阶段用）；
- `[usage].lines`：usage 前导文本；
- `[[static_section]]`：Quick mode、x86 KVM quick mode、x86 manifest units
  的静态帮助（含 `config.*` 键说明）。

`build.rs`（build-dependency `toml = "0.8"`）生成 `OUT_DIR/options_generated.rs`：

- `OPTIONS: &[OptDef]`（名称/别名/参数/help/quick 选择）；
- `usage_text()`/`print_usage()`：Manifest options 自动对齐渲染 + 静态段；
- `is_quick_flag()`：由 `selects_quick` 生成，`quick.rs` 只做转发；
- `validate_args()`：未知长/短选项返回 `unknown option '...' (try --help)`，
  `ParsedArgs::parse` 会先调用它，`main` 在 logging 初始化后构建 parser，
  出错退出码 2。带值选项会跳过下一个 token（`--flag value`），支持
  `--flag=value`；`--` 之后不再校验。

阶段 1 收敛元数据/帮助/校验（`1df3132`）。阶段 2（`ba31144`）新增
`apps/rhetsim-cli/src/args.rs`：

- `ParsedArgs::parse(&args)`：按 OPTIONS 一次扫描，别名归一化到 canonical
  name，记录每次出现；支持 `--flag value` 与 `--flag=value`；拒绝未知选项、
  缺值、以及 flag 带内联值。`main` 在 logging 初始化后构建一次，manifest
  路径取自 `positionals()`。
- 访问器：`flag()`、`str()`/`str_all()`/`str_last()`、`num()`、`addr()`、
  `addr_checked()`、`positionals()`。`str/num/addr` 取首次出现（沿用原
  `parse_str_opt/parse_opt/parse_addr_opt`），quick 模式标量用 `str_last`
  保持原 match 的“后者覆盖”；`addr_checked` 非法地址退出 2。
- 旧的 `parse_str_opt/parse_str_all/parse_opt/parse_addr_opt` 已删除；
  `main`、`boot_riscv_linux`、`quick`、`mttcg`、`timeline`、`x86` 均改为
  访问器。`-bios/--bios` 合并为 `--firmware` 的别名。
- `quick::parse(args)` 仅测试用；运行路径为 `quick::run(&ParsedArgs)` →
  `parse_parsed()`。x86 quick/manifest 所需 `--riscv-soc-firmware` 现在
  也能通过 quick 解析（此前会被 quick match 拒绝）。

## 怎么加一个选项

1. 在 `options.toml` 加 `[[option]]`（写清 `arg`、`help`、`help_section`，
   quick 模式首参再加 `selects_quick = true`）；
2. 在 `main.rs`/`quick.rs` 里用 `ParsedArgs` 访问器读取，例如
   `parsed.str("--foo")`（首次）、`parsed.str_last("--foo")`（quick 标量）、
   `parsed.flag("--foo")`、`parsed.str_all("--foo")`（可重复）；
3. 运行 `cargo test -p rhetsim-cli --lib`（ParsedArgs 单测）与
   `cargo test -p rhetsim-tests --test cli-domains`，以及
   `./run.sh test boot riscv-virt`、`./run.sh test k230`。

未知选项由生成的 `validate_args()` 拒绝（`ParsedArgs::parse` 会先调用它），
退出码 2；如果脚本里用了未登记的历史 flag，会在 CLI 退出 2
（阶段 1 已核对全部长选项与短选项）。`--` 之后不再当作选项。

## 验证

```bash
cargo test -p rhetsim-cli --lib  # ParsedArgs 单测
cargo test -p rhetsim-tests --test cli-domains --test cli-x86_kvm
cargo clippy -p rhetsim-cli --all-targets --no-deps -- -D warnings
cargo run -p rhetsim-cli -- --help
cargo run -p rhetsim-cli -- --bogus   # exit 2
./run.sh test boot riscv-virt
./run.sh test k230
```

x86 集成测试中的 `manifest_mode_enumerates_riscv_soc` 需要
`RHETSIM_RISCV_SOC_FIRMWARE` 指向任意可读文件（如 `/bin/true`），否则该
用例会因缺固件失败；这是既有环境要求，与本次解析重构无关。

相关：[[rhetsim-rust-toolchain]]。

## 2026-12-14 更新（CLI-UX P0/P1）

当前选项表位于 `entry/rhetsim-cli/options.toml`（不是旧 `apps/` 路径）。
`build.rs` 仍是单一来源生成器：

- 选项元数据增加 `audience = "user" | "dev"`、`help_section`、`binary =
  "rhetsim-cli" | "rhetsim-test" | "both"`；静态段支持 `binary` 过滤。
  `[usage]` 与 `[usage.rhetsim-test]` 分别提供两套 usage 前导文本。
- 生成 API 按 binary 过滤：`validate_args_for(binary, args)`、
  `help_text_for`、`usage_text_for` / `print_usage_for`、
  `version_text_for`、`is_quick_flag_for`、`option_applies`；旧单参数
  wrapper 仅 `#[cfg(test)]` 兼容单测。
- `ParsedArgs::parse_for(Binary, args)` 是运行入口；`parse` 仅测试用。
  `Binary::{Cli, Test}` 决定错误前缀（`rhetsim-cli:` / `rhetsim-test:`）、
  version 首行和 `run_cli_for` 入口；`tools/rhetsim-test` 是薄入口。
- 选项语义：`--run-time` 为规范名（`--time` 别名），`num_checked`/
  `opt_num_checked` 拒绝非法数字并退出 2；`--report-json`（别名 `--report`）
  与 `--report-md` 仅 `rhetsim-test` 可用，写出 `report/test_run.rs` 的
  确定性 JSON/Markdown + FNV-1a64 digest；`audience`/`binary` 过滤保证 CLI
  help 不泄露测试专用选项。
- 验证：`cargo test -p rhetsim-cli --lib`、`cargo test -p rhetsim-tests
  --test cli-cli_ux --test cli-domains --test cli-run --test cli-monitor
  --test cli-test`；平台门禁 `./run.sh test cli-ux-closeout`（P0 golden +
  P1 Rust tests）。

## 2026-12-15 更新（CLI-UX P2.A）

- 24 个测试/性能报告选项（Test hooks 全部 + K230 perf report/label 6 项）改为
  `binary = "rhetsim-test"`；加上已有 `--report-json`/`--report-md`/`--replay`，
  CLI 按 metadata 立即拒绝全部 test-only 选项（usage exit 2）。
- `help_text_for` 的可用 topic 改为按 binary 计算；CLI `--help-all` 不显示
  `Test hooks`，CLI 的 `test` topic 返回 unknown；`rhetsim-test` 保留完整
  test hooks/test frontend 段。
- `tests/cli/test_driver.rs`（target `cli-test_driver`）承接 test driver 测试；
  `tests/cli/test.rs`（target `cli-test`）只覆盖 CLI 用户面边界与拒绝规则。

## 2026-12-15 更新（CLI-UX P2.B）

- 新增 `--error-json`（`binary = "both"`, user, general）作为全局结构化错误
  开关；`run_cli_for` 检测原始 args 中的 `--error-json`，将 `CliError`
  以 `{"error":{"binary","kind","exit_code","message"}}` 单行 JSON 输出到
  stderr，退出码保持 0/1/2/3。
- `options.toml` usage 增加 `inspect`/`validate`/`evidence show` 条目，并
  新增用户静态段 `Subcommands`；P0 golden 检查该段与 `--error-json`。
- 子命令分发改用 `ParsedArgs::positionals().first()`，因此
  `rhetsim-cli --error-json validate <source>` 仍进入 validate 子命令；
  `--error-json` 单独触发缺 manifest path 的用法错误 JSON。
- 新增 `tests/cli/subcommands.rs`（target `cli-subcommands`），CLI 侧新增
  `subcommands.rs` 模块（见 [[cli-ux-p2b]]）。

## 2026-12-15 更新（CLI-UX P2.C）

- 新增 `--qmp <unix:path>`（dev，`binary=both`）与 `--dir <path>`（dev，
  `component new` 目标目录）；usage 与 `Subcommands` 静态段增加 `completion`、
  `component new`、`conformance`。
- `completion <bash|zsh|fish>` 从 `options_generated::OPTIONS` 读取
  binary+user audience 选项，并补充子命令与 machine registry 名称；按调用
  程序的 basename 生成脚本（`rhetsim-cli`/`rhetsim`/`rhetsim-test`）。
- `component new` / `conformance` 的辅助解析在 `authoring.rs`；
  `conformance --json` 可生成摘要，其他运行 flag 仍由全局 `--error-json`
  渲染错误。
- MONITOR JSON schema 与 QMP 映射见 [[cli-ux-p2c]] 与
  `rhetsim:docs/design/control-plane.md` §10/§11。

## 2026-12-15 更新（A7.1 `--plugin`）

- `options.toml` 新增 `--plugin <path>`（dev，`binary=both`，可重复）：
  启动期由 `composition/plugins.rs` 在 help/version 之后、discovery/命令
  分发之前加载；loaded plugin 的 class 通过 `ComponentCatalog` 注入
  `catalog_and_registry()`，对 `inspect`/`validate`/`--list-units`/
  `--print-models`/`run`/realize 全部可见。
- `--list-units --json` 中外部 class 的 `source` 为 `"external"`；无效
  plugin path/ABI/class/配置均走稳定 runtime error（exit 1）并支持
  `--error-json`。
- 加载库生命周期：class 工厂 closure 与 realized `PluginUnit` 持有
  `Arc<PluginLibrary>`；CLI 进程级 plugin set 保留到进程结束（无运行时
  unload，A7.2）。

相关：[[cli-ux-p2a]]、[[cli-ux-p2b]]、[[cli-ux-p2c]]、[[a7-plugin-abi]]。


## 2026-12-15 更新（A7.2 `ip` CLI / `--ip`）

- `options.toml` usage 增加 `rhetsim ip install <dir> [--json]`、
  `ip remove <name[@version]> [--json]`、`ip list [--json]`（两套 binary
  usage 同步）；新增 dev 选项 `--ip <name[@version]>`（repeatable，user
  help 隐藏，只由 `--help-all` 展示）。
- `args`/`composition/plugins.rs` 在 help/version 后、discovery/命令分发
  前加载 `--plugin` 与 `--ip`；`--ip` 走本地 IP 库验证并并入 catalog。
- `completion.rs` 增加 `ip` 子命令与 `install remove list` 补全；
  `check_cli_ux_p0.py`/`tests/cli/cli_ux.rs` 检查 user help 不泄露 `--ip`
  且 `--help-all` 包含 `--ip <name[@version]>`。
- 顶层 `ip load/unload` 是 usage error（提示 dev monitor/`--ip`）；
  `ip install/remove/list` 支持 `--json` 与 `--error-json`。
