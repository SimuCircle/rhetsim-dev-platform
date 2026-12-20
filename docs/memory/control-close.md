---
name: control-close
description: CONTROL-CLOSE 收口（2026-12-20）：session boot 收尾与 graceful shutdown、批处理 evidence bundle、replay 上主 CLI 并记录命令参数、canonical artifact 边界与 artifact 校验、SimClock 单一时间权威
metadata:
  type: project
---

# CONTROL-CLOSE 收口：控制面、批处理证据与 replay（2026-12-20）

**范围：** 2026-12-20 模拟器评审 simulator-closeout track 第 10 项
（§5.6 C1/C2/M1/M2/M5，依据评审问题 8）。

## 实施

- **Session 生命周期与 graceful shutdown**：
  - `SessionRuntime` 新增 `finish`、`take_exit_request`、
    `request_guest_poweroff`；`Session::run/stop/shutdown` 返回
    `Result<(), String>`，不再吞掉 runtime start/stop/finish 错误；启动失败
    保持原状态并记录 `session.error`。
  - `shutdown` 在 Running 时先请求 guest poweroff，在确定性
    `SHUTDOWN_TIMEOUT_STEPS = 100` 个 step 内等待 guest
    `PowerOff`/`Failure`；超时记录 `mode=force reason=timeout` 后 force
    stop；无 host 发起路径时记录 unsupported 并 force；Stopped 跳过 guest
    poweroff；shutdown 幂等并记录 `session.state=shutting_down`、
    `session.shutdown`、`session.guest_exit` 事件。
  - guest Failure 设置 exit_code=1；checker Fail violation 同样失败；
    `finish` 在释放 runtime 前调用并传播错误。
- **session 模式 boot 收尾**：
  - monitor runner 在写 evidence 前调用 `RunPreparation::finish`，记录
    `boot.exit`、执行 dump 与 verdict；guest PowerOff/Failure 自动结束会话
    （PowerOff 成功销毁、Failure 非零退出且证据 `exit_status=failed`）；生命周期
    命令错误使会话失败而非继续空转；`Session::set_auto_finalize_evidence(false)`
    让前端先完成 boot finish 再 finalize。
  - replay driver 同步调用 boot finish，保证 canonical timeline 与
    baseline 一致（含 boot.exit 与 shutdown 事件）。
- **批处理 evidence bundle**：
  - batch 运行同样产出完整 evidence bundle（默认
    `./rhetsim-runs/<name>-<pid>/`，`--run-dir` 可覆盖），通过 Session
    复用 timeline/metrics/checker/report 写出；运行失败写 partial bundle
    （`complete=false`、`replayable=false`）；checker fail 使 batch 失败并
    写失败证据；`replay.run_time_ns` 记录请求预算；batch 证据带
    `session.mode=mode=batch` 标记，replay 可对 deterministic batch 走同一
    batch 执行路径重跑并比对。
  - `BuiltPlatform::has_free_running` 在 build/attach 时锁存，避免
    free-running scope 被 scheduler 消耗后 batch evidence 误标
    `replayable=true`。
- **canonical digest/artifact 边界收紧**：
  - canonical `artifacts` 固定为 `timeline.jsonl`、`metrics.json`、
    `checker.json` 与生成的 `report.md`；`logs/` 下文件只进入
    `observed.artifacts`（记录原始 bytes/SHA-256）；run dir 中其它任意文件
    不进入 bundle。
  - `ReplayEvidence::load` 校验 artifact 相对路径（拒绝逃逸）、canonical
    artifact 的 bytes/SHA-256（含 timeline/metrics 的 canonical 投影与 raw
    observed 记录）以及 observed artifact 原始 hash；`evidence show` 复用
    该校验。
- **replay 上主 CLI 与命令参数**：
  - 新增共享 replay driver `entry/rhetsim-cli/src/replay.rs`；主 CLI 增加
    `--replay <evidence.json>`（`rhetsim run <source> --replay ...` 或
    manifest 模式），`rhetsim-test` 复用同一 driver 仅保留报告/打印包装。
  - Session 在 `control.command` timeline detail 和 evidence `commands` 中
    记录命令参数（canonical JSON 百分号编码）；`ReplayCommand` 携带
    `args`，replay 提交真实 JSON 参数而非 `Null`；旧事件缺省 `null` 兼容。
  - 支持 partial/non-replayable skip（exit 3）、input mismatch、首个
    canonical event 分歧 diff 与 batch evidence replay。
- **时间模型单一权威**：
  - `rhetsim_runtime::SimClock` 包装共享的 `rhetsim_kit::Clock`；
    `Scheduler` 以 `SimClock` 取代私有 `now_ns` 字段，新增
    `Scheduler::with_clock/clock`，quantum/event-driven 时间推进统一经
    `SimClock`。
  - `build_platform` 创建共享 `Clock` 注入 Realizer/组件构建上下文并存入
    `BuiltPlatform.clock`；`execute` 与 `SchedulerRuntime` 用同一 clock
    构造 Scheduler，组件 `ctx.clock()` 与 scheduler 看到同一时间轴；
    `Clock::set_now_ns` 支持恢复/设置时间。
  - 删除空壳 `unit_thread.rs`/`vm_exit.rs` 并更新 README；MTTCG guest timer
    ticks 保留为 guest 定时器域，host 可见时间以 `SimClock` 为准。
- **文档**：更新 `docs/design/control-plane.md`、`docs/design/evidence.md`、
  `docs/design/cli-ux.md`、`docs/design/simulator-control-flow.md`。

## 测试与验证

- 新增/更新测试：
  - `tests/unit/rhetsim-control/session/lifecycle.rs`：start/stop/finish
    错误传播、graceful poweroff 等待、100-step 超时 force、无 host poweroff
    路径 force、guest Failure exit code、shutdown 幂等。
  - `tests/cli/monitor.rs`、`tests/cli/domains/boot.rs`：session guest
    poweroff/failure 自动收尾、boot.exit 记录、失败证据；x86 quick 与
    boot-services 两条路径。
  - `tests/unit/rhetsim-control/session/evidence.rs`、`replay/tests.rs`：
    canonical artifact 边界（logs observed、未知文件排除）、命令参数编码/
    记录、artifact 篡改拒绝。
  - `tests/cli/run.rs`、`tests/cli/domains/boot.rs`：batch evidence bundle
    （`--run-dir` 与默认目录）、evidence show、deterministic batch replay、
    free-running batch `replayable=false` skip。
  - `tests/cli/test_driver.rs`、`tests/cli/test.rs`、`tests/cli/subcommands.rs`：
    主 CLI `--replay`、shared option metadata、artifact 校验。
  - `tests/runtime/timing_sync.rs`：scheduler 与组件共享 `SimClock`。
- 验证门禁：`cargo fmt --all -- --check`、`cargo test --workspace
  --no-fail-fast`（417 result ok）、改动 crates 与测试 targets clippy
  `-D warnings`、component/layer/arch/doc 脚本、dev-platform 5A invariants、
  `./run.sh verify-lock`、`./run.sh status check` 全部通过。

## 提交

- rhetsim `control-close` / `dev`：`58d5cdcf` `feat(control): close session
  lifecycle, batch evidence, CLI replay and SimClock`；`main` 合并 `dev`
  (`3fc159aa`)。
