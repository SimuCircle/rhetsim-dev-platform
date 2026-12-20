---
name: d4-closeout
description: D4 收口（2026-12-20）：锁策略门禁、CLI/test 行为、文档与依赖门禁漂移、模型语义漂移及源码卫生
metadata:
  type: project
---

# D4 收口：锁策略、CLI/文档与模型语义/源码卫生（2026-12-20）

**范围：** 按 `post-review-work-plan-2026-12-18b.md` 的阶段 D4，清理
12-18 两轮评审的 P2 项：锁 poisoning 策略与门禁正则、CLI/test/skip/工具
行为、文档漂移与依赖门禁盲区、模型语义漂移，以及 `too_many_arguments`/
`SAFETY`/unsafe 源码卫生。D4 分为四个小批次，均在 `cpu-component-closeout`
任务分支提交并快进本地 `dev`，最终 pin 到 dev-platform。

## 提交序列

| 批次 | 仓库 | Commit | 内容 |
|---|---|---|---|
| D4-1 | rhetsim | `7cf64c39` | DPU/CLI 改用 poison-recovery 锁 helpers |
| D4-1 | dev-platform | `7e3d298` | `check_5a_invariants.py` 扩展锁策略扫描与 self-test |
| D4-2 | rhetsim | `23ccb1eb` | quantum、evidence、conformance、skip、日志、工具退出码修复 |
| D4-3 | rhetsim | `c2bd8bbf` | 文档漂移清理；layer/component 依赖门禁补盲 |
| D4-3 | dev-platform | `d23d3c4` | CLI 命名/发布/测试脚本文档对齐；`sim.sh` 强制 gate 脚本 |
| D4-4 | rhetsim | `f2a7a566` | 模型语义漂移修复 + 参数分组/SAFETY 卫生 |
| pin | dev-platform | `5862d3e` | `env/versions.toml` pin rhetsim `f2a7a566` 并更新 status 快照 |

最终 pin：rhetsim `f2a7a566ac30c991b0cbcd9e30d6877dee366bfb`；
rhetsim `dev` 与任务分支均位于该提交，平台 `main` 已同步 pin 提交。

## D4-1：锁策略与门禁

- `components/accel/rhetsim-accel-dpu/src/lib.rs` 与
  `entry/rhetsim-cli/src/lib.rs` 的 11 处生产锁使用改为
  `lock_or_recover`/`read_or_recover` 等统一恢复助手。
- `check_5a_invariants.py` 新增锁调用识别，覆盖 `if let Ok(lock())`、
  `let Ok(...) else`、`match lock()`、`.map_or(...)`、`try_lock()` 及嵌套
  `wait_timeout(...)`；self-test 注入对应负例并验证 `*_or_recover` 等合法
  写法通过。

## D4-2：CLI / test / 工具行为

- `--quantum 0` 与 scenario `quantum_ns = 0` 明确拒绝；scheduler 防御性
  钳到至少 1ns。
- evidence 只信任 canonical `artifacts` 的 `bytes`/`sha256`，忽略
  `observed.artifacts` 覆盖；`validate`/`evidence` 子命令拒绝 inspection
  flags。
- conformance 清理陈旧 `*-conformance.json`，空报告失败，UTF-8 安全截断
  tail。
- quick mode 检测支持前置全局选项但不会把 manifest + `--max-reboots`
  误判为 quick；logging 支持 `--flag=value` 内联取值。
- `tests/support` 统一布尔环境变量解析、`RHETSIM_SKIP_REPORT` 写入失败
  直接失败，缺失 boot/ISA 资产走 `support::skip`；KVM required 模式保持
  显式失败。
- `rhetsim-dbg` 返回 `ExitCode`（无参/help 为 0 的用法提示，未知参数非 0）；
  `rhetsim-kpu-vm-run` 加载/转储错误改为 stderr + 失败退出码。

## D4-3：文档漂移与依赖门禁盲区

- rhetsim 文档统一 `rhetsim` 单二进制命名，移除已删除兼容别名；修正
  manifest fidelity 映射、conformance 自动覆盖范围、`run_dir` evidence
  及层文档描述。
- `check-layer-deps.sh` 将 `tools/` 加入 foundation/simulator 禁止依赖层，
  并补负例；`check-component-deps.sh` 将 `build-dependencies` 按普通依赖
  检查并补负例。
- dev-platform 同步 CLI 命名与发布链脚本，移除重复检查/复制；`sim.sh`
  对缺失或不可执行的 gate 脚本直接失败，不再静默跳过。

## D4-4：模型语义与源码卫生

模型语义：

- **KPU functional**：新增 `failed_jobs` 计数；暴露完整 `KPU_METRICS`
  20 项指标，`jobs`/`failed_jobs`/`kpu_steps`/`instructions` 与 perf 对齐。
- **AI2D**：`Outcome` 携带 `intr_mask`，functional 抑制中间 tile 完成中断；
  perf `fail_job` 保留在途及排队的合法 tile。
- **I2C-DW**：整字写及带读副作用寄存器不再经过 `read_register` 做 RMW，
  写 `IC_DATA_CMD` 不会弹出 RX FIFO。
- **GPGPU**：functional 事务不再携带模拟时长（`duration_ns`/`time_ns`/
  `last_duration_ns` 为 0），工作计数保持不变。
- **NPU**：IRQ 电平由 `irq_status & irq_enable != 0` 驱动，W1C、使能切换、
  复位和队列路径统一同步 `IrqOutput`。
- **DPU child classes**：补齐四个子类的 `caps`/`roles`/`models`。
- **Composite 端口**：`CompositePortDesc.window_base/window_size` 传播到
  boundary 两侧。

源码卫生：

- `#[allow(clippy::too_many_arguments)]` 本树实测 **45 → 18**（生产
  **41 → 15**，其余 3 处在测试辅助函数）；RISC-V JIT/FP/vector、ARM
  FP/JIT、timeline、DPU 构造等改为上下文结构体传参，移除多余 allow。
- 为 unsafe 块补充 `SAFETY` 说明（评审基线 46 处标记，收口后约 186 处）；
  DRAM bulk copy 改为 `ptr::copy` 以避免潜在重叠 UB。

## 验证

D4-4 最终状态（提交 `f2a7a566`）执行并通过：

- `cargo fmt --all -- --check`
- 修改 crate 与修改测试目标的定向 clippy `-D warnings`
- `cargo test --workspace --no-fail-fast`：1737 passed / 0 failed /
  2 ignored
- `check_5a_invariants.py`、`check_cpu_mod_invariants.py`、
  `check-layer-deps.sh`、`check-component-deps.sh`、
  `check-arch-contracts.py` 的 self-test 与正式检查
  （5A 扫描 400 个生产 Rust 文件；layer 22 checked / 70 packages；
  component 36 crates）
- `./run.sh status check`、`./run.sh test smoke`

D4-1 至 D4-3 各批次均执行了对应的 self-test、定向测试与格式/clippy
检查；最终 pin 提交更新了 status 快照并通过 `status check`。

## 限制与后续

- D4 收口时记录的剩余 `too_many_arguments` 多为 public API 或较大热点上下文；
  随后源码卫生后续已将其全部清零（清理时生产 16 处 + 测试 3 处），并完成
  `monitor.rs`、`validator/boundaries.rs`、`boot/platform/attach.rs`、
  `hooks.rs` 及 `boot_plan.rs` 的逻辑整理。热点文件继续按职责整理，
  不再以行数作为拆分标准。
- `rhetsim-tests` 全包 clippy 仍有既有、无关的 ARM MMU/GICv3 测试 lint；
  本轮只对修改 crate 与修改测试目标做 `-D warnings` 校验。
- 本轮未额外重跑长时系统级 `boot`/`x86-smoke`/K230 K4 门禁；D4-4 变更
  由 workspace 测试、定向语义单测与 smoke 覆盖。

## 相关

`d3-closeout.md`、`post-review-work-plan-2026-12-18b.md`、
`simulator-architecture-code-review-2026-12-18.md`、
`docs/status/coverage.md`。
