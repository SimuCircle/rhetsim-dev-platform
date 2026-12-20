---
name: spike-difftest
description: DIFFTEST-SPEC 收口（2026-12-20）：Spike difftest 按 virt profile ISA 测实现、全 CSR/tval/内存比较、解释器逐指令锁步、JIT 终态对拍、3 项 profile 排除
metadata:
  type: project
---

# DIFFTEST-SPEC 收口：Spike 指令级 difftest（2026-12-20）

**范围：** 2026-12-20 模拟器评审 simulator-closeout track 第 5 项
（§4/§5.1 M6）：去掉把 Spike 调到实现行为的 ISA 旗标与跳过，改为按规范
比较实现，覆盖 JIT，并比较全 CSR、trap tval 与内存写入。

## 运行方式

`./run.sh test difftest` 运行 `tests/components/cpu-riscv/spike_difftest.rs`。
`scripts/tests/difftest.sh` 从 pinned ref `6e18887745c6` 构建/cached Spike
（`workspace/shared/spike/<short-ref>/bin/spike`），复用
`./run.sh test isa` 的 pinned riscv-tests p-tests（171 个 ELF）。宿主机需要
`dtc`（Spike 运行时生成默认 DTB；本机用
`/home/leo/.local/opt/dtc-1.6.1/usr/bin` 前置 PATH）。

## 比较面与 ISA

- **ISA**：默认直接使用 `RiscvCpuType::Virt.profile().dts_isa`
  （`rv64imafdc_zicsr_zifencei_zba_zbb_zbc_zbs_zbkc_zkt_zicbom_zicboz_
  zihintpause_svinval_svnapot_svpbmt_sstc_sscofpmf`），不再添加 `smrnmi`
  或 `zicclsm` 这类让 Spike 迁就实现的旗标；`--isa`/`RHETSIM_SPIKE_ISA`
  可覆盖，但默认测试不覆盖。
- **日志**：Spike 以 `-l --log-commits` 运行；解析 commit 行与 verbose
  异常行（`exception trap_*, epc ...` + `tval ...`、`exception interrupt
  #N, epc ...`）组成有序事件流。
- **解释器锁步**：从 ELF entry 到首次 `write_tohost` 逐指令执行，比较
  特权级、PC、原始指令、x/f 寄存器写入；每条指令的 CSR 写入都通过
  `CsrFile::read` 比较完整值（覆盖 `mstatus` 含派生 `SD`、`fcsr`
  别名、`pmp*` 等；`mip` 仅比较软件可写位，忽略平台 timer pending 与
  Spike H 模式写 `mip` 时记录的 `mvip` 别名）。trap 逐次比较
  cause/EPC/`tval`（同步异常与中断都覆盖）。内存记录中 store 按指令执行
  前的翻译结果（Sv39 + MPRV/SUM/MXR）校验 size/地址/写值，load 校验地址
  可翻译，load 值由目标寄存器写入比较覆盖。
- **JIT**：每个适用用例额外以 JIT（`hot_threshold=1`）运行至 tohost，
  与解释器终态比较：tohost、所有 GPR（排除 `write_tohost` 循环中随停止
  边界变化的 x30/t5）、所有 FPR（NaN 按类别/NaN-box 比较）、fcsr、所有
  非计数器 CSR、ELF 段/signature/tohost 内存内容，并断言 JIT 确实编译过
  块。JIT 不做逐指令锁步；C 关闭（IALIGN=32）时的控制流目标
  misaligned-fetch 路径由解释器执行（见下）。

## Profile 排除（不再有"冻结 skip 基线"）

171 个测试中 168 个适用并全部通过（61,842 条 retired 指令）；3 项明确
按 `virt` profile 未声明的扩展排除，输出会列出原因，排除项若不在测试集中
会报错（防陈旧）：

- `rv64mi-p-breakpoint`（`Sdtrig`）：需要调试 trigger
  (`tcontrol`/`tselect`/`tdata`)，`virt` profile 未实现/声明。
- `rv64mi-p-ma_addr`（`Zicclsm`）：非对齐 load/store 的 trap 与执行属于
  EEI 选择；Spike 无 `Zicclsm` 时 trap，RhetSim 执行非对齐访问，`virt`
  profile 未声明 `Zicclsm`。
- `rv64ui-p-ma_data`（`Zicclsm`）：要求硬件的非对齐 load/store 支持，
  `virt` profile 未声明。

## difftest 反哺的 CPU 修复

- `mstatus.SD` 在 guest 读取时按 FS/VS/XS Dirty 派生（只读，写入忽略）。
- `medeleg` 按已实现异常做 WARL 掩码（C 启用时 bit0 不可委派，C 关闭时
  允许）；`mtvec`/`stvec` 清除保留的 mode bit1；`mepc`/`sepc` 读回在
  IALIGN=32 时屏蔽 bit1（`mret`/`sret` 同）。
- 关闭 `misa.C` 若下一条取指会在 IALIGN=32 下非对齐，则按 WARL 忽略该
  写入；C 关闭时 `JAL`/`JALR`/taken branch 的非对齐目标触发 cause 0
  （`mtval` 为目标地址，不写 rd），JIT 在这些 block 上回退解释器。
- 写 `FFLAGS`/`FRM`/`FCSR` 将 `mstatus.FS` 置 Dirty（`require_fp` 门控
  保持）；CSR 读操作（`csrrs/x0` 等无写入）不再触发 TLB/中断副作用。
- 使能中断的 CSR 写改为置 pending 标记，由下一条指令边界（`exec` 循环
  或 `single_step`）轮询投递，避免在同一指令的提交快照中提前转成 trap
  状态。
- 新增回归：`csr/tests.rs` 的 `mstatus_sd_is_derived_from_dirty_state`、
  `epc_tvec_and_medeleg_have_warl_masks`；`cpu/jit.rs` 的
  `misa_clear_c_is_ignored_when_next_fetch_would_be_misaligned`、
  `misaligned_control_transfer_traps_without_c`、
  `fp_csr_write_marks_fs_dirty_and_updates_sd`。

## 验证与提交

- 通过：`./run.sh test difftest`（168/171，3 profile exclusions + JIT 对拍）、
  `cargo fmt --all -- --check`、全 workspace `cargo test --workspace`、
  `cargo clippy -p rhetsim-cpu-riscv -p rhetsim-tests --all-targets -- -D
  warnings`、组件/层级/架构契约/doc-crates gates。
- rhetsim `difftest-spec` / `dev`：`e4d5df30` `feat(difftest): verify CPU
  against Spike per spec with JIT parity`；`main` 合并 `dev`（`671b7301`）。
