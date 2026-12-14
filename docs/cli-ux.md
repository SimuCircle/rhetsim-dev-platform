# CLI / 人机接口改进计划（CLI-UX）

> 状态：讨论定稿 · 2026-12-14
>
> 本文是 CLI 人机接口的决策与计划记录，不是实现方案。帮助文本排版、
> 退出码枚举、JSON 错误字段留到实现时再定。
>
> 范围：`rhetsim-cli` 的用户可见表面——help/version、发现、参数命名、
> 时间预算、输出流与退出码、交互 monitor（与 `docs/control-plane.md`
> 对齐）。不包含组件 API/ABI（`docs/component-kit-abi.md`）。

## 1. 目标与原则

- 对齐 `docs/platform-model.md` 的两类用户与两个试金石：
  - 软件用户：只读 README，10 分钟内跑起 demo 场景；
  - 组件开发者：只读 Component API 文档，一天内写出 UART IP 并通过
    conformance。
- `options.toml` 仍是选项单一事实源：help、校验、别名、audience 都从它
  生成。
- audience 分层：`user` 默认可见；`dev`（测试/内部开关）默认隐藏，
  `--help-all` 或 dev 入口显示。
- 不破坏现有自动化：平台脚本与 CI 依赖的语义变更必须有迁移方案。

## 2. 现状问题（2026-12-14 评审）

1. **help 是一堵墙**：`options.toml` 106 个选项，72 个都在同一个
   `Manifest options` 段；`--json`、`--schema`、`--print-models`、`--help`
   本身未出现在 help。
2. **`--help` 输出到 stderr**：`build.rs` 的 `print_usage()` 用 `eprint!`；
   实测 stdout 0 字节、stderr 10,463 字节、exit 0，无法 `--help | less`。
3. **没有 `--version`**。
4. **没有 `--list-machines`**：`-machine` 合法值只写在静态 help 文本里；
   provider registry 已存在。
5. **`-nographic` 语义与 QEMU 不一致**：这里
   `interactive = !nographic && !--batch`（`quick.rs:602`），而平台脚本
   与测试大量用 `-nographic` 表示非交互，不能静默改语义。
6. **没有运行时 monitor/QMP**：交互只有 `Ctrl-A X` 退出；QMP server 已
   实现但未接入（`rhetsim-qemu-adapter/src/lib.rs`）。
7. **三套时间预算**：`--time <ns>`（默认 10000）、`--steps <n>`（boot 默认
   1e8）、`--boot-timeout <s>`（x86 默认 120），单位和生效模式不同。
8. **测试/CI 开关与用户选项混排**：`--k230-*`、`--child-stop-marker`、
   `--dump-mem-*`、`--aux-uart-*` 等。
9. **命名不统一**：`--virtio-net`/`--pci-virtio-net`、`--net-backend`/
   `--pci-net-backend`、manifest `config.*` vs CLI flag。
10. **错误/退出码不统一**：usage exit 2；`boot/root.rs` 多处
    `process::exit(1)`/`error!`；错误输出有 `eprintln` 与 tracing 两种。
11. **组件作者循环偏重**：A7 前外部组件仍需重建 CLI，`ip install/load`
    未落地。

## 3. 决策与工作项

**CLI-UX-AUD — audience 与 help 信息架构（P0）**
- `options.toml` 增加 `audience = "user" | "dev"` 与主题 `help_section`：
  Boot/Machine、Devices/Net、Debug/Trace、Fidelity/Perf、K230、
  x86/Hetero、Test hooks 等。
- `--help` 默认只显示 `user`；`--help-all` 显示全部；可选 `--help <topic>`。
- 所有选项（含 `--help`、`--version`、`--json`、`--schema`、
  `--print-models`）在 help 中有条目。

**CLI-UX-IO — 流与退出码（P0）**
- `--help`/`--version` 输出到 stdout（exit 0）；用法/参数错误到 stderr
  （exit 2）；运行/启动失败 exit 1；guest timeout/失败可细分（实现时定）。
- 统一错误前缀与来源；结构化 `--error-json` 留 P2。
- 目标：usage=2、runtime=1、success=0；`boot/root.rs` 的
  `process::exit` 收敛为 control/entry 返回错误。

**CLI-UX-VER — 版本（P0）**
- `--version` 输出版本、构建 commit、模拟器 pin（由 build.rs 注入）。

**CLI-UX-MACH — 发现（P0）**
- `--list-machines`：从 `rhetsim_control::providers::default_registry()`
  生成 name/aliases/default cpu/描述。
- 与 `--list-units [--json --schema]`、`--print-models` 组成发现面。

**CLI-UX-QEMU — QEMU 兼容语义（P0 文档，P1 决策）**
- 现状：`-nographic` 是非交互；平台脚本/测试依赖此行为。
- 决策：不静默改；先文档化差异；把 `--batch` 作为非交互规范名；未来
  版本再评估 QEMU 兼容模式（交互 `-nographic`）并提供迁移期/告警。

**CLI-UX-TIME — 时间预算（P1）**
- 明确 mode→预算：boot 用 `--steps`/`--boot-timeout`；manifest 用
  `--time`/`--quantum`。
- help 说明默认值与单位；重命名/新增 `--run-time` 等保留别名；复核
  manifest 默认 10µs 是否合理。

**CLI-UX-MON — 运行时 monitor（P1，依赖 5A）**
- 按 `docs/control-plane.md` 实现 v1：Session 在 `rhetsim-control`；
  stdio 用户 monitor + unix 开发者 monitor；typed registry/audience；
  `status/list/run/stop/shutdown/console/evidence/logs/help`；命令在
  step 边界应用；空闲时响应命令。
- `Ctrl-A c` 在 guest 串口 ↔ 用户 monitor 间切换。
- QMP：按 control-plane `CP-Q1`，v1 不接线；v2 再作为前端接入现有
  QMP server。
- `evidence`/`logs` 命令与 A6 对齐。

**CLI-UX-ERR — 错误收敛（P1）**
- 统一 `OmniError`/控制面错误到退出码与文本；boot 路径不再直接
  `process::exit`；提供稳定的 exit code 表。

**CLI-UX-CMD — 长期形态（P2）**
- 评估 machine-scoped 子命令（如 `rhetsim run -machine ...`、
  `rhetsim inspect ...`）、scenario source、JSON 事件流、shell 补全。
- A7 的 `ip install/load` 进入 dev monitor/CLI，闭环组件作者循环。

## 4. 分期与验收

| 优先级 | 工作项 | 依赖 | 估计 |
|---|---|---|---|
| P0 | AUD/IO/VER/MACH/QEMU 文档 | 无；与 5A/5B 并行，注意 entry 冲突 | 1–3 天 |
| P1 | TIME、MON、ERR | 5A；MON 的 evidence 部分依赖 A6 | 2–4 周（MON 为主） |
| P2 | CMD、`--error-json`、QMP wiring、ip CLI | A6/A7 | 后续 |

- 顺序：P0 可在 5A 收口后立即做（或与 5B 并行）；MON 在 5A 后启动，
  其 evidence 命令随 A6；QMP 按 `CP-Q1` 的 v2。
- 验收：`./run.sh test cli-ux-closeout`（脚本随实现落地）——
  P0：help 流/section/audience golden、`--version`、`--list-machines`、
  退出码、`-nographic` 回归；P1：monitor 命令/audience/生命周期测试。

## 5. 非目标

- GUI/Web 控制台、多实例 daemon、远程认证（platform-model v3）。
- AI agent API/MCP（等控制 API 与证据 JSON 稳定）。
- 改变 control-plane `CP-Q1`（QMP v1 不接线）的现状。
- 动态 CPU/IP 插件（A7/5B）。

## 6. 相关

`docs/control-plane.md`、`docs/platform-model.md`、
`docs/simulator-control-flow.md`、`docs/evidence.md`、
`docs/component-kit-abi.md`。

## 7. 决策索引

| ID | 决策 |
|---|---|
| CLI-UX-AUD | audience + help 分组；默认 user，`--help-all` 显示 dev |
| CLI-UX-IO | help/version 到 stdout；usage=2、runtime=1 |
| CLI-UX-VER | `--version` 带版本/commit/pin |
| CLI-UX-MACH | `--list-machines` 由 provider registry 生成 |
| CLI-UX-QEMU | `-nographic` 差异先文档化，不静默改语义 |
| CLI-UX-TIME | mode→时间预算明确；help 说明单位/默认 |
| CLI-UX-MON | control-plane v1 monitor；QMP 按 CP-Q1 的 v2 |
| CLI-UX-ERR | 统一错误/退出码；boot 路径不再 process::exit |
| CLI-UX-CMD | 长期：subcommand/scenario/JSON events/completion/ip CLI |
