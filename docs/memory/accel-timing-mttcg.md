---
name: accel-timing-mttcg
description: 加速器一致性与时间/MTTCG 批次 6 收口（2026-12-21）：评审 §3.7/§3.5 KPU PDP、TimingKind、AI2D DMA 失败语义、NPU dma_port、typed config、外设小项、MTTCG fast 移除、exec 契约/backend_name、时钟权威统一与精确 slice 预算
metadata:
  type: project
---

# 加速器一致性与时间/MTTCG 收口（2026-12-21）

**范围：** [[review-2026-12-21-plan]] 批次 6（依据
`docs/reviews/2026-12-21-simulator-review.md` §3.5、§3.7）。实现分支
`accel-timing-mttcg`（基于 `dev` `ab9e60df`），rhetsim 两个提交：
`dc829c09`（加速器/外设一致性）与 `3c6c96fa`（时间/MTTCG）；本地 `dev`
已快进到 `3c6c96fa`，dev-platform pin 随本批次提交更新。

## 加速器 / 外设一致性（`dc829c09`）

- **KPU PDP 通道计数**（`components/accel/rhetsim-kpu-k230-model-api/src/analyze.rs`）：
  PDP 的 `oh/ow/kh/kw` 循环外层补 `oc in 0..c`，mode 2 的 `pdp_elements`
  与 mode 0 的 `macs` 都按通道数缩放；新增 2 通道回归测试。
- **TimingKind 与 fidelity 对齐**（KPU/AI2D perf provider）：
  `Functional → Untimed`、`Analytical | Loose → Loose`、
  `Approximate | CycleAccurate → CycleAccurate`，provider 测试与
  `docs/design/timing-qos.md` 同步。
- **AI2D DMA 失败语义**：`MemBus::validate_bytes` 增加只校验不访问目标的
  DMA 范围/权限检查；`rhetsim-ai2d-k230-model-api` 新增 `validate_dma`，
  perf `start_job` 在校验失败时走 `fail_job`（`failed_jobs`、
  `intr_num=INTR_EXCEPTION`、置 IRQ，保留后续队列），与功能模型一致。
- **NPU `dma_port` fail-closed**（`components/accel/rhetsim-npu-selfdef/src/device.rs`）：
  `realize` 时若声明了 `dma_port` 但上下文没有 DMA ports boundary，返回
  `InvalidConfig`，不再回退 `DmaClient::Local` 绕过边界/IOMMU。
- **类型化配置 + ModelDesc**：media（`CsiConfig`/`IspConfig`/`VseConfig`/
  `DsiConfig`）、misc K230（`GpioConfig`/`SysctlConfig`/`K230RegsConfig`）、
  mailbox、rng、sifive-test、I2C（`I2cConfig`/设备列表校验）改为
  `serde(deny_unknown_fields)` typed config；补齐 Functional `ModelDesc`。
- **小项修复**：ISP 寄存器读回最后写入值；UART IIR 读清 THRE、THR 写入重新
  置位；I2C 控制器 disabled 时忽略 `IC_DATA_CMD`；GPGPU 未知 accel opcode
  返回 `NotSupported`；timer template reset 恢复配置的 PERIOD；移除
  `rhetsim-dbg` stub 及其 workspace 成员、测试和活跃文档引用。

## 时间模型 / MTTCG（`3c6c96fa`）

- **移除虚假 MTTCG fast 模式**：`MttcgMode` 只剩 `Safe`，
  `effective_mode` 恒为 `Safe`；CLI `--mttcg-mode fast` 显式报错并提示
  已移除，help/日志/boot 根 attach 去掉 raw-DRAM fast 分支与宣称；
  `dev-platform` 的 workflows/scripts/测试文档同步为 `safe`。
- **执行后端契约**：`ExecutionBackend::exec(budget)` 文档对齐实现——
  解释器/JIT CPU 以一条退休指令为一步、1 step = 1 simulated ns 伪时间
  （`CPU-QUANTUM-Q1`），KVM host-driven backend 以 host ns 解释预算；
  RISC-V `backend_name` 反映 profile 与 JIT（`rv64-virt/u74/c908/c908v/
  rv64ima` × `-jit/-interp`），ARM 反映 `aarch64-jit/-interp`。
- **时钟权威统一**：realizer 向所有域（含声明 per-domain clock 的域与
  hotplug 子域）注入同一个 scheduler `Clock`，domain 的 ratio/frequency
  仅保留元数据；boot hooks 的 `TimingCoordinator` / `exit_time` / timeline
  改用 `SimClock`，删除 `clint_ticks_to_ns` 与 `timeline_base_ns`；
  free-running slice 每轮以 guest timer tick 轴同步 `SimClock`，无 guest
  timer 推进的暂挂 slice 按 quantum 兜底以避免 run-time 停滞；显式
  `--run-time` 的 free-running slice 指令预算按 timebase 换算。
- **精确聚合 slice 预算**（`simulator/rhetsim-runtime/src/mttcg.rs`）：
  `SliceBudget` 以 `remaining` + `in_flight` 预留/提交机制精确限制多 hart
  聚合指令数，`Reservation` 在 unwind 时自动归还；零指令进展的 hart
  （如 ARM spin-table 等待）归还预算并按唤醒节奏 park，避免占用预算、
  空转或让兄弟 hart 误判 slice 结束。新增 slice 预算上限单元测试。

## 测试与文档

- 新增/更新覆盖：KPU PDP 通道、KPU/AI2D fidelity→TimingKind、AI2D DMA
  失败、NPU dma_port fail-closed、media/I2C/mailbox/rng/sifive-test/misc
  typed config、ISP 读回、UART THRE、I2C disabled、GPGPU 未知 opcode、
  timer template reset、MTTCG Safe 模式、RISC-V/ARM backend_name、
  scheduler 与 domain/hotplug 共享时钟、free-running 时钟同步与预算、
  batch run-time/slot evidence。
- 文档同步：`docs/design/cpu.md`、`docs/design/timing-qos.md`、
  `docs/design/x86-kvm.md`、`README.md`、`README.zh-CN.md`、
  `docs/design/cli-ux.md`、`docs/architecture/layering.md`。
- `dev-platform`：workflows/scripts/`docs/ops/testing.md` 统一 safe；
  `docs/memory/dev-platform-architecture.md` 更新调试能力口径。

## 验证

- `cargo fmt --all -- --check`（含 `templates/timer`）：通过；
- 受改 crate（含 `rhetsim-tests`）与 template
  `cargo clippy --all-targets --no-deps -- -D warnings`：通过；
- `cargo test --workspace --no-fail-fast`：**2007 passed / 0 failed / 2 ignored**；
  skip report 仅 6 条允许项；
- 静态门禁：`check-arch-contracts.py`、`check-component-deps.sh`、
  `check-layer-deps.sh`、`check-doc-crates.py`、`check-skip-report.py`
  self-test 与 allowlist 校验通过；
- `templates/timer`：`cargo test` 3 passed；
- `./run.sh test isa riscv-virt`：171 p-tests 通过（无 skip）；
- `PATH=$HOME/.local/opt/dtc-1.6.1/usr/bin:$PATH ./run.sh test difftest riscv-virt`：
  168/171 通过，3 项 profile 排除保持不变；
- dev-platform `check_5a_invariants.py`、`check_cpu_mod_invariants.py`、
  `./run.sh verify-lock`、`./run.sh status check`、`./run.sh test smoke`：通过。

## 边界 / 后续

- MTTCG fast/direct-DRAM 路径已完全移除；当前只支持 locked-bus safe 路径，
  若未来要恢复 direct-DRAM 快路，需要真实实现、并发内存模型与证据。
- free-running 时间仍是 work-driven 伪时间（按退休指令驱动 guest timer，
  div/aggregate 两种换算），不做宿主实时节拍。
- 2026-12-21 评审的 6 个批次至此全部收口；系统化鲁棒性
  fuzz/故障注入可作为后续独立任务。

相关：[[review-2026-12-21-plan]]、[[device-iommu-irq]]、[[skip-as-pass]]、
[[control-regress]]、[[cpu-compliance-2]]、[[guest-harden-2]]。
