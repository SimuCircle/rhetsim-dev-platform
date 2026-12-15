---
name: cli-ux-p2c
description: CLI-UX P2.C（2026-12-15）：JSON monitor 事件流 v1、bash/zsh/fish completion、本地 unix QMP 接线、component new/conformance 薄封装
metadata:
  type: project
---

# CLI-UX P2.C：JSON 事件流 / completion / QMP / 组件作者子命令（2026-12-15）

**范围：** 完成 CLI-UX 最后阶段；`ip` CLI 与动态插件留 A7。实现分支
`cli-ux-p2c`（从 dev `a909053` 创建）。

## 落地内容

- **JSON monitor 事件流 v1**
  - `SessionEvent` 增加 `detail: Option<String>`；`Session` 新增生命周期事件：
    `session.started`、`session.resumed`、`session.stopped`、
    `session.destroyed`、`session.evidence`（含 path detail）；命令事件带
    `name=... ok=...` detail。
  - stdio `--monitor-json` 与 dev unix monitor 共用事件 envelope
    `{schema_version:1,event,seq,step,audience,request_id,detail}`；命令响应
    `{schema_version:1,request_id,name,result|error}`（stdio）或加 `id`
    （dev monitor）。stdio 只显示 User audience 事件；dev 可见全部。
  - `--monitor-json` stdout 为纯 JSON 行：guest console 字节仅写
    `logs/console.log`；x86 KVM 通过新增 `KvmCpu` `set_property("console","off")`
    在 JSON monitor 模式静音（文本 monitor/其他路径不变）。
- **Shell completion**
  - 新增 `rhetsim completion <bash|zsh|fish>`（`completion.rs`）：只纳入当前
    binary 且 `audience="user"` 的选项（含别名），附子命令与 machine
    registry 名称（`-machine`/`--machine`）；无外部依赖、确定性输出。
  - 未知 shell / 缺 shell / 额外参数 / `--json` 为 usage exit 2，兼容
    `--error-json`；bash 脚本由 `bash -n` 验证。
- **QMP 本地接线**
  - 新增 dev 选项 `--qmp unix:<path>`；`qmp_monitor.rs` 实现 0600 本地 unix
    socket（复用 `rhetsim-qemu-adapter` 的 `qmp::types`），与
    `--monitor`/`--dev-monitor` 共用同一 Session loop；仅 Platform/manifest
    会话路径可用（同 monitor 限制）。
  - 命令映射：`qmp_capabilities`/`query-status`/`query-version`/
    `query-commands` 本地协议处理；`query-status`/`stop`/`cont`/
    `system_powerdown`/`quit` 提交 Session typed commands（Dev audience）；
    `system_reset` 返回成功并广播 `RESET`（不新增 guest 重启）。
  - SessionEvent → QMP 事件：`session.stopped→STOP`、
    `session.resumed→RESUME`、`session.destroyed→SHUTDOWN`；
    `system_powerdown` 额外广播 `POWERDOWN`；QMP 错误返回标准
    `{error:{class,desc}}`。不开 TCP/远程。
- **组件作者子命令（A7 前薄封装）**
  - `component new <name> [--dir <path>]`（`authoring.rs`）：内嵌
    `templates/component-timer` 文件，重写 package/kind/identifier，并把
    path 依赖改为当前 simulator 源码树绝对路径（`RHETSIM_SRC` 或编译时/祖先
    目录探测）；拒绝覆盖既有目录。
  - `conformance <path> [--json]`：运行 `cargo test --manifest-path
    <path>/Cargo.toml --test conformance`，设置 `RHETSIM_CONFORMANCE_DIR`
    （未设置时用临时目录并清理），解析 `*-conformance.json` 生成摘要；
    cargo 失败 runtime exit 1，JSON 输出含 `path/passed/report_count/reports`。
- **测试/门禁/文档**
  - 新增 target `cli-qmp`（`tests/cli/qmp.rs`）：socket 权限、握手、
    capabilities/version/commands/query-status、stop/cont 与 STOP/RESUME、
    system_reset/RESET、powerdown/POWERDOWN/SHUTDOWN、quit、非法 JSON、
    socket 清理与 evidence。
  - `tests/cli/subcommands.rs` 增加 completion、component new、conformance
    （伪 crate 快速运行 cargo test）测试；`tests/cli/monitor.rs` 增加
    schema_version、audience、生命周期事件与纯 JSON stdout（含 x86 console
    静音）断言。
  - `check_cli_ux_p0.py` 纳入新 subcommand 与 `--qmp`/`--dir`；平台
    `cli-ux-closeout.sh` 增加 `cli_qmp_tests` 与
    `p2_monitor_json_completion_qmp` criterion。
  - 文档：`rhetsim:docs/design/cli-ux.md`、`rhetsim:docs/design/control-plane.md` §19 实现记录、
    `docs/status/status.json`/render、本文件与 MEMORY/current-plan/options/test-layout。

## 验证（实现工作树）

```bash
cargo fmt --all -- --check
cargo clippy -p rhetsim-control -p rhetsim-cli -p rhetsim-test -p rhetsim-tests \
  -p rhetsim-cpu-x86 -p rhetsim-qemu-adapter --all-targets --no-deps -- -D warnings
cargo test -p rhetsim-control --lib
cargo test -p rhetsim-cli --lib
cargo test -p rhetsim-tests --test cli-subcommands --test cli-test \
  --test cli-test_driver --test cli-cli_ux --test cli-domains --test cli-run \
  --test cli-monitor --test cli-qmp
python3 scripts/lib/check_cli_ux_p0.py <rhetsim-cli> <src> <commit> <pin>
```

以上均在实现阶段通过（P0 golden 以当前 HEAD/pin 验证）。

- 2026-12-15 clean 门禁：`./run.sh test cli-ux-closeout` `result=passed`，
  digest `fnv1a64:5860d68a97682068`，rhetsim
  `b086331edf6fb5d76c0709a4c7d691cbeddb88e8`，platform
  `2d2d630f809045866a12cf8423acc26a9c92d7c8`（`platform_dirty=0`），
  23 步全部 passed；14 个 exit criteria（含
  `p2_monitor_json_completion_qmp`）全部 passed。
- A6 回归：clean `./run.sh test a6-closeout` `result=passed`，digest
  `fnv1a64:d64c42fb53eed58d`，23 步全部 passed、11 criteria 全部 passed，
  `platform_dirty=0`。
- 环境注意：`x86_smoke` 需要 `HETERO_CC=/tmp/gcc12/root/usr/bin/gcc-12`
  （同 P2.A/P2.B）。

## 提交与分支

- rhetsim：`cli-ux-p2c`（= 本地 `dev`，未推送）`b086331`
  `feat(cli): add monitor JSON events, completion and QMP frontend`。
- platform `main`：`c58af57` P2.C 平台门禁/脚本/文档/状态；`2d2d630`
  `build: pin rhetsim after the CLI-UX P2.C closeout`；本文件记录 clean
  digest 的收口提交随后。

## 已知边界 / 后续

- A7 后续：动态插件 ABI / IP 包 / `ip install|list|load|remove|unload` CLI；
  当前 `component new`/`conformance` 是 A7 前的薄封装（依赖 simulator 源码树
  path 依赖与 cargo）。
- QMP 仅本地 unix socket 兼容子集；`system_reset` 返回 `RESET` 事件但未实现
  guest 重启；`system_powerdown`/`quit` 映射 Session `shutdown`。
- `--monitor-json` 只输出 User audience 事件；dev/QMP 客户端可见全部。

相关：[[cli-ux-p2b]]、[[cli-options-table]]、[[test-layout]]。
