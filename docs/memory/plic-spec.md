---
name: plic-spec
description: PLIC-SPEC 收口（2026-12-20）：源 ID 1..=1023 满配可达、claim 清 pending/level 重挂/边沿 pulse 自清除、3-bit priority/threshold、配置校验无 assert、K230 怪癖仅显式配置
metadata:
  type: project
---

# PLIC-SPEC 收口：PLIC 规范语义与网关（2026-12-20）

**范围：** 2026-12-20 模拟器评审 simulator-closeout track 第 6 项
（§5.2 C1/C2/M4 与 PLIC minor 项）：修最高源不可达、claim/pending/level
重挂/边沿 gateway、MSI pulse 自清除、配置校验去 assert，并保持 K230
223 源及怪癖模式仅经实例化配置声明。

## 实施

- **源计数与 bitmap**：源 ID 1..=num_sources，source 0 保留；bitmap 统一为
  `bitmap_words(N) = N / 32 + 1`，修复 N 为 32 倍数时 `div_ceil` 少扫一个
  word 导致最高源（32/64/128/…）不可达的问题；所有 pending/enable 读写按
  `valid_word_mask` 清除 source 0 与越界位。RISC-V PLIC 规范最大源 ID 为
  1023（32 word 位图覆盖 1..=1023）；`MAX_SOURCES=1023`，1024 配置由校验
  拒绝，不再被 `Plic::new` assert（`Plic::try_new` 返回 `InvalidConfig`，
  兼容构造函数 clamp）。
- **Gateway 语义（默认纯规范）**：
  - `raise` 置 level 并锁存 pending（源已 claimed 时只保留 level，待
    complete 后重挂）；claim 前 `lower` 清除 level 与 pending；
  - `claim` 在写锁内选择最高优先级（3-bit priority 严格大于 3-bit
    threshold，平优先级取低源 ID），**清除 pending** 并记录 owner（context+1）
    直到 complete；
  - `complete` 只接受当前 context 拥有的源，irq 0/越界/他人 claimed 源忽略；
    完成 level 源且 line 仍 assert 时由 gateway 重新置 pending；
  - `pulse`（边沿/MSI）只锁存 pending，不置 level；claim 清除后 complete
    不重挂（自清除）；claimed 期间到来的 pulse 在 complete 后交付；
  - `IrqSink::pulse` 在 `Plic`/`PlicSink` 覆盖；`IrqSinkMsiSender::send_msi`
    与 `IrqDomainState::deliver` 改走 `pulse`，不再只 raise 导致永久卡死；
    legacy INTx 仍走 raise/lower 电平。
- **WARL 与校验**：priority/threshold 只保留低 3 位；enable 写入按有效源
  掩码；`complete` 拒绝 0；非法 context/source 读写返回 0/no-op 不越界；
  `Plic::try_new` 与 `PlicConfig` 校验源/context 范围及 `base` 溢出，
  工厂使用 `try_new`；`set_smp_claim` 保留契约但不再有独立模式（claim
  始终原子独占直至 complete）。
- **平台怪癖隔离**：`auto_complete_claims`（K230 重复 claim 不 complete）
  与 `local_core_view`（本地 M/S context 视图）仍是 `PlicConfig` 显式
  字段、默认 false；K230 223 源/4 context 配置不变。auto-complete 模式下
  level 源保持 pending 可重复 claim，edge/pulse 仍自清除。
- **文档**：更新 `docs/design/interrupt.md` PLIC/IE1 语义与组件头注释。

## 测试与验证

- 新增 `tests/unit/rhetsim-intc-plic/tests.rs` 回归：32/64/128/223/1023
  最高源 priority/enable/pending/claim/complete/level 重挂；1024 配置拒绝
  与非法计数无 panic；claim 清 MMIO pending 与 complete owner/irq0/越界
  校验；claim 前 level 撤除；edge pulse 自清除（含 auto-complete 模式与
  claimed 期间 pulse）；priority/threshold 3-bit 掩码；local core view；
- `tests/unit/rhetsim-intc-plic/class/tests.rs` 补 1024/context/base 配置
  校验；`tests/unit/rhetsim-pci/tests.rs` 验证 `send_msi` 走 pulse、
  `set_irq_line` 仍 raise/lower；`tests/unit/rhetsim-realizer/boundary_ext/
  tests.rs` 验证 IRQ domain delivery 走 pulse。
- 通过：`cargo fmt --all -- --check`、全 workspace `cargo test --workspace`、
  clippy（`-p rhetsim-intc-plic -p rhetsim-pci -p rhetsim-realizer
  -p rhetsim-tests --all-targets -- -D warnings`）、组件/层级/架构契约/
  doc-crates gates 与 dev-platform `check_5a_invariants.py`。

## 提交

- rhetsim `plic-spec` / `dev`：`73107747` `feat(plic): enforce spec pending,
  claim/complete and pulse gateway semantics`；`main` 合并 `dev`（`00661f49`）。
