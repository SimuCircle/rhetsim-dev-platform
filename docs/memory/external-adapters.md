---
name: external-adapters
description: "外部模拟器适配器 EXT-1–EXT-3 收口（2026-12-24/25）：rhetsim-external RHEX 协议/传输/握手、窗口/IRQ 数据面、时间同步/evidence、conformance 套件、CLI boot 同步钩子与 external-adapters 门禁"
metadata:
  type: project
---

# 外部模拟器适配器 EXT-1–EXT-3 收口（2026-12-24/25）

**范围：** 按 `rhetsim:docs/design/external-adapters.md`（`rhetsim` `dev` `192fc3b1`）与 §16 推荐默认值完成 EXT-1–EXT-3：
`ExternalDomain` 进程传输、RHEX 协议与握手、窗口/IRQ 数据面、时间同步、
生命周期/故障、checker/metrics/timeline/evidence、适配器协议一致性套件与
CLI boot 同步钩子。CXL/coherency 按既定决定仅保留规格、不实现；真实
QEMU/SystemC/RTL bridge 实现按规格留在外部仓/后续。

**当前 pin：** `rhetsim` `dev` = `1b8b7c534b86dfee00b53344b4d8d0c81067f215`。
任务分支：`external-adapters-protocol`（EXT-1）、
`external-adapters-data-plane`（EXT-2）、`external-adapters-conformance`
（EXT-3）；每阶段均已快进本地 `dev`。

## 落地提交

### rhetsim（`dev`）

- `90a1ff06` `feat(external): implement EXT-1 adapter protocol and handshake`
  - 新增 `simulator/rhetsim-external` crate：16 字节大端 `RHEX` 帧头与严格
    校验、strict JSON message schema、小写十六进制数据、事件/上限校验、
    `unix:<path>`/`stdio`/`inproc` transport（直接 exec 子进程监督、
    `timeout_ms`、shutdown 宽限与 kill/reap、Drop 清理）、`ExternalClient`
    `hello`/`quiesce`/`reset`/`shutdown` 生命周期与 `test_double`。
  - `rhetsim-core` 增加 `TargetOff`/`ProtocolError`；manifest 增加
    `ExternalDomainDesc.command/timeout_ms/irqs`、动态 capability 推导与
    EXT-1 fail-closed 校验；realizer `ExternalDomainBoundary` 接入
    `arm` transport/握手与故障清理；CLI listing/JSON 展示 adapter/endpoint
    scheme/command/protocol/windows/irqs。
  - dev-platform：`0efe11a` 注册 `./run.sh test external-adapters`；
    `1f53a94` 记录 EXT-1 状态并 pin `90a1ff06`。
- `030e795e` `feat(external): implement EXT-2 window data plane, IRQ and time sync`
  - 数据面：side-A 窗口 `ExternalWindowView`（`MemTarget`）注册到 side A
    MemBus（strict overlap）；读写/分块读/两阶段分块写（begin/chunk/
    commit/abort，失败/中止/断连无部分写）/原子（swap/add/xor/and/or/
    min/max/minu/maxu/cas）；窗口越界/status 错误映射（`AddressNotMapped`/
    `PermissionDenied`/`TargetOff`/`InvalidState`/`NotSupported`/
    `ProtocolError`/`Internal`）。
  - side-B 窗口校验 realize 时本地 MemBus 覆盖；外部 `local_mem` 事件经
    side A MemBus 应用并通过下一次请求 `event_results` 回传；`external.irqs`
    level raise/lower 幂等、edge pulse、kind/未知 irq fail-closed；reset/
    quiesce 去断言 level latch；side A 电源 Off/Suspended 丢弃事件并回传
    `target_off`、记录 checker/metrics。
  - 时间/生命周期：`next_event_ns` 未来约束与跨响应事件单调校验；
    `Platform::sync_boundaries`/`next_boundary_event_ns`/`boundary_sync_handles`；
    control `SchedulerRuntime::step` 与 `execute` 执行循环同步 boundary 并按
    `next_event_ns` 限制推进；fault 状态稳定不自动重连。
  - 证据：boundary metrics 接入 `MetricsBundle`；`evidence.json` 增加
    `boundaries` 段（adapter/endpoint scheme/name/version/protocol/epoch/
    windows/irqs/metrics/fault）；canonical timeline 记录 arm/quiesce/
    reset/shutdown/fault/checker/IRQ/local_mem，窗口访问记 observed。
  - 新增 `tests/fixtures/manifests/external-domain/manifest.toml`（side-A/
    side-B 窗口 + PLIC IRQ + test_double）；test_double 支持稀疏内存窗口、
    事件/状态错误/断连注入与观察器。
  - dev-platform：`fcc4f47` external-adapters 门禁校验/检查新 fixture；
    `c8fef60` 记录 EXT-2 状态并 pin `030e795e`。
- `1b8b7c53` `feat(external): add adapter conformance suite and boot sync hooks`
  - `rhetsim-external::conformance` 公开 `run_conformance`（10 项检查：
    handshake/request_id 回显/不支持版本/未知字段/坏帧/内存往返/原子/
    两阶段写无部分写/sync+event_results/生命周期）；mock 适配器
    `tests/fixtures/mock_adapter.py` 支持 stdio 与 Unix socket，覆盖
    test_double、rtl(stdio)、systemc(unix) 进程 profile；故障注入
    test_double 负向用例确认套件可检出失败。
  - CLI boot 同步：`rhetsim_control::BoundarySyncPoller`（同时间去重、汇总
    `next_event_ns`）与 `SerializedTimingPoller::with_boundary_sync` 在同一
    poll 锁内同步 boundary；`entry/rhetsim-cli/src/boot/platform/attach/root.rs`
    的 `device_poll_fn`/`device_next_fn` 与 `hooks.rs::after_quantum` 接入
    boundary sync 与 deadline；`unit_*_metric` helper 下沉到
    `rhetsim_control::metrics`，CLI 行数/ boot 行数保持预算内
    （13112/13126、3759/3773）。
  - dev-platform：`196a482` 扩展 external-adapters 门禁加入 conformance 与
    boundary sync poller 测试；`454b7b3` 记录 EXT-3 完成并 pin `1b8b7c53`。

## 验证与证据

- `./run.sh test external-adapters`：通过（fmt、changed crates clippy
  `-D warnings`、`rhetsim-external` 单测/数据面/mock 进程/conformance 套件、
  manifest/realizer/CLI interop、free_running boundary sync poller、CLI
  validate/inspect test_double 与 `external-domain` fixture）。
- `./run.sh test a7-external-boundaries`：通过（A7.3b 兼容回归）。
- `./run.sh test sim --instance riscv-virt`：通过（369 targets，2151 passed）。
- `cargo fmt --all -- --check`、changed crates clippy `-D warnings`、
  `scripts/check-layer-deps.sh`、`scripts/check-component-deps.sh`、
  `scripts/check-arch-contracts.py`、`scripts/check-doc-crates.py`：通过。
- `python3 scripts/lib/check_a6_coverage.py docs/status/coverage.md`：通过。
- 关键边界验证：两阶段写 commit 失败/中止无部分数据；连接故障、未知 irq/
  kind 错配、side-B 覆盖不足 fail-closed；电源 Off 事件丢弃与 `target_off`；
  reset/quiesce 去断言与重新握手 epoch 递增；Deterministic timeline 两次
  运行一致；多实例 adapter 状态隔离；conformance 套件检出故障 test_double。

## 已知限制与非目标

- 真实 QEMU/SystemC/RTL bridge 进程实现不在本仓库：仓内固化统一线上协议、
  `test_double` 参考实现、mock 进程与 conformance 套件；bridge 可按规格在
  外部仓/后续实现并以同一套件验收。
- 仅支持 `sync = "synchronous"` 与外部→本地 `irqs`；本地→外部通知走窗口
  MMIO doorbell；异步 `Event`/`Handshake`、周期精确同步、共享内存零拷贝与
  外部域热插拔不在 v1 范围。
- CXL/coherency 数据面仅规格、不实现；chiplet die-to-die 协议未实现。
- 状态/pin 与覆盖矩阵统一由 `docs/status/status.json` 与
  `docs/status/coverage.md` 维护；外部适配器规格见
  `rhetsim:docs/design/external-adapters.md`。

相关：[[a7-external-boundaries]]、[[current-plan]]、
[[scenario-sdk-publish-followup]]。
