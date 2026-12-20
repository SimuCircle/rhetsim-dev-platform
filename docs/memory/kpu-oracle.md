---
name: kpu-oracle
description: KPU-ORACLE 收口（2026-12-21）：KPU job trace 生产接入与功能报告 oracle、功能/perf 失败语义（end<start/failed_jobs）对齐、AI2D intr_mask 与无 bus 路径对齐、报告措辞与证据元数据一致
metadata:
  type: project
---

# KPU-ORACLE 收口：KPU/AI2D 单一语义 oracle 与报告一致性（2026-12-21）

**范围：** 2026-12-20 模拟器评审 simulator-closeout track 第 13 项
（§5.7 M1/M2/M5 中 KPU/AI2D 语义与报告部分；D4 已先修
`failed_jobs` 计数与 `intr_mask` 抑制，本项补齐生产 trace/报告接线、
剩余失败语义与新回归）。

## 实施

- **KPU 共享 oracle 与生产 job trace（model-api / functional / perf）**：
  - 将 `KpuJobTrace`、work counters、count-only 重放/`analyze`、解析时序
    与确定性报告模型从 `rhetsim-kpu-k230-perf` 迁入共享
    `rhetsim-kpu-k230-model-api`；perf crate 保留 re-export 兼容 API；
    evidence reference 更新为
    `components/accel/rhetsim-kpu-k230-model-api/src/timing.rs (KpuTiming)`；
    共享 `DEFAULT_STEP_BUDGET`、`MAX_STEP_BUDGET`、`MAX_PROGRAM_BYTES`。
  - 功能 `Kpu` 在 enable 时按与性能设备相同的规则快照程序
    `[start_pc, end_pc] + 4` 和 512 B tensor 表，成功完成作业后记录
    `KpuJobTrace`（程序快照、tensor 表、功能步数）；保留有界
    （4096 条 / 64 MiB，溢出标 `trace_overflowed` 并让报告 fail-closed），
    暴露 `job_traces()`。
  - 功能 `Kpu` 的 `ProfileHook` 支持报告：`--kpu-perf-report` 在 functional
    boot 下用共享 `analyze` 重放全部 trace 并核对
    `functional_steps == replay_steps`，输出 `source="functional"`、
    `match=true` 与 `failed_jobs` 的报告；trace 缺失/条数不匹配/溢出直接报错。
  - 性能设备继续使用共享 `replay_job`，报告 source 为 `performance`。
- **end<start 与 failed_jobs 对齐**：
  - 功能 `Kpu` 显式拒绝 `end_pc < start_pc`（此前被 `pc > end_pc` 守卫
    当成功），同时与性能设备对齐 no DMA bus、程序快照过大、程序/表快照
    读取失败、tensor 表镜像失败的失败路径（均置 ERROR、`failed_jobs++`、
    不记成功步数或 trace）。
  - 新增跨模型 conformance 用例：end<start 失败后两侧 `failed_jobs` 与
    canonical 事件一致，再恢复有效作业验证延迟路径。
- **AI2D intr_mask 与无 bus 路径对齐**：
  - 功能 `Ai2d` 无 DMA bus 路径不再把任意窗口当成功：改为解码 36 字窗口、
    用共享 `measure` 计工作、对非法/空窗口置 `INTR_EXCEPTION` 且
    `failed_jobs++`，并同样遵守 `cmd_id`/`intr_mask` 抑制完成 IRQ。
  - 跨模型 conformance 新增 masked 中间瓦片 + unmasked 末瓦片批次与
    非法空窗口后恢复有效瓦片用例，校验两侧 IRQ/canonical 事件与 work 一致。
- **报告措辞与证据元数据一致**：
  - KPU 报告 assumptions/Markdown 不再声称 "calibrated utilization" 或
    "Datasheet calibration"；改为 "assumed array utilization / defaults are
    architectural assumptions, not calibrated" 与 "Datasheet target
    comparison ... not calibrated to silicon"，与 provider 的 analytical
    + low confidence 证据一致（JSON `calibration` 结构保留以兼容脚本）。
  - `failed_jobs` 指标描述更新为覆盖 fault/坏 PC 范围/分配上限/超时。
  - 文档更新：`docs/architecture/layering.md`（model-api 共享 oracle 职责）、
    `docs/design/cross-validation.md`（生产 trace oracle 说明）。

## 测试与验证

- 新增/更新测试：
  - `tests/components/accel-kpu/functional.rs`：end<start 失败、faulted
    program `failed_jobs`/无 trace、成功作业记录 trace 并经 `analyze`
    通过、功能 `write_report` 输出 source=functional/match=true。
  - `tests/components/accel-ai2d/functional.rs`、`tests/unit/rhetsim-k230-ai2d/tests.rs`：
    无 bus 有效窗口计工作、空窗口失败、masked tile 抑制 IRQ。
  - `tests/components/perf-kpu/conformance.rs`、`tests/components/perf-ai2d/conformance.rs`：
    end<start、masked 批次、非法窗口跨模型 canonical/invariant 对齐。
  - `tests/unit/rhetsim-kpu-k230/tests.rs`：bus 化 ctrl 状态测试；
    `tests/unit/rhetsim-kpu-k230-perf/report/tests.rs`：措辞/未标定断言；
    `tests/unit/rhetsim-cli/profiles/tests.rs`：功能 KPU 支持报告；
    `tests/cli/domains/catalog.rs`：证据 reference 新路径。
- 验证门禁：`cargo fmt --all -- --check`、`cargo test --workspace
  --no-fail-fast`（417 result ok）、改动 crates 与测试 targets clippy
  `-D warnings`、layer/component/arch/doc 门禁、dev-platform 5A
  invariants、`./run.sh verify-lock`、`./run.sh status check` 全部通过。

## 提交

- rhetsim `kpu-oracle` / `dev`：`d13476bd` `feat(accel): close KPU oracle,
  failure parity and report wording`；`main` 合并 `dev`（`0f28eb55`）。
- dev-platform pin rhetsim `d13476bd`。
