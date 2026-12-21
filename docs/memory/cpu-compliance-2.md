---
name: cpu-compliance-2
description: CPU-COMPLIANCE-2 批次 2 收口（2026-12-21）：评审 §3.2 RISC-V 特权/原子/SSv39/编码/bitmanip/snapshot/c908v 与 ARM WFI/零字 halt/JIT 分歧修复
metadata:
  type: project
---

# CPU-COMPLIANCE-2 收口（2026-12-21）

**范围：** [[review-2026-12-21-plan]] 批次 2（依据
`docs/reviews/2026-12-21-simulator-review.md` §3.2）。实现分支
`cpu-compliance-2`（基于 `dev` `656388db`），rhetsim 提交 `a084b5c5`，
本地 `dev` 已快进；dev-platform pin 随本批次提交更新。

## RISC-V 实现内容

- **`mideleg` WARL 与中断投递**（`components/cpu/rhetsim-cpu-riscv/src/isa/csr.rs`）：
  `mideleg` 仅保留 S 级可委派位（SSIP/STIP/SEIP/LCOFI），M 级中断位写入
  忽略；`pending_interrupt`/`is_delegated` 也按可委派掩码过滤，避免
  MTIP 写入 `mideleg` 后两侧静默丢失。
- **`MPP=2` WARL 与权限兜底**（`isa/csr.rs`、`isa/arch.rs`、`isa/mmu.rs`）：
  写 `mstatus.MPP=2` 时保留原合法 MPP（原值非法则回 U）；snapshot 载入
  清洗 MPP=2；`enter_priv`/`effective_priv` 将保留模式钳制到 U，
  Sv39 权限检查拒绝非法特权模式，杜绝 MPRV+MPP=2 绕过 U/SUM 检查。
- **`MPRV` 语义**（`isa/csr.rs`）：按 Privileged Spec，仅 `MRET`/`SRET`
  返回到低于 M 的模式时清 `MPRV`；trap 进入 M-mode 不清 `MPRV`（评审
  §3.2 原表述按 spec 与 Spike `rv64si-p-dirty` 行为修正）。
- **LR/SC/AMO**
  - `isa/arch.rs` 的 `Reservation { pa, size, value }` 记录宽度与 LR 值；
    普通 store/CBO/其它 AMO 按地址范围清除本地保留，trap、
    `MRET`/`SRET` 清保留。
  - 非 MTTCG SC 校验 PA/宽度/当前值，不匹配返回 rd=1 且不写内存。
  - 单线程 JIT 在保留存在时禁用 fast store 快路径，改走 `jit_store`
    helper 触发失效（`engine/jit/emit/memory.rs`、`state.rs`、
    `engine/runner.rs`）。
  - MTTCG：`AtomicMonitor` 增加 `store_done` epoch；LR 在 monitor 锁内
    完成 load+reserve，普通 store 经 `write_segments_reserved` 与 AMO/SC
    在 monitor 下串行并递增 epoch；SC 先校验本地保留、monitor
    PA/size/epoch 与当前内存值，再以独立原子 CAS 写入（不再与 LR 值 CAS，
    消除值 ABA 误成功）。
  - AMO/LR/SC 按访问宽度检查对齐：LR 非对齐 cause 4，SC/AMO 非对齐
    cause 6，tval=VA，不写 rd/内存。
  - 快照（`RISCV_SNAPSHOT_VERSION=2`）序列化 reservation 的
    present/PA/size/value 并校验。
- **Sv39 规范地址与权限**（`isa/mmu.rs`、`cpu/memory.rs`）：
  `canonical_sv39` 校验 bits 63:39 等于 bit 38；页表遍历与 TLB/快表
  查询前均检查，非规范别名报 page fault 13/15；非法 SATP 模式/特权模式
  也 fail-closed。
- **保留 SYSTEM/FENCE/CBO 编码**（`foundation/rhetsim-riscv-isa/src/lib.rs`）：
  ECALL/EBREAK/SRET/MRET/WFI/SFENCE.W.INVAL/SFENCE.INVAL.IR 要求
  rs1=rd=0；SFENCE.VMA 要求 rd=0；FENCE 要求 rs1=rd=0 且 fm 为 0 或
  合法 FENCE.TSO（fm=8,pred=succ=RW）；FENCE.I 要求 imm/rs1/rd=0；
  CBO 要求 imm12 精确为 INVAL/CLEAN/FLUSH/ZERO 且 rd=0。
- **bitmanip/profile 门控**（`isa/bitmanip.rs`、`isa/execute.rs`、
  `engine/jit/frontend.rs`）：按指令所属 Zba/Zbb/Zbc/Zbkc/Zbs 检查
  profile `implemented`；对暴露 `misa.B` 的 profile 还要求 B 位未清
  （U74 有 Zba/Zbb 但无 Zbs，因此无 B 位，指令仍启用；clmulh 接受
  Zbc 或 Zbkc）；JIT 编译前执行同样门控，不支持时回退解释器并 trap。
- **snapshot CSR 字段**（`isa/csr.rs`、`cpu/snapshot.rs`）：
  `CsrFile::state_size` 106→109 字段，追加 `misa`/`mcounteren`/
  `scounteren`（保持旧 106 字段及更早格式可加载，新字段缺省沿用 profile
  默认/0）；载入时清洗 MISA WARL、`has_vector`、VS/FS。
- **`c908v` V 位诚实化**（`isa/profile.rs`）：`CpuProfile` 增加
  `partial` 字段；`c908v` 的 `declared` 仍含硬件 V，但 `implemented`
  不再含 V、`dts_isa` 移除 `v`、`partial=V`；`missing()` 报告 V，
  `ensure_implemented` 仅在非 partial 缺口为空时通过；执行门控、`misa`
  与 `has_vector` 仍允许该部分 RVV 子集，未支持编码 trap。DTB
  per-hart ISA 测试同步为不宣称 v。
- **XThead `th.sync`**：解释器执行宿主 SeqCst fence；JIT 遇
  `TheadSync` 回退解释器（不再静默 no-op）。

## ARM 实现内容

- **真实 WFI 状态与 MTTCG 唤醒**：`ArchState` 增加 `wfi`/`wfi_pulse`；
  WFI 停在指令边界，`exec_budget` 在 WFI 边界提前返回；`wake_from_wfi`
  按 pending IRQ 唤醒（忽略 PSTATE.I 屏蔽，唤醒后由正常检查决定是否
  向量）、`resume_from_wfi` 清等待；trap/exception 清等待；
  `ArmMttcgHart::is_waiting_for_interrupt`/`wake_from_wfi`/
  `resume_from_wfi` 委托 CPU。JIT 新增 `EXIT_WFI` 并在块尾退出。
  WFE（0xD503205F）与 WFI 拆开解码为 NOP（未建模 event register），避免
  Linux spin-table holding-pen 的 `wfe` 轮询被当成 WFI 停住。
- **移除模拟器自定 halt 约定**：取到 0 字不再直接 `halted=true`，按
  undefined instruction 向量；`VBAR_EL1==0` 时同步异常也不再 halt，而是
  跳向量（ELR/ESR/FAR 正常保存）。相关单测/集成测试改为 WFI 或显式
  vector 处理，不再依赖伪 halt。
- **JIT/解释器一致性**
  - `MSR VBAR_EL1` JIT 与解释器一致掩码 `& !0x7FF`。
  - JIT `ERET` 检查 SPSR 低 4 位合法模式（0/4/5），非法走新
    `EXIT_UNDEFINED` 触发 undefined trap，与解释器一致；合法路径保持
    NZCV/DAIF/PSTATE 更新。
  - JIT `DC ZVA` helper 检查 64 字节对齐，非对齐返回
    `AccessFault::alignment(Store, va)` 而不清零，匹配解释器。
  - 解释器 `atomic_rmw`/`compare_and_swap` 持与 JIT helper 相同的
    `lse_lock`，并在写前清除重叠 exclusive reservation；`barrier` 对
    DMB/DSB/ISB 发出宿主 SeqCst fence，ISB 仍失效 JIT。
- **snapshot**（`ARM_SNAPSHOT_VERSION=3`）：序列化/恢复 `wfi`/`wfi_pulse`。

## 测试（新增/更新）

- RISC-V：
  - `tests/unit/rhetsim-cpu-riscv/csr/tests.rs`：`mideleg` WARL/MTIP
    不委派、MPP WARL/MPRV MRET-SRET、snapshot misa/counteren 与旧布局。
  - `tests/unit/rhetsim-cpu-riscv/mmu/tests.rs`：Sv39 非规范 VA。
  - `tests/unit/rhetsim-cpu-riscv/cpu/system.rs`：TLB 命中后非规范别名、
    MPP=2 不能绕过 supervisor 页检查。
  - `tests/unit/rhetsim-cpu-riscv/cpu/scalar.rs`：LR/SC size/value/store
    失效、外部改写失败、trap 清保留、LR/SC/AMO 对齐 cause 4/6。
  - `tests/unit/rhetsim-cpu-riscv/cpu/jit.rs`：保留 SYSTEM/FENCE/CBO 编码
    JIT/解释器一致 trap、合法 FENCE.TSO/SFENCE.VMA、bitmanip profile 与
    misa.B 门控（IMA/U74/Virt + Zbc）、LR/SC 与对齐 parity。
  - `tests/components/cpu-riscv/mttcg_atomics.rs`：值 ABA store 场景下
    MTTCG SC 失败（JIT/解释器）。
  - `tests/unit/rhetsim-cpu-riscv/contracts/tests.rs`、`profile/tests.rs`、
    `tests/unit/rhetsim-realizer/system_desc/tests.rs`：snapshot 新字段、
    c908v V partial 元数据与 DTB isa。
- ARM：
  - `tests/unit/rhetsim-cpu-arm/exception/tests.rs`：VBAR=0 SVC 向量、
    取 0 字 undefined、WFI parking/wake/屏蔽唤醒/resume。
  - `tests/unit/rhetsim-cpu-arm/isa/tests.rs`：VBAR 掩码、非法/合法
    ERET JIT parity、DC ZVA 对齐 JIT parity、WFE 不当作 WFI；旧 SVC
    sentinel 测试迁移到 WFI 语义。
  - `tests/unit/rhetsim-cpu-arm/cpu/tests.rs`、`boot/tests.rs`、
    `contracts/tests.rs`、`fp_lse/tests.rs`、`frontend/jit/tests.rs`、
    `frontend/decode/tests.rs`、`tests/components/cpu-arm/arm_boot.rs`、
    `tests/runtime/arm_{soc,gicv3_irq}.rs`、`hetero_arm_*`：适配真实 WFI
    与移除 halt 约定；snapshot v3 字段断言。
- Spike difftest：使用缓存 Spike + riscv-tests 实跑
  **168/171 通过**（3 个 profile exclusion 仍为 Sdtrig 与 Zicclsm），
  61,842 条退休指令含 JIT parity；修正 MPRV trap 语义后 `rv64si-p-dirty`
  对齐 Spike。
- ARM64 Linux SMP boot（cached Image/initramfs）通过（两 hart boot 到
  init 并 poweroff）。

## 验证

- `cargo fmt --all -- --check`：通过；
- 受改 crate `cargo clippy --all-targets --no-deps -- -D warnings`
  （`rhetsim-cpu-riscv`、`rhetsim-cpu-arm`、`rhetsim-riscv-isa`、
  `rhetsim-tests`）：通过；
- `cargo test --workspace --no-fail-fast`：通过（1926 passed / 0 failed /
  2 ignored，共 417 个测试目标）；
- riscv-tests ISA compliance（解释器 + JIT，`RHETSIM_ISA_TESTS` 指向缓存
  ELF）：171/171 通过；
- Spike difftest：168/171 通过（3 个 profile exclusion，见上）；
- ARM64 Linux SMP boot：通过；
- 静态门禁：`check-arch-contracts.py`、`check-component-deps.sh`、
  `check-layer-deps.sh`、`check-doc-crates.py`、dev-platform
  `check_5a_invariants.py`、`check_cpu_mod_invariants.py`：通过。

## 边界 / 后续

- 未 push；rhetsim 任务分支与本地 `dev` 已包含 `a084b5c5`，dev-platform
  pin 随本批次提交更新。
- 按 spec 修正评审 §3.2 的 MPRV 表述：trap 到 M 不清 MPRV，仅
  MRET/SRET 降到低特权级时清（Spike 结果一致）。
- `c908v` 仍只实现 RVV 子集；V 通过 `partial` 显式记录，不在
  `implemented`/`dts_isa` 宣称完整实现。
- Spike difftest 保留 3 个 profile exclusion（Sdtrig/Zicclsm），未纳入
  批次范围。

相关：[[review-2026-12-21-plan]]、[[cpu-compliance]]、[[guest-harden-2]]、
[[spike-difftest]]。
