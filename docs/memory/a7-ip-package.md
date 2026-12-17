---
name: a7-ip-package
description: A7.2（2026-12-15）：ip.toml IP 包格式、本地 IP 库、conformance 门禁、ip CLI/--ip 启动加载、dev monitor ip 命令与事件/证据
metadata:
  type: project
---

# A7.2：IP 包与本地 IP 库（2026-12-15）

**范围：** A7 第二阶段：`ip.toml` 包格式、本地 IP 库、conformance-gated
install/load、`ip install/list/remove` CLI、`--ip` 启动加载、dev monitor
`ip list|install|remove|load|unload`、canonical `ip.loaded`/`ip.unloaded`
事件与 `ips` evidence/audit。`component add/del`、通用 `plugin load/unload`、
外部 Domain/CXL 留 A7.3。实现分支 `a7-ip-package`（从 `dev` `6f44d21`
创建）。

## 实现内容

- **新 crate `simulator/rhetsim-ip`**
  - `ip.toml`：`schema_version = 1`、`name`、`version`、`abi =
    "major.minor"`、`license`、可选 `source`/`description`、`[[class]]`
    （`kind` + 可选 `config` JSON 相对路径）、`[[library]]`（`platform`
    `<os>-<arch>` + 动态库相对路径）。
  - 校验 package/version/class/kind 标识、相对路径（拒绝绝对路径、`..`、
    `.`、反斜杠、NUL）、重复 class/platform、symlink/special file；校验
    插件 `name`/`version`/ABI/导出 class 集合与 manifest 完全一致。
  - 包内容 canonical SHA-256 digest：按相对路径排序，逐文件 SHA-256 后
    汇总，排除生成物 `install.json` 与 `conformance/generated/`。
  - 本地库：`RHETSIM_IP_DIR`，否则
    `${XDG_DATA_HOME:-~/.local/share}/rhetsim/ip`；布局
    `<name>/<version>/`（多版本并存），`install.json` 记录 package digest、
    abi/license/source/platform/library/origin/installed_at/classes 报告
    digest，根 `audit.jsonl` 追加 install/remove 记录（带 host 时间戳）。
    name+version 同 digest 幂等、不同 digest 拒绝覆盖；remove 支持
    `name[@version]` 或 `name@version`，多版本必须指定版本。
  - conformance 门禁：install 加载 host 平台库，逐 class 运行
    `rhetsim-component-conformance` 的 `Conformance` harness（默认 `{}` 或
    `[[class]].config` 文件），失败时不落库/不写 audit；通过后复制包树、
    写 `conformance/generated/<kind>-conformance.{json,md}` 与
    `install.json`，再原子 rename 到库目录。load 先校验 package digest、
    报告 JSON/Markdown digest、`passed=true`、`kind` 与 manifest/library/
    class 集合，再 dlopen 并验证插件元数据。
  - `IpSession`：会话内 loaded/preloaded/packages/audit/live_kinds/
    reserved_kinds；`load` 拒绝重复包、与 builtin/`--plugin`/已加载包
    class 冲突；`unload` 根据 realized live unit kind 计数拒绝 busy；证据
    `evidence()` 输出 `loaded`（当前）、`packages`（会话内加载过）、
    `audit`（会话内 install/remove），无 IP/audit 时返回 `None`（保持普通
    run evidence digest 不变）。
- **`rhetsim-control`**
  - `CommandClass::Library`（install/remove 不依赖 Session 状态；
    Created/Destroyed/ShuttingDown 也可用）；`ip load/unload` 用 `Lifecycle`
    （Running/Stopped 可用）。
  - `Session::with_builtins_and_ip(ip)` 注册 dev 命令 `ip list`、`ip
    install`、`ip remove`、`ip load`、`ip unload`（JSON args `{path}`/
    `{source}` 或 `{spec}`/`{name,version}`）。
  - `Session::emit_event` + `active_request` 让命令发出带 request_id 的
    Dev SessionEvent；load/unload 写 canonical timeline `ip.loaded`/
    `ip.unloaded` 和 Dev 事件；install/remove 写 session audit（无 canonical
    timeline 事件）。`EvidenceInput.ips` 写入 `evidence.json`/report.md。
- **`rhetsim-cli`**
  - `ip` 子命令：`rhetsim ip install <dir> [--json]`、`ip list [--json]`、
    `ip remove <name[@version]> [--json]`；`ip load/unload` 顶层被拒绝并
    提示使用 dev monitor 或 `--ip`；沿用 `--error-json` 与 usage/runtime
    退出码。
  - `--ip <name[@version]>` dev 选项（repeatable，user help 隐藏，
    `--help-all` 展示）；`composition/plugins.rs` 进程级加载 `--plugin` 与
    `--ip` 两组，catalog 注入 external class；`base_known_kinds()` 提供
    运行时 load 的 builtin/`--plugin` class 保留集。
  - monitor 在 Session 启动时构建 `IpSession`（默认库 + preloaded + live
    unit kind 计数 + reserved kinds）；预加载 IP 写 `ip.loaded`
    `origin=startup` 事件；普通无 IP run evidence 不变。
  - completion 增加 `ip` 子命令与 install/remove/list 补全；usage 增加 ip
    三行；`check_cli_ux_p0.py`/`cli-cli_ux` 纳入 `--ip` 隐藏与 `--help-all`
    检查。
- **测试/门禁**
  - `tests/ip/package.rs`（target `ip-package`）：install/list/load/remove/
    audit/conformance 报告、幂等、conformance 失败拒绝、篡改包/报告拒绝、
    路径与 class 不一致拒绝、session load/unload/busy/冲突/evidence。
  - `tests/cli/ip.rs`（target `cli-ip`）：CLI install/list/--ip 启动
    validate/run/remove、缺失包与 conformance 失败错误、dev monitor
    install/load/unload/remove 的事件/evidence、预加载 live busy 拒绝。
  - `scripts/tests/a7-ip-package.sh`，`./run.sh test a7-ip-package`：
    fmt/clippy、`rhetsim-ip` 单测、`ip-package`/`cli-ip`、构建 fixture IP
    包并跑 CLI install/list/--ip/validate/run/remove、坏 conformance 与
    audit 不变检查。

## 已验证（实现工作树）

```bash
cargo test -p rhetsim-ip
cargo test -p rhetsim-tests --test ip-package --test cli-ip
cargo test -p rhetsim-control
cargo test -p rhetsim-cli --lib
cargo test -p rhetsim-tests --test cli-subcommands --test cli-plugin \
  --test cli-monitor --test cli-cli_ux
python3 scripts/lib/check_cli_ux_p0.py target/debug/rhetsim-cli <src> <head> <pin>
./run.sh test a7-ip-package
```

工作树阶段全部通过（`a7-ip-package` 门禁通过；`check_cli_ux_p0` ok；
A7.1 回归 `./run.sh test a7-plugin-abi` 通过；`./run.sh test sim`
workspace tests 通过）。

- 2026-12-15 clean 门禁：`./run.sh test a7-ip-package` 通过（fmt/clippy、
  `rhetsim-ip` 单测、`ip-package`/`cli-ip`、fixture IP 包 CLI 全流程与
  坏 conformance 拒绝，日志
  `workspace/instances/riscv-virt/logs/a7-ip-package/`）；rhetsim
  `ba4079a1ecb7b28646af2c935db2bdfa91a5112b`，platform
  `6cabf0bc731d831518fe39033cabe7c9315484c4`。
- CLI-UX 回归：clean `./run.sh test cli-ux-closeout` `result=passed`，digest
  `fnv1a64:fbaf45a1b900beb1`（23 步全部通过、14 criteria，`platform_dirty=0`）。
- A6 回归：clean `./run.sh test a6-closeout` `result=passed`，digest
  `fnv1a64:1b43a85f62848cb2`（23 步全部通过、11 criteria，`platform_dirty=0`）。
- 环境注意：`x86_smoke` 需要 `HETERO_CC=/tmp/gcc12/root/usr/bin/gcc-12`。

## 边界 / 后续

- install 输入 v1 仅本地目录；`.tar.gz` 需要新增 tar 依赖，留后续。
- `--ip` 预加载的库由进程级 `STATE` 持有到进程结束（逻辑 unload 仍做
  零 live 检查）；运行时 `ip load` 的库由 `IpSession` 持有，`unload` 后
  无 live 引用时释放。
- 运行时 `ip load` 只注册到 Session registry；`component add/del` 在 A7.3a
  落地为预声明 manifest slot/template 的拓扑命令（不是任意 kind 实例化），
  scenario 锁 kind+version 与外部 Domain/CXL 后续。
- 无远程 registry/签名；native plugin 仍为受信任 in-process 代码。

## 提交与分支

- rhetsim：`a7-ip-package`（= 本地 `dev`，未推送）`ba4079a`
  `feat(ip): add IP package format, local library and ip control commands`。
- platform `main`：`711eb8f` `test(a7): add IP package library gate and
  control-plane docs`；`6cabf0b` `build: pin rhetsim after the A7.2 IP
  package closeout`；本文件记录 clean digest 的收口提交随后。

相关：[[a7-plugin-abi]]、[[cli-options-table]]、[[test-layout]]。
