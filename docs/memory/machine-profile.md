---
name: machine-profile
description: 机器 profile 分层（2026-12-16 更新）：所有 machine 差异是声明式配置，profile 数据由通用 boot runtime 解释，无每 machine 代码 handler
metadata:
  type: project
---

# 机器 profile：声明式数据 + 通用 runtime（2026-12-16 更新）

**决策：** machine 之间只有配置差异。reference 目录只放声明式
`machine.toml` / `board.toml` / `soc/*.toml` / `profile.toml`；quick
preset 也只是把这些参考配置（含 DTB 字节）在编译期嵌入为数据源，不
存在每 machine 的启动路径或代码 handler。

```text
platforms/reference/embedded/canmv-k230/
├── machine.toml          profile = "k230"; profile_file = "profile.toml"
├── profile.toml          纯数据：aux_uart、stop markers、perf labels
└── board.toml / soc/…

entry/rhetsim-cli/src/profiles/
└── mod.rs                ProfileDesc + 通用 BootHooks（数据解释，无 registry）
```

> note：`machine.toml` 的 `profile = "k230"` 是选择 K230 SoC 平台的
> 策略数据块（console/markers/perf labels）；machine 名是 `canmv-k230`。
> `k230` 是 CPU/SoC 类型，不是 quick machine 名。

## 原则

- 所有设备（root 与 active child、boundary view）都经 manifest +
  `ComponentClass`/`Realizer` 构造、映射和 IRQ 接线；generic boot 不按
  unit kind 做 `new`/`bus.map`。需要具体句柄时通过 `Unit::shared_handle`
  取服务/架构句柄（RISC-V 启动取 CPU/CLINT/PLIC/finisher；PCI slot 服务取
  PciHost）。
- `BootDesc.route = "firmware" | "platform"` 是显式配置；`document_route`
  只看文档配置（及 CLI `--firmware` 覆盖），不看 `ManifestSource`。quick
  与 manifest/scenario 走同一条 `run_document`/`execute` 路径。
- 机器差异（地址表、CPU profile、firmware/hart/big-core 配置、console/aux
  UART、stop markers、perf labels、媒体/加速设备）全部来自配置；generic
  runtime 通过通用接口读取：`ConsoleIo`、`HostMemory`、`MetricsSource`、
  `TimingModel`、`BootLimit`、`IrqSink`、`StreamControl`、`shared_handle`、
  `ProfileHook`（组件 summary/报告 hook，经 `Unit::profile_hook` 暴露）。
- quick preset 的参考 DTB 是机器配置的一部分（provider `boot_dtb()`
  返回内嵌字节）；仅在 CPU/内存/SMP 覆盖时由 `DtbBuilder` 按 manifest
  重新生成。provider 以 `prepares_dtb()`/`validate_quick_boot()` 表达
  quick DTB/资产要求；x86 payload 的 bzImage 分类与 memory/vcpus/flat
  默认值归 x86 provider，CLI 不直接依赖 `rhetsim-cpu-x86`。
- 旧 `ProfileDesc.handler` 字段已删除；旧的 `--k230-*` 请求参数只作为
  canonical generic 参数的 CLI alias 保留。
- 4d（rhetsim `f67ba81`）：`ProfileDesc.perf` 改为按 hook/composer key
  的 labels map；KPU/AI2D 功能/性能模型自行输出 summary 与 stage 报告，
  pipeline 组合报告由 `rhetsim-builtin` composer 实现（见
  [[declarative-convergence]]）。

## Manifest 流动

- `MachineDef` 的 `profile`/`profile_file` 解析并校验 `profile.toml` 的
  `name` 与选择器一致；`ProfileDesc` 嵌入 flat `Manifest` 和
  `ExpandedManifest`，`--flatten`/`--print-expanded` 自包含。
- 无 profile 的 manifest → `generic` 默认行为。

## 运行时 seam

- `Profile`：`name`、`aux_uart_id()`、`hooks(parsed)` 只解释
  `ProfileDesc` 数据。
- `BootHooks`：`begin_boot`、`frame_limit`、`before_exec`、`after_uart`
  （AI_DONE latch）、`finish`（汇总与 perf 报告）、
  `completed_without_init`。`finish` 只遍历通用 `ProfileDevice`（组件
  `ProfileHook`）并调用 hook 自己的 summary/`write_report`；组合报告交给
  `ProfileComposer`。默认前缀/label 来自 profile name，markers/labels 可由
  `profile.toml`（`[perf]` key→label）或 canonical CLI 参数覆盖。
- 设备模型仍是 `components/` 的通用组件，由 manifest unit kind + config
  选择和配置；profile 不拥有设备。

## 验证

- `cargo test -p rhetsim-tests --test manifest-profile --test cli-cli_ux --test manifest-topology`
- `cargo test -p rhetsim-control --lib`
- `./run.sh build canmv-k230` 后 `bin/platform.toml` 含 `[profile]` 且无
  `handler` 字段
- quick `-machine canmv-k230` 与 manifest `canmv-k230` 使用同一参考
  配置/DTB，应能到达 Linux init。

相关：[[em-1-k230-domains]]、[[k230-reference]]、
[[architecture-work-plan]]。
