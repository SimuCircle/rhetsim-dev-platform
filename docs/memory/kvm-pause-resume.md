---
name: kvm-pause-resume
description: step 9 KVM pause/resume与小 slice 预算：ExecutionScope 单一权威、backend pause 契约、flat bounded host slice 与 10s 默认
metadata:
  type: project
---

# KVM pause/resume（声明式收敛第 9 步）

rhetsim `2e8f7f1`（基于 `24e9caa`），本地 dev 已快进并推送 `origin/dev`；
dev-platform pin 更新为 `2e8f7f1` 并随本批推送。目标是让 KVM（尤其 flat
payload）能在 scheduler step 边界安全冻结/恢复，并统一 scope 生命周期状态与
backend pause 契约。

## 已落地的契约与结构

- **单一 `ExecutionScope` 权威**：`rhetsim-component::scope::ExecutionScope`
  的 lifecycle state 改为 `Arc<Mutex<ExecutionScopeState>>`，clone 共享同一
  状态；新增 `ExecutionScopeState::is_executing`/`is_clocked`。Scheduler 删除
  私有 `BTreeMap<u32, ScopeRunState>`，改为持有 `Vec<ExecutionScope>` 句柄；
  新增 `Scheduler::add_execution_scope(ExecutionScope)`，`ScopeRunState` 保留为
  `ExecutionScopeState` 的类型别名。`SchedulerRuntime` 删除私有 `paused` bool，
  start/stop 直接按共享 ExecutionScope 状态做 start/pause/resume 转换；
  `execute()` 与 `SchedulerRuntime::new` 都从 Platform 克隆 scope 句柄注入
  scheduler。control `platform_boot` 的初始化/root start/teardown 改为只操作
  这一权威；power 路径通过 `sync_scope_power_transition`/`cold_boot_scope` 触发
  free-running lifecycle 的 power_off/cold_boot，`sync_domain_scope` 仅用于
  旧的独立 scheduler 句柄对齐。
- **backend pause 契约**：deterministic CPU（`RiscvCpu`/`ArmCpu` 与测试
  `MockCpu`）实现 `supports_pause()=true` + no-op `pause()`/`resume()`；
  Scheduler 在作用域 Running↔Paused 转换时对声明支持 pause 的 backend 调用
  pause/resume（不支持的旧 backend 仍按原样只跳过调度）。KVM backend
  `supports_pause()=true`，pause 时 `exec` 返回 0，resume 恢复，VM 状态保留。
  Session stop/run 通过 SchedulerRuntime scope 转换冻结/恢复，不销毁 VM。
- **flat payload 有界 host slice**：`KvmCpu` 新增 `DeadlineChecker`（condvar
  定时线程在 deadline 触发时用 SIGUSR1 中断阻塞的 `KVM_RUN`），flat 单 vCPU
  `exec(budget_ns)` 走 `run_one_inner(deadline, expired)`，超时只结束当前
  slice 并返回 `budget_ns`；`VcpuFd` 在成功/错误路径都 pop/push 回
  `self.vcpus`，Guest RIP/设备状态跨 slice 保持；累计 `exec_exits` 字段让
  `max_exits` 跨 slice 持久（reset_hart/boot_bzimage 清零，错误时也恢复 vCPU）。
  bzImage/SMP 保留原有 100 ms 最小 slice 累积路径。
- **默认时间预算**：CLI 对所有 KVM manifest（flat payload 与 bzImage）默认
  `run_time_ns = 10s`；Linux bzImage manifest quantum 仍为 100 ms，flat KVM
  quantum 保持 1 ms（宿主 slice 由 scheduler budget 约束）。抽出
  `default_time_budget` 并补测试；quick-mode 文档同步。
- 附带修复：step 8 引入 COM1 `console_io` 后，`--monitor-json` 初始 input
  mode 应为 Monitor（文本 monitor 仍默认 guest console，Ctrl-A c 切换）。

## 测试

- `ExecutionScope` clone 共享状态单测；`scoped_scheduling` 新增共享 scope
  单一权威与 deterministic CPU pause 测试；`kvm_smoke` 新增 flat bounded slice
  budget/pause 测试与跨 slice `max_exits` 持久测试。
- 验证：workspace check/fmt、workspace lib、deps gate 37 crates、变更 crate
  clippy `-D warnings`；manifest/CLI/runtime 集成（manifest-expanded/
  power_runtime/domains/scopes、runtime-dpu_child/boot_sequence/scoped_scheduling、
  cli-x86_kvm/domains/monitor/qmp）通过。

相关：[[declarative-convergence]]、[[x86-builtin-units]]、[[x86-kvm]]。
