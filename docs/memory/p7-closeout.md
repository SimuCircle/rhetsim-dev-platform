---
name: p7-closeout
description: "P7 收口：JIT/SMP 性能与基准（MTTCG/TB cache/MemBus/解释器取指恢复、stdin 修复、验证与 pin）"
metadata:
  type: project
---

# P7 收口：JIT/SMP 性能与基准（2026-12-23）

## 结论

P7 完成，平台阶段 P0–P8 全部收口。P7 原有 tiering、fast TLB、WFI
fast-forward、TB cache merge、MTTCG 与 4/8-hart 工作已完成；本轮收口完成
page-level invalidation 决策归档和 safe free-running/MTTCG 路径的吞吐恢复，
并修复基准过程中暴露的 stdin 读取 bug。

## 落地提交（`rhetsim` `dev`，当前 pin `08d907bd`）

- `851c07fa` `perf(tcg): evict cold TB entries before rebuilding cache`
  — 提高 bounded TB cache 上限到 32768/32768，满表时先驱逐 Cold 条目，
  只有 compiled 条目/函数真正到达上限才清空并重建 JIT module；避免
  `66b57853` 引入的启动阶段 TB cache 抖动。更新 `engine_cache` 测试和
  `rhetsim:docs/design/cpu.md`。
- `ad84e572` `perf(core): resolve MemBus mapping once per access`
  — `MemBus::read/write/atomic_*` 单次解析映射并完成 access/security
  校验，空 dynamic mapping 时跳过锁。
- `dd48bc83` `perf(riscv): fetch aligned 32-bit instruction in one bus read`
  — 对齐且页内取指合并为一次 32-bit bus read，失败时回退到原两半字路径，
  保持边界与 trap 语义。
- `483c1ccf` `fix(cli): read interactive stdin without buffering`
  — 修复 `poll(2)` 与缓冲 `stdin().lock()` 混用导致的 >64B/128B 突发输入
  截断；raw fd helper 放在 `rhetsim-control::stdin_raw`，CLI 只保留调用点，
  以通过 `entry/rhetsim-cli` 的生产行数门禁。
- `08d907bd` `fix(core): avoid too-many-arguments in MemBus validation`
  — 去掉 `MemBus::validate_mapping` 未使用的 `&self`，两处调用改为关联函数，
  保持行为不变；修复 `ad84e572` 在 workspace `clippy -D warnings` 下的
  `too_many_arguments` 回归。
- Page-level TB invalidation 按 2026-12-23 决策停止并归档实验引用；不重新
  引入 direct-memory raw path（`7a2c0180` 保持禁用，MTTCG 始终走 locked
  MemBus safe 路径）。

平台侧提交：`78ab4ca` 记录 P7 性能恢复，`d5b0240` 更新 pin 到
`dd48bc83` 并刷新 status 生成块；随后 `08d907bd` 修复 clippy 后 pin 更新到
`08d907bd` 并再次刷新状态文档。模拟器 `dev` 与平台 `main` 均已 push 到
origin。

## 验证与证据

- 验证构建（构建时 pin = `dd48bc83b43f649db28ec070dbb7be0967853ac5`；
  当前 pin = `08d907bd6919e8047fafa7f1dc145d4586825866`，`08d907bd`
  仅移除 `validate_mapping` 未使用的 `&self`，无行为变化）：
  - build `d193c78945e967da`：`commit=dd48bc83`、`simulator_pin=dd48bc83`、
    `patches=none`
- 完整测试：`./run.sh test sim --instance riscv-virt`（private
  `CARGO_TARGET_DIR`）通过，365 targets，**2112 passed，0 failed**；包括
  架构静态门禁（CLI 行数 ratchet）和 `engine_cache` 测试。
- `cargo clippy --workspace --all-targets -- -D warnings` 在 `08d907bd`
  上通过。
- 基准复测（最终 pin 对齐 build）：
  - 无间隔 2-hart pinned intbench（`--iterations 100000 --runs 2`）：
    boot `23985 ms`，wall `3047/3186 ms`（median `3116 ms`），loop
    `1946/2081 ms`（median `2013 ms`），两个 worker checksum 均为
    `7f1e6016b3e9c0d9`；
  - `bench --compute --runs 2`：`14091/14104 ms`，median `14097 ms`，
    `AWKDONE 29994`。
- 早先同窗口性能恢复测量：boot median `45.45 s → 12.83 s`（3.5x），
  compute median `13.47 s → 5.84 s`（2.3x）；后续宿主漂移使同窗口绝对值
  下降（boot ~21.8 s、compute ~14.1 s），但相对未打 patch 基线的收益保持。
- Patch 阶段/分支阶段回归还包括：boot JIT 与 `--no-jit`、boot-matrix
  custom/u74/c908、MTTCG boot matrix、4-hart MTTCG safe SMP、ISA
  171/171、difftest 168/171（3 个已知 profile 排除，61,842 retired
  instructions，JIT parity 检查）。

## 限制与后续

- 宿主性能漂移明显；任何 JIT/MTTCG 改动都需同窗口 A/B，不能跨窗口比较
  绝对时间。
- 2-hart compute 仍有 bimodal/轮次漂移（guest 迁移、每 hart 独立 JIT cache
  与 MTTCG slice 调度共同作用）；1-hart intbench 稳定在约 3–8% 波动。
  persistent-worker intbench 仍可作为后续降低基准启动噪声的改进。
- Page-level TB invalidation 不进入主线；保留实验分支仅作历史参考。
- 平台后续重点为收敛与深入：ecosystem external adapters / CXL coherency
  数据面；Scenario SDK publish 与 ARM-M6G/DPU-SAPPHIRE 保持 planned backlog。

相关：[[jit-perf-tuning]]、[[mttcg]]、[[jit-branches]]、[[p3-closeout]]、
[[p4-closeout]]。
