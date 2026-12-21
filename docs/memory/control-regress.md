---
name: control-regress
description: CONTROL-REGRESS 批次 3 收口（2026-12-21）：评审 §3.4 控制面/证据/CLI 生产路径回归修复（hotplug 单步进、SlotEndpoint 校验、graceful poweroff、IP replay/batch evidence、RunDir 清理/observed 校验、batch run-time/steps/slots、SIGINT、QMP reset、seed/ip.toml）
metadata:
  type: project
---

# CONTROL-REGRESS 收口（2026-12-21）

**范围：** [[review-2026-12-21-plan]] 批次 3（依据
`docs/reviews/2026-12-21-simulator-review.md` §3.4 + HOTPLUG-H2 遗留）。
实现分支 `control-regress`（基于 `dev` `a084b5c5`），rhetsim 提交
`7e29f531`，本地 `dev` 已快进；dev-platform pin 随本批次提交更新。

## 实现内容

- **Session/batch hotplug 单一推进点**
  - `BootPlatformHooks::service_hotplug` 只提交定时 `--slot-action-at`，
    不再调用 `BuiltPlatform::hotplug_step`；Session tick 的
    `drain_hotplug_completions` 与 batch run loop 各自每 step 调用一次，
    消除双步进。
  - `BuiltPlatform` 记录 `hotplug_initial` 与 `hotplug_history`（跨 reboot
    合并）；`hotplug_step` 统一输出 completion 日志；batch evidence 经
    `Session::set_slot_evidence` 写入 `slots.initial/current/history`。
  - Session completion 继续进入 `SessionEvent`、canonical timeline 与
    `slots.history`（correlation `cmd-<id>`）。
- **SlotEndpoint capability 校验**
  - `UnitCaps` 新增 `SLOT_ENDPOINT`（`CapabilityTable::declared_caps` 在
    注册 `slot_endpoint` 时置位）。
  - `Validator` 在 flat/expanded slot template 与 domain template
    `pcie_function` 校验中要求 `SlotEndpoint`，拒绝非 endpoint 类；
    `HotplugEndpoint` fixture 实现真实 `SlotEndpoint` 并注册 capability。
- **生产 graceful shutdown**
  - `BootPlatformHooks::request_guest_poweroff` 接收 host poweroff 请求，
    latch `ExitKind::PowerOff` 并停止 root scope；monitor/QMP `shutdown` /
    `system_powerdown` 走 `request=poweroff` + `finish`/dump/evidence 路径，
    不再落入 `unsupported → force`。
- **Replay 保留 IP session；batch evidence 记录 IP**
  - 新增 `monitor::{prepare_ip_session, record_preloaded_ips,
    live_unit_kinds}`，统一 monitor / session replay / batch finalize 的
    `Session::with_builtins_and_ip` 与 startup `ip.loaded` 事件/证据。
  - `ReplayEvidence` 解析 `replay.max_reboots`；replay 准备、
    `RunOptions.max_reboots` 与 `replay_batch_run` 使用记录的 max_reboots。
  - 修复 replay 解析含空格控制命令名（`ip list`/`slot plug`/
    `component add`）：`control.command` detail 按字段分隔解析。
- **RunDir 复用与 observed artifact 完整性**
  - 新增 `RunDir::prepare`：清理旧 `evidence.json`/`timeline.jsonl`/
    `metrics.json`/`checker.json`/`report.md`/`.tmp`/`logs/`/legacy 目录，
    保留未知用户文件；`Session::set_run_dir` 使用它。
  - `ReplayEvidence::load` 要求 `observed` section 存在；校验每个 observed
    artifact 文件存在与 hash，并拒绝 `logs/` 下未登记文件（可检测被删或
    被剥离 observed 的 bundle）。
- **Batch free-running `--run-time`、真实 steps/IP/slot history**
  - `unbounded_free_running = session_mode || monitor_time_limit.is_some()`；
    execute free-running loop 在 `free_running_max_steps == Some(u64::MAX)`
    或存在 deterministic 单元时按 `run_time_ns` 限时，末片按剩余预算推进。
  - `ExecuteReport.steps` 记录 slices/quanta 总数；batch evidence 使用
    `preparation.steps_total().max(report.steps)`，并记录 IP 与 slot evidence。
- **SIGINT/SIGTERM 优雅收尾**
  - 新增 `rhetsim_cli::signals`：async-signal-safe latch SIGINT/SIGTERM；
    monitor loop 消费信号后执行 `Session::shutdown`（含 finish/evidence），
    随后正常退出。
- **QMP `system_reset` 明确拒绝**
  - 从 `query-commands` 移除并返回 `CommandNotFound`，不再广播伪 `RESET`。
- **CLI/IP 严格校验**
  - `--seed` 统一经 `num_checked`/`opt_num_checked`，非法输入 usage exit 2；
    `run_document`、monitor、timeline、replay 全部覆盖。
  - `ip.toml`（`IpManifest`/`IpClassSpec`/`IpLibrarySpec`）加
    `deny_unknown_fields`。

## 新增/更新测试

- `tests/cli/slots.rs`：`slot_controller_advances_once_per_session_step`
  （pending quiesce 4 步 timeout 精确在 command step + 3，验证单步进）；
  slot/component 命令与 completion 证据经 replay 校验匹配。
- `tests/manifest/slots.rs`：非 endpoint（UART）slot template 被
  `SlotEndpoint capability` 校验拒绝。
- `tests/cli/domains/boot.rs`：
  `batch_free_running_boot_honours_explicit_run_time`（`--batch --run-time
  1000` 停在第 1 slice/预算）、`session_shutdown_uses_graceful_host_poweroff`
  （monitor shutdown 无 unsupported/timeout 并记录 `boot.poweroff`）、
  `batch_slot_actions_record_history_and_steps_in_evidence`（batch slot
  history + steps）。
- `tests/cli/ip.rs`：`replay_preserves_ip_session_commands_and_evidence`
  （`ip list/load/unload` replay 匹配）、
  `batch_evidence_records_preloaded_ip_and_replays`（batch `ips` + startup
  `ip.loaded` + replay）。
- `tests/cli/monitor.rs`：SIGINT/SIGTERM 优雅收尾并写完整 evidence。
- `tests/cli/qmp.rs`：`system_reset` 返回 `CommandNotFound` 且不广播 RESET。
- `tests/cli/run.rs`：`--seed abc` usage 错误。
- `tests/ip/package.rs`：`ip.toml` 未知字段拒绝。
- `tests/unit/rhetsim-control/run_dir/tests.rs`：`prepare` 清理旧 bundle
  输出/logs 且保留无关文件。
- `tests/unit/rhetsim-control/session/evidence.rs`：删除 observed log 后
  `ReplayEvidence::load` 报错。
- `tests/unit/rhetsim-control/replay/tests.rs`：含空格命令名解析。

## 验证

- `cargo fmt --all -- --check`：通过；
- 受改 crate `cargo clippy --all-targets --no-deps -- -D warnings`
  （`rhetsim-core`、`rhetsim-manifest`、`rhetsim-control`、`rhetsim-ip`、
  `rhetsim-misc-hotplug-endpoint`、`rhetsim-cli`、`rhetsim-tests`）：通过；
- `cargo test --workspace --no-fail-fast`：通过（1938 passed / 0 failed /
  2 ignored，417 个测试目标）；
- 静态门禁：`check-arch-contracts.py`、`check-component-deps.sh`、
  `check-layer-deps.sh`、`check-doc-crates.py`、dev-platform
  `check_5a_invariants.py`、`check_cpu_mod_invariants.py`：通过。

## 边界 / 后续

- 未 push；rhetsim 任务分支与本地 `dev` 已包含 `7e29f531`，dev-platform
  pin 随本批次提交更新。
- 批次 3 只覆盖评审 §3.4 计划项；§3.4 小项中 manifest digest 纳入
  kernel/initrd/磁盘内容、monitor accept/reader 线程 join、插件 class 表
  stride 上界检查未在批次 3 计划内，留待后续批次/决策。
- `BootPlatformHooks::request_guest_poweroff` 在确定性 boot 平台以 latch
  `ExitKind::PowerOff` 实现 host 发起 graceful 收尾（当前架构无 x86 ACPI
  power button/guest 侧 powerdown 设备）。

相关：[[review-2026-12-21-plan]]、[[control-close]]、[[hotplug-h2]]、
[[guest-harden-2]]、[[cpu-compliance-2]]。
