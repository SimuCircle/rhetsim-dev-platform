---
name: fail-closed
description: FAIL-CLOSED 收口（2026-12-20）：realizer 未知 kind/漏 IRQ/map 失败硬错误、manifest deny_unknown_fields 全覆盖、语义 diagnostics file:line、cpu_profile 元数据对齐与 PLIC footprint 修正
metadata:
  type: project
---

# FAIL-CLOSED 收口：Realizer/manifest fail-closed 与语义诊断（2026-12-20）

**范围：** 2026-12-20 模拟器评审 simulator-closeout track 第 11 项
（§5.6 C3/M7，依据评审问题 9）。

## 实施

- **Realizer fail-closed**：
  - 未知 unit kind 在 `expand_composites`、flat/expanded catalog validator、
    `realize_domain_with_bindings`、`collect_components`、`plan_scopes` 全路径
    返回错误（带 domain/qualified id），不再 warning + skip；删除 root 特判，
    统一由 catalog 校验覆盖所有 domain。
  - `wire_irq_buses` 改为返回 `OmniResult<()>`：IRQ connection 缺 `irq` 行号、
    sink 不暴露 `IrqSink`、source 没有 irq source port 均为 `InvalidConfig`
    错误；flat/expanded validator 也提前拒绝缺 `irq` 行号的连接（interop
    参考 fixture 补 `irq = 10`）。
  - MemBus 目标未注册/不可 addressable 以及 `bus.map` 失败（范围重叠/溢出）
    由 warning 改为错误中止 realize；新增 overlap、未注册 target、缺 sink、
    缺 source port 回归。
  - PLIC `MemTarget::size` 改为按 `num_contexts` 计算 footprint：最小标准
    4 MiB，context 阈值区超过时取 `0x200000 + num_contexts * 0x1000`，
    `PlicConfig` base 溢出校验同步使用该值。该修正解决 fail-closed 暴露的
    真实地址重叠：DPU inner PLIC 旧固定 64 MiB footprint 与 UART/SRAM 重叠，
    conformance multi-instance 16 MiB stride 也重叠；与 inner DTS/平台
    4 MiB 目标一致。
- **Manifest schema 与校验**：
  - `Manifest`、`BusDesc`（internally tagged 各变体全部字段）、
    `MemTargetDesc`、`IrqConnectionDesc`、`ResetConnectionDesc`、
    `PowerConnectionDesc`、`CountSpec` 以及 core `BootStep` 补齐/收紧
    `deny_unknown_fields`；flat scenario 顶层 `[scenario]` 由
    `Manifest.scenario` 接受并忽略，仍由 `ScenarioProvider` 单独解析校验。
  - 新增 `rhetsim-manifest::diagnostics::SourceIndex`：loader 保留
    flat/layered/in-memory 源文本；TOML/JSON 解析错误带 `file:line:`；
    语义校验与加载错误按 id/引用/字段定位到声明或引用行并前缀
    `file:line: `。layered 覆盖 machine/board/soc/device/profile/extends
    源，in-memory 使用 `<manifest>`/`<machine>`；`ResolvedLayers` 携带
    sources 供 validator report 标注。
  - `cpu_profile` 文档与实现对齐：`layers.rs` 注释、`docs/design/cpu.md`、
    `docs/architecture/manifest-composition.md` 明确层 `cpu_profile`/`isa`
    仅兼容元数据，不注入 CPU unit config；`docs/memory/k230-rvv.md` 补历史
    注记。
- **文档**：更新 `docs/architecture/manifest-composition.md`（deny 覆盖、
  file:line、realizer fail-closed、cpu_profile）、`docs/design/cpu.md`、
  `docs/design/interrupt.md`（PLIC footprint）。

## 测试与验证

- 新增/更新测试：
  - `tests/manifest/realize.rs`：未知 kind（含 child）、缺 IrqSink、缺 irq
    source port、MemBus map 重叠、未注册 target 均报错；原 UART→PLIC 接线用
    完整 catalog 验证。
  - `tests/manifest/child_domains.rs`、`tests/manifest/expanded_validation.rs`：
    child/expanded 未知 kind 为错误。
  - `tests/unit/rhetsim-manifest/pipeline/validator/tests.rs`、`units.rs`：
    flat 未知 kind、缺 `irq` 行号拒绝。
  - `tests/manifest/topology.rs`、`tests/manifest/expanded_load.rs`：flat
    manifest/bus/target/count 未知字段拒绝；duplicate/unknown-reference/
    layered conflict/expanded duplicate 语义错误带准确 `file:line`。
  - `tests/unit/rhetsim-intc-plic/tests.rs`：PLIC footprint 4 MiB 与扩展
    context 计算。
- 验证门禁：`cargo fmt --all -- --check`、`cargo test --workspace
  --no-fail-fast`（417 result ok）、改动 crates 与测试 targets clippy
  `-D warnings`、component/layer/arch/doc 脚本、dev-platform 5A invariants、
  `./run.sh verify-lock`、`./run.sh status check` 全部通过。

## 提交

- rhetsim `fail-closed` / `dev`：`727ef821` `feat(manifest): close fail-closed
  realizer, validation and diagnostics`；`main` 合并 `dev`（`3d97359f`）。
