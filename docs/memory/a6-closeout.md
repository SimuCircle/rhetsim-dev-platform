---
name: a6-closeout
description: A6 收口（2026-12-15）：evidence schema v1/sha256、timeline/metrics/checker、replay、domain tree、PMU/RAS/error injection test double；五个独立 gate + a6-closeout
metadata:
  type: project
---

# A6 收口：验证 / 可观测 / 证据门禁（2026-12-15）

**决策：** A6 按 **验证/可观测/证据默认能力 v1** 收口。每次控制面完整
Session 运行产出 schema v1 evidence bundle（SHA-256 canonical digest +
artifact hash）；timeline/metrics/checker 进入 bundle；确定性 replay 比较
canonical digest/timeline 并输出首个分歧；PMU/RAS/error injection 仅提供
接口、声明与确定性 test double，不是完整硬件模型。

## 门禁与证据

```bash
./run.sh test a6-evidence
./run.sh test a6-replay
./run.sh test a6-coverage
./run.sh test a6-multi-instance
./run.sh test a6-conformance
./run.sh test a6-closeout
```

- 报告：`workspace/instances/riscv-virt/logs/a6-closeout/a6-closeout.{json,md}`。
- 本轮（2026-12-15）clean 验证：`result=passed`，digest
  `fnv1a64:840da32828cb695e`，rhetsim
  `22a464a380b08bb85e8d3e50c55732fa7b35d76d`（本地 `dev`，未推送；平台 pin
  已更新为 `22a464a`），platform
  `b3170fcbe5868fd1a68e25824a76ffa0a3a3e4e3`（tree clean，
  `platform_dirty=0`）。
- 独立 gate 产物：`logs/a6-evidence/`（两次 deterministic rerun bundle）、
  `logs/a6-replay/`（match / timeline diff / input diff / partial skip /
  non-replayable skip / tampered）、`logs/a6-multi-instance/`（3 个参考实例
  平台会话 + 双 NPU/双 DRAM 场景）、`logs/a6-conformance/`（7 份 L1 +
  cross_model conformance 报告）。
- `--source-ref REF` 可在平台 pin 未更新时指定 worktree HEAD；`--no-build`
  跳过 cli/test debug build 并记 skipped（partial）。缺参考实例/整机资产
  记 skipped + partial（独立 multi-instance gate 退出 3；closeout 聚合为
  partial）。

## 落地内容

- **A6.1 Evidence**：core 纯 Rust SHA-256；control `evidence.rs` schema v1
  + canonical JSON + artifact SHA-256 + report.md；`run_dir.rs` 原子落盘、
  observed artifact / canonical projection；partial `complete=false`。
- **A6.2 Metrics / Checker**：`metrics.rs` 逐组件采样，canonical 由
  `ModelGuarantees.deterministic` 推导，observed 不进 digest；`checker.rs`
  Off/Warn/Fail、violation summary、checker.json。
- **A6.3 Timeline**：core `time.rs` canonical/observed 分层、correlation id、
  SHA-256 canonical material；session 记录控制命令/生命周期/checker/
  metrics；CLI monitor 记录 marker 与拓扑；`timeline.jsonl` 原子落盘。
- **A6.4 Replay**：control `replay.rs` 完整性校验与首个分歧 diff；CLI
  `rhetsim-test run --replay`（0 match / 1 mismatch/integrity / 3
  partial/non-replayable skip）；报告 JSON/Markdown 含 replay 段。
- **A6.5 Observability**：`--list-domains --tree`；
  `observability.rs` 的 PMU/RAS/ErrorInjector 接口与 Test* test double；
  `--list-observability`（文本/JSON）声明 `◐`。
- **A6.6 Gates**：
  - `a6-evidence`：两次 deterministic 运行的 schema/digest/artifact/
    timeline/metrics/checker 校验与 canonical body 对比。
  - `a6-replay`：match、timeline 事件首个分歧、manifest digest 分歧、
    partial/non-replayable skip、tampered 证据完整性拒绝。
  - `a6-coverage`：解析覆盖矩阵，强制 P0 无 `✗`、P1 明确计划、`✗` 仅在
    DC-3/CXL、PMU/RAS/错误注入 `◐`。
  - `a6-multi-instance`：参考实例集（`riscv-virt` / `riscv-virt-advanced` /
    `canmv-k230`）启动并校验 evidence；双 NPU/双 DRAM 场景证明同 kind 实例
    独立。
  - `a6-conformance`：7 个组件 conformance 报告，L1 自动 case + NPU/KPU/
    AI2D cross_model，校验报告 digest。
  - `a6-closeout`：复用 FNV-1a64 closeout 报告格式，聚合上述 gate 与
    status/lock/pin/fmt/clippy/tests、依赖规则、boot/boot-matrix/dc-1 预检/
    em-1/k230 回归；缺资产 skipped + partial。
- 辅助校验脚本：`scripts/lib/check_a6_{bundle,replay,coverage,conformance}.py`。

## 已知限制

- Evidence/replay 覆盖控制面 monitor Session 与 `rhetsim-test` 路径；
  legacy batch/firmware-boot 路径尚未统一产出 Session evidence。
- multi-instance gate 使用参考实例平台清单（剥离 `[boot]`）做 monitor
  会话，不执行固件启动；整机启动由 closeout 的 boot/em-1/dc-1/k230
  步骤覆盖。
- PMU/RAS/error injection 只有接口、声明与确定性 test double；无完整
  PMU/RAS 寄存器模型或硬件错误注入。
- NPU/GPGPU 异步完成与 CycleAccurate 模型未纳入 A6。
- KVM/host-driven/MTTCG run 标记 `replayable=false`，replay 按设计 skip。

## 提交与分支

- rhetsim：`a6-evidence`（= 本地 `dev`，未推送）
  - A6.1 `f45c590` Evidence bundle core
  - A6.2 `e7605f3` Metrics + Checker
  - A6.3 `3c48c26` Timeline / causal trace
  - A6.4 `4db0cf5` Replay v1
  - A6.5 `22a464a` Observability O1
  - A6.6 平台门禁/文档/矩阵（平台 `503a43d` + 本文件收口提交）
- 平台：`503a43d` A6.6 门禁脚本 + 矩阵/状态/文档/记忆；`b3170fc` pin
  rhetsim 到 `22a464a` 并刷新状态块；本文件记录 clean closeout digest 的
  收口提交随后。
