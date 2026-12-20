---
name: cpu-compliance
description: CPU-COMPLIANCE 收口（2026-12-20）：RISC-V 严格 decode/trap 与总线故障、CSR/misa WARL、FP/XThead/CBO/RVV profile 门控、AArch64 总线故障、MTTCG fast-TLB 去 unsafe
metadata:
  type: project
---

# CPU-COMPLIANCE 收口：CPU 合规与 MTTCG 内存安全（2026-12-20）

**范围：** 2026-12-20 模拟器评审 simulator-closeout track 第 4 项（§5.1
C1–C4 及 fast-TLB 相关项）。收口非法编码 trap、总线错误转 guest 故障、
未映射 CSR / `misa` WARL、profile 扩展门控，以及 MTTCG 下 JIT fast-TLB
裸指针竞态。

## 实施

- **严格 decode**：`rhetsim-riscv-isa` 将保留/非法编码在 decode 阶段返回
  `Instruction::Unknown`：OP/OP-IMM/OP-32 保留 funct3/funct7、无效
  SLLI/SRLI 位移、`JALR`/Branch/Load/Store 非法 funct3、AMO 非法
  funct3/funct5（LR 要求 rs2=0，SC 保留源操作数）、CSR funct3=4、FENCE
  非法 funct3、FP 非法 funct7/funct3/rm/fmt，以及 C.ADDIW/C.LUI/C.JR/
  C.LWSP/C.LDSP/C.FLDSP rd=0 等保留形式。JIT 的 `Unknown` 与解释器走同一
  illegal-instruction trap 路径（mtval 为原始编码）。
- **总线错误转 guest 故障（RISC-V）**：`MachineOps` 的 read/write/AMO 使用
  checked MemBus 访问；`MemoryOps` 新增可失败 `phys_read_checked`/
  `phys_write_checked`/`amo_checked`（保留原签名兼容测试 mock）。取指、
  load/store、AMO、CBO、Thead、向量访存、Sv39 页表遍历与 JIT helper 的
  总线错误转为 instruction/load/store access fault（cause 1/5/7，tval 为
  虚拟地址），不再吞成 0 或静默丢弃。
- **总线错误转 guest 故障（AArch64）**：`MachineOps` 的取指/load/store/
  exclusive/LSE 原子访问检查 MemBus 错误并返回 `AccessFault::external`
  （FSC 0x10，EC 0x21/0x25）；MMU 页表遍历返回 0x14+level 外部 abort；
  ARM JIT 的 load/store/atomic/CAS/DC ZVA helper 通过 `HelperContext.fault`
  退出到 `EXIT_FAULT`，由 runner 投递 guest 异常，JIT/解释器一致。
- **CSR 与 misa**：未实现 CSR 读取返回 `None` 并 trap；CSR 指令检查
  `mcounteren`/`scounteren` 对 `cycle/time/instret` 的访问权限；`misa` 实现
  WARL（MXL 固定 RV64，仅接受 profile 已实现的扩展位，未知位忽略），写入
  同步更新 C/F/D/M/A/V 执行门控与 `mstatus.FS/VS`；JIT frontend 随 MISA
  写更新扩展视图并失效缓存。
- **profile 门控**：新增 `RiscvCpuType` 的 `has_fp`/`has_double`/
  `has_xthead`/`has_xthead_sync`/`has_zicbom`/`has_zicboz`；FP（含 F/D
  与 FP CSR）、XThead/TheadSync、CBO（Zicbom/Zicboz）、RVV 指令与 CSR
  按 profile 与当前 `misa` 门控，JIT 对不支持指令回退解释器执行同一 trap。
- **MTTCG fast-TLB 去 unsafe**：`RiscvCpu` 的 direct-memory 句柄改为
  `usize` 并移除 `unsafe impl Send/Sync`（恢复自动 `Send + Sync`）；
  `enable_mttcg` 清除 direct-memory 句柄并刷新 fast TLB，`set_direct_memory`
  在 MTTCG 已启用时忽略；`Dram` 移除未同步的 raw 指针读写/原子路径，
  `enable_mttcg_raw` 仅返回对齐句柄，MTTCG 多 hart 全部经 MemBus 同步路径。
- **文档**：更新 `docs/design/cpu.md` §4.1–4.3 与 `rhetsim-core` 的
  `DirectMemory` 契约说明。

## 测试与验证

- 新增 RISC-V decode/CPU 回归：保留编码 JIT/解释器一致 trap、load/store/
  AMO/取指/页表遍历总线 access fault、未映射 CSR、`misa` WARL 动态关闭 C、
  FP/CBO profile 门控（含 Ima fixture）、`mcounteren`/`scounteren` 计数 CSR、
  `RiscvCpu: Send + Sync` 编译断言；Thead 测试改用 C908 profile 并新增
  非 XThead profile trap 测试。
- 新增 AArch64 回归：LDR/STR 与取指总线错误产生同步外部 abort（ESR EC/
  FSC/WnR/FAR，JIT/解释器一致）。
- 修正两处依赖旧吞错行为的测试：ARM64 image boot 的 spin-table 触碰地址
  改为 `0x8000_1008`；`RhetSimRv64Ima` 上改用显式 profile 门控用例。
- 通过：`cargo fmt --all -- --check`、全 workspace `cargo test --workspace`、
  变更 crate clippy（`-p rhetsim-riscv-isa -p rhetsim-cpu-riscv
  -p rhetsim-cpu-arm -p rhetsim-mem-dram -p rhetsim-tests --all-targets --
  -D warnings`）、组件/层级/架构契约/doc-crates gates 自检与正式检查，以及
  dev-platform `check_5a_invariants.py`。

## 提交

- rhetsim `cpu-compliance` / `dev`：`2c9a0654` `feat(compliance): harden
  CPU decoding, bus faults, CSRs and MTTCG safety`；`dev` 已快进到该提交，
  `main` 合并 `dev`（`645d6183`）。
