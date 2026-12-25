---
name: review-2026-12-25-plan
description: 2026-12-25 双评审统一修复计划（定稿，REV-20261225）：D1–D6 先行决策 + B1–B10 批次（DMA/MMIO 死锁、插件 FFI/EXT 传输、EXT 资源与同步、架构契约、CPU/JIT、证据/replay、组件生命周期、治理收敛）
status: completed
metadata:
  type: project
---

# 2026-12-25 双评审统一修复计划（定稿）

> 状态：completed · 2026-12-25（定稿，以 flash 统一稿为准；B1–B10 已全部收口，见 B1–B10 closeout）。本文为 ds-pro 与
> ds-flash 两份候选计划合流后的统一修复计划（`REV-20261225`）：吸收 ds-flash
> 的 D1–D6 先行决策、覆盖清单与退出条件，以及 ds-pro 的细粒度批次、执行纪律
> 与 closeout 约定。此前统一稿与候选稿已合并删除。
>
> 依据：
> [`2026-12-25-simulator-code-architecture-review-ds-flash.md`](../reviews/2026-12-25-simulator-code-architecture-review-ds-flash.md)
> 与
> [`2026-12-25-simulator-review-ds-pro.md`](../reviews/2026-12-25-simulator-review-ds-pro.md)
> （基准 `rhetsim @ 1b8b7c53`；两份报告已互链并完成交叉核验）。
> 按两份报告合并去重口径：**3 Critical / ~12 High / ~30 Medium / ~40 Low**
> （逐条编号以两份报告为准）。
>
> 原则：**收敛与深入优先；先修宿主稳定性与正确性，再清契约/架构债；不扩张
> 功能面**（不启动 ARM-M6G / DPU-SAPPHIRE / CXL 实现等新方向）。每批单独
> 验证、单独提交，提交/pin 仅在用户确认后执行，trailer 仅 `Signed-off-by`。
>
> 关联：[`review-2026-12-22-plan.md`](review-2026-12-22-plan.md)、
> [`../plans/README.md`](../plans/README.md)、
> [`MEMORY.md`](MEMORY.md)；技术契约在模拟器仓库
> `rhetsim:docs/design/external-adapters.md`、
> `rhetsim:docs/design/runtime-safety.md`、
> `rhetsim:docs/architecture/layering.md`、
> `rhetsim:docs/design/evidence.md`、`rhetsim:docs/design/cpu.md`。

## 0. 基线、执行纪律与先行决策

### 0.1 基线准备

- 释放磁盘空间后补跑 `cargo test --workspace` 基线（2026-12-25 评审因磁盘
  95% 未跑；先记录 pin `1b8b7c53` 的测试/门禁基线）。
- 每批通用验证：
  - `cargo fmt --all -- --check`；
  - 受改 crate `cargo clippy -p <crate> --all-targets --no-deps -- -D warnings`
    （全仓既有 lint 不在本批处理范围，见 [[rhetsim-clippy-pre-existing-lints]]）；
  - 受影响单测/集成测试 + 相关静态门禁（arch/component/layer/doc gates；
    EXT 批另跑 `./run.sh test external-adapters`）；
  - 涉及 docs 时跑 `./run.sh status check`；
  - 磁盘允许时跑 `cargo test --workspace --no-fail-fast`；
  - B1/B2 收口后跑 riscv-virt boot smoke（默认配置热路径被改动）。

### 0.2 执行纪律

- **复现测试先行（先红后绿）**：静态推断的并发/生命周期结论（C1/C2/C3、
  EXT-H1/H2、ARCH-H1/H2、CORE-H3、§3.3 组）每批先写最小复现，修复转回归
  后才标最终确认。
- **分支与 closeout**：每批从最新 `dev` 拉任务分支（分支名描述变化，
  不用阶段编号），收口后 PR 回 `dev`；本地 `dev` 与提交批在同一 turn
  fast-forward；不自动 push / pin。每批 closeout 写
  `docs/memory/review-2026-12-25-bN.md`（N 为批次号 1–10）并在
  `MEMORY.md` 索引。
- **决策点**：D1–D6 开工前先拍板；批次内新决策点停下确认，不静默选择。
- 提交信息只带 `Signed-off-by: Leo Hou <leohou1402@gmail.com>`，无 AI 归属行。

### 0.3 需要先拍板的决策

| ID | 决策 | 建议 |
|---|---|---|
| D1 | **设备 DMA ↔ MMIO 锁重入模型**（C1/C2、EXT-H1） | 短期默认禁止设备 DMA 指向 MMIO/可寻址目标（fail-closed）；同时让 `UnitMemTarget` 不在持外层 unit 锁时回调总线；确需 DMA→MMIO 时走显式重入守卫；A/B 备选方案见 B1 决策点；配套 NPU/virtio/跨边界回归测试 |
| D2 | **ARM MTTCG 处置**（ds-flash 3.2.1/3.2.2、SAFE-H1） | 短期先移除/拒绝 ARM 的 `mttcg_hart` 暴露，避免未完成后端被运行时选中；共享 `AtomicMonitor`/`fence_epoch`/icache 远端失效/完整内存序作为独立后续任务（§12 backlog），不混进常规批次 |
| D3 | **Evidence manifest digest 口径**（ds-flash 3.3.1） | 用实际应用过 CLI overrides 的 canonical manifest 计算 digest；`replay` 元数据显式记录 overrides 摘要；评估 `EVIDENCE_SCHEMA_VERSION`/旧 evidence 兼容方式 |
| D4 | **测试布局政策**（ds-pro ARCH-M8、ds-flash 3.6.1） | 允许 crate 内私有 inline `#[cfg(test)]` 单测，保留根 `tests/` 行为测试；同步修订 `tests/README.md`/`layering.md` 并加门禁；`rhetsim-external` 双轨测试二选一收口 |
| D5 | **I9 生命周期契约**（ds-pro ARCH-M3） | 先出 ADR 明确 v1 范围；若维持冻结契约，则补 parent-reset-with-children 与 unrealize 的最小实现与测试 |
| D6 | **空置/实验性契约处置**（ds-flash 3.4.4/3.5） | Data/Reset/Power/Interconnect 总线、`coherence`/`network`、未接线内存时序：README/descriptor 标 experimental/unimplemented 并移出“已交付”声称；代码删除或 defer，本轮不新增抽象 |

## 1. 批次总览

| 批次 / REV ID | 主题 | 主要覆盖 | 分支名（建议） | 依赖/规模 |
|---|---|---|---|---|
| **B1** `REV-20261225-B1` | DMA/MMIO 重入死锁 + NPU 工作预算 | C1、C2、CORE-H1 | `fix-device-dma-mmio-reentrancy` | D1；M |
| **B2** `REV-20261225-B2` | 插件 FFI、EXT 传输超时/进程监管与 virtio-blk 硬化 | ds-flash §3.1.1、§3.1.2 / ds-pro §9、EXT-M4、SAFE-M2（CPU-M6） | `fix-plugin-ffi-and-ext-transport` | D1；S/M |
| **B3** `REV-20261225-B3` | EXT 资源与传输加固 | C3、EXT-M1/M4/M6/M7 | `fix-ext-resource-bounds` | S/M |
| **B4** `REV-20261225-B4` | EXT 同步、事件身份与窗口别名 | EXT-H1/H2、EXT-M2/M3、EXT Low | `fix-ext-sync-and-event-identity` | D1；M |
| **B5** `REV-20261225-B5` | Domain/Boundary 与错误模型契约 | ARCH-H1/H2、ARCH-M1/M2/M4/M5/M6/M10、ARCH-M3→D5 | `fix-domain-path-contract` | D5；M |
| **B6** `REV-20261225-B6` | JIT/执行后端正确性与资源 | CORE-H2/H3、SAFE-H1/M3、ARM JIT 项、D2 落地、潜伏 fast-TLB/Dram | `fix-cpu-jit-correctness` | D2；L |
| **B7** `REV-20261225-B7` | RISC-V ISA/DMA 语义与 Low | CPU-M2/M3/M4/M5/M7、`Amo aq/rl` 窄修复、RISC-V Low | `fix-riscv-isa-dma-semantics` | M |
| **B8** `REV-20261225-B8` | 证据、replay 与调度控制面 | ds-flash §3.3.1–3.3.4、SAFE-M1 | `fix-evidence-replay-integrity` | D3；S/M |
| **B9** `REV-20261225-B9` | 组件生命周期、模型声明与设备健壮性 | ds-flash §3.5 全组、ARCH-M3 落地（按 D5） | `fix-component-lifecycle-and-device-bounds` | D5；M |
| **B10** `REV-20261225-B10` | 治理收敛（后置，可再拆） | ds-flash §3.4/§3.6/§3.7（按 D4/D6） | `converge-architecture-governance` | D1/D4/D6；XL |

执行顺序：`B1 → B2 → B3/B4（可并行，共享文件冲突则串行）→ B5 →
B6/B7/B8 → B9 → B10`；每批完成后汇报，确认后再进入下一批/提交。
B10 待 B1–B9 收口后单独立项评审。

## 2. B1（P0）：DMA/MMIO 重入死锁 + NPU 工作预算

**覆盖**：C1 NPU 自指 DMA 死锁、C2 virtio 设备 DMA 回穿自身 MMIO 死锁、
CORE-H1 NPU GEMM 无界工作量。

- **D1 决策点（开工前拍板）**：A. 设备 DMA 禁止指向 MMIO/可寻址目标
  （总线层或 `DmaPortGuestMem` 过滤，fail-closed）；B. `UnitMemTarget`
  重入守卫 / DMA 路径锁外化（快照 capability、设备 MMIO 独立重入守卫）。
  两案可组合；无论选哪案，传输层不得持状态锁跨后端调用。
- **C1 NPU 自指 DMA 死锁 / C2 virtio 设备 DMA 回穿自身 MMIO 死锁**（按 D1）：
  `UnitMemTarget::with_target` 不跨重入总线调用持锁；NPU `DOORBELL →
  process_queue` 与 virtio 传输层 DMA 禁止/守卫指向可寻址 MMIO 目标。
  复现：`queue_base=0x10001000` 后 4 次 MMIO 写触发（`CONTROL`、
  `QUEUE_BASE_LO`、`QUEUE_TAIL`、`DOORBELL`）；virtio chain 头/状态/数据
  描述符地址指进自身窗口；覆盖跨设备 ABBA 风险。
- **CORE-H1 NPU GEMM 预算**：`compute.rs` 按描述符/每 doorbell 加 MAC/
  工作量预算（超限 OUT_OF_RANGE）；防 `output_addr` 指向自身 MMIO 的递归
  （依赖 D1 守卫）；`device.rs` 加描述符处理总量上限。

**退出条件**：死锁复现先红后绿并转回归，不挂死/不 panic；NPU 预算拒绝
测试通过；clippy/门禁通过；收口后跑 riscv-virt boot smoke。

## 3. B2（P0）：插件 FFI、EXT 传输与 virtio-blk 硬化

**覆盖**：ds-flash §3.1.1 插件 host `set_error`、ds-flash §3.1.2 / ds-pro §9
EXT 阻塞写超时、EXT-M4 进程监管、SAFE-M2（CPU-M6）virtio-blk 描述符校验。

- **§9-1 插件 host 错误缓冲**（ds-flash §3.1.1）：`set_error` TLS 保存期望
  `message_ptr`/capacity 并逐项校验，容量上限取实际 512 字节 buffer；补
  插件改写 `RhErrorV1` 字段的对抗测试（`host.rs:169-187`、`unit.rs`/
  `class.rs`/`loader.rs`）。
- **§9-2 EXT 阻塞写超时 + 进程监管**（ds-flash §3.1.2）：fd 设 `O_NONBLOCK`
  + 循环 write/poll，超时关闭连接防 desync；Unix 连接等待 `try_wait`；
  进程组 kill + `PR_SET_PDEATHSIG`；stderr 有界观察日志；Stdio 错误路径
  子进程回收。补大 frame/不消费对端超时测试。
- **SAFE-M2（CPU-M6）virtio-blk 描述符校验**（对齐 DPU 后端）：header
  可读/len ≥ 16/拒 WRITE；status 排除 index 0、len ≥ 1、要求链尾；每链/
  每 notify 总字节上限。

**退出条件**：对抗测试/超时测试/描述符回归全绿；无 panic/无挂死；
`./run.sh test external-adapters` 中相关套件通过；B1/B2 收口后跑 boot
smoke。

## 4. B3（P1）：EXT 资源与传输加固

**覆盖**：C3、EXT-M1、EXT-M4（若 B2 未全含）、EXT-M6、EXT-M7。

- **C3 `event_results` 字节预算**：累计序列化字节预算（安全比例子集于
  `MAX_FRAME_PAYLOAD`），编码前检查帧尺寸，超限拆批/协议错误；单事件/
  每响应字节上限。测试：合法大响应不自毁、敌意大响应内存有界。
- **EXT-M1**：`next_event_ns` 仅 Armed 返回，quiesce/reset/fault 清空，
  忽略 `<= now` 的界。
- **EXT-M4 进程监管**（若 B2 未全含）：进程组/setsid、`PR_SET_PDEATHSIG`、
  连接重试 `try_wait`、stderr 有界观察。
- **EXT-M6 严格 JSON**：重复键拒绝 + `detail`/`adapter_name`/
  `adapter_version`/`irq_id` 及 hello 数组长度上限；`timeout_ms` 上界。
- **EXT-M7 conformance 负向覆盖**：畸形 JSON、超大 `payload_len`、重复键、
  IRQ 事件、`next_event_ns` 事件定时、reset 清理、chunk 缺口/重叠/未知
  `write_id`、握手半途退出、孙进程清理；修断开连接被当 PASS
  （`conformance.rs:302-317`）。

**退出条件**：`./run.sh test external-adapters` 全绿 + 新增负向用例逐项
覆盖；无新增无界内存/自毁路径。

## 5. B4（P1）：EXT 同步、事件身份与低项

**覆盖**：EXT-H1、EXT-H2、EXT-M2、EXT-M3、EXT Low。

- **EXT-H1 跨边界窗口别名 ABBA**：realize/validator 拒绝 side-B 目标区间
  与任何外部边界 side-A 窗口重叠，或禁止 external→external 窗口路由；
  补双边界互访复现（先证死锁）转回归。
- **EXT-H2 双时钟/双同步路径**：**决策点（开工前拍板）**——A. 单一权威
  时钟（同步收口到调度器 `SimClock`，轮询器过期快照当 no-op / 或
  `(epoch, time)` 幂等去重）；B. 平台级同步去重（保留既有双路径但统一
  epoch/time 去重与同步入口）。两案可组合；收敛单一同步路径，消除
  `hooks.after_quantum`/`run.rs` 重复同步。复现：hart 全停等外部 IRQ 的
  free-running 场景；轮询器过期快照不报 `ProtocolError`。
- **EXT-M2 hello/reset 回执丢失**：先 `take` 旧回执构建 hello，事件应用后
  不再 `clear()`；握手失败恢复语义 at-least-once；t=0 事件 test-double
  测试。
- **EXT-M3 事件 id/seq 校验**：按 epoch/连接跟踪 last id/seq，违规即协议
  错误 fault；conformance 加重复 id/乱序负例。
- **EXT Low**：detail 不进 canonical digest（截断/脱敏）；零长 bulk 仍做
  armed/电源检查；原子 old 宽度掩码 + offset+len 溢出校验；尾随/未请求帧
  检测；quiesce 重 arm epoch 语义。

**退出条件**：test-double 负向套件逐项覆盖；`external-adapters` 门禁全绿。

## 6. B5（P1）：Domain/Boundary 与错误模型契约

**覆盖**：ARCH-H1、ARCH-H2、ARCH-M1、ARCH-M2、ARCH-M4、ARCH-M5、
ARCH-M6、ARCH-M10；ARCH-M3 仅产 ADR（实现按 D5 结果落 B9）。

- **ARCH-H1 嵌套域 DomainPath**：嵌套域统一走 `DomainPlan.path`/
  `path.child()`，修复 security world 静默回落 Normal、RunGate 丢失、
  嵌套 boot `UnitNotFound`；补嵌套域 security world/RunGate/boot 测试
  （security world 静默回落是安全属性，优先）。
- **ARCH-H2 确定性路径同步**：确定性分支按 quantum 同步外部边界 +
  `next_event_ns` 封顶 + `after_quantum`；多 quantum 集成测试。
- **ARCH-M1**：`protocol_error`/时间倒退走 `record_fault` + checker/指标，
  fail-closed；同步更新 `tests.rs:1200-1201` 断言。
- **ARCH-M2**：shared-device 校验 declared `Local(_)`；补父 Local + 子
  Inherit 回归。
- **ARCH-M4**：无 side view 边界种类显式建模（view 列表/`viewless`），
  停止合成伪 view id；view id 冲突校验。
- **ARCH-M5**：validator 拒绝 composite-owned `external_domain`（或实现
  对应运行时语义）。
- **ARCH-M6**：两阶段写事务跨 `MemBus` 分块，或限制写单元 < 1 MiB；
  第二块失败注入测试（不留部分写）。
- **ARCH-M10**：补齐 `NoWakeSource`/`InFlight` 错误变体（或随 D5 ADR
  修订）。
- **ARCH-M3（D5）**：本批只产出 ADR，明确 I9 生命周期 v1 范围；实现
  动作按 D5 结果落 B9（或后续）。

**退出条件**：嵌套域/确定性同步/边界契约回归全绿；契约门禁自测通过。

## 7. B6（P1）：JIT/执行后端正确性与资源

**覆盖**：CORE-H2、CORE-H3、SAFE-H1、SAFE-M3、ARM JIT 预算/错误/panic、
ARM `Ldar`/`Stlr`/exclusive/LSE 指令级一致性、D2 禁用 `mttcg_hart`、JIT
安全、潜伏 fast-TLB/Dram。ARM 除完整跨核内存序/共享 monitor/
`fence_epoch`/远端 icache 外的项在本批；完整跨核内存序见 §12。

- **ARM MTTCG（按 D2）**：短期移除/拒绝 `mttcg_hart` 暴露并加测试；共享
  monitor/epoch/icache 远端失效/完整内存序补全列入 §12 独立后续任务，
  不混入本批。
- **CORE-H2 JIT arena 泄漏**：`reset()` 重建模块前 `free_memory()`（或
  RAII 释放）；guest 触发大量 TB/重建时 RSS 有界；`invalidate_all` 计数器
  语义明确。
- **CORE-H3 SFENCE.VMA 失效 TB**：解释器与 JIT exit 8 两路径对本地 TB
  失效（不动远端 fence epoch）；补“映射执行→编译 TB→撤 PTE.X/重映射 +
  sfence.vma→期望取页故障”的双步回归。
- **ARM JIT 预算与错误处理（SAFE-H1）**：`execute_bounded`/剩余预算；
  `mem_read` `unwrap_or(0)`、`mem_write` 忽略错误改为传播 fault；`SVC`
  重取指令失败不退化为 `Undefined`。
- **ARM JIT LSE/原子指令一致性**：`FP_HELPER_ATOMIC`/`CAS` 走总线原子或
  在 MTTCG 下扩大锁覆盖普通 store；修 ARM `Ldar`/`Stlr`/`exclusive_*`
  标志、JIT `Atomic`/`Cas` 标志与解释器一致（跨核完整内存序归 §12）。
- **JIT 安全与资源**：`host_backends` 编译失败去 `unwrap` 回退解释器；
  `TcgEngine` unsafe `Send/Sync` 补 `F::Key` bounds（SAFE-M3）；JIT 裸
  指针重建 `&mut` 别名清理/验证；x86 `GuestMemory` 跨 vCPU/DMA 同步；
  x86 SIGUSR1 handler 恢复/按 VM 隔离；ARM `lse_lock` 实例级。
- **潜伏项（重新启用 direct-memory 前）**：fast-TLB 纳入访问大小/权限或
  PMP 区域检查 + 子页 PMP 测试；`Dram::host_info` 改 `UnsafeCell` 或一次
  性 `&mut` 取指针消除 provenance 问题。

**退出条件**：SFENCE.VMA 双步、JIT 预算/编译失败、ARM D2 测试转回归；
Miri/stress（如可用）；全量测试通过。

## 8. B7（P1/P2）：RISC-V ISA/DMA 语义与 Low

**覆盖**：CPU-M2、CPU-M3、CPU-M4、CPU-M5、CPU-M7、`Amo aq/rl` 窄修复、
RISC-V Low。

- **CPU-M2**：`SIE`/`SIP` 按 `mideleg & SIE_MASK` 门控读写；SIP.SSIP
  仅在委派时可写。
- **CPU-M3**：页表遍历隐式 PTE 读做 PMP 检查（`translate_walk_mem` 按
  PRV_S `pmp::check`），拒绝映射为访问 fault。
- **CPU-M4**：Sv39 保留完整 PPN（或校验物理地址宽度），补高 PPN PTE 测试。
- **CPU-M5**：DmaPort 按 IOMMU 映射边界 + 1 MiB 双规则切块，保持失败
  原子预校验；4 KiB 映射跨页测试。
- **CPU-M7**：`visible_to` 透传到 `bus.map` + 真实 device initiator id
  （默认 riscv-virt 无 `visible_to`，不影响默认启动）。
- **RISC-V `Amo aq/rl` 窄修复（ds-flash §3.2.2）**：保留/解码 `aq`/`rl`
  标志；解释器与 JIT 发出对应有序操作/fence；补定向语义测试。不含 RVWMO
  形式化或弱内存宿主可移植性验证（归 §12）。
- **RISC-V Low**：`ArchState::reset` 清 fregs；FMA.S 精度门 rs3=f8 误判；
  Sstc `menvcfg.STCE`/`menvcfg` CSR；向量 trap 入口溢出检查；CsrFile
  快照偏移/旧布局清理；部分存储失败 LR/SC 失效与 store epoch；
  `MemBus::dynamic_count` 快路径竞态；virtio-PCI MSI-X pending 重放
  function mask；FENCE.I `raw_insn` 诊断 Low。

**退出条件**：定向单测/回归与 difftest 相关用例通过；全量测试通过。

## 9. B8（P1/P2）：证据、replay 与调度控制面

**覆盖**：ds-flash §3.3.1–3.3.4、SAFE-M1。

- **§3.3.1 manifest digest**（按 D3）：覆盖实际 CLI overrides + `replay`
  元数据记录 overrides 摘要；补“加 `-m`/`--append` 后 digest 不同、replay
  guard 生效”测试。
- **§3.3.2 replay timeline 路径**：`replay.rs` 复用 `safe_artifact_path`，
  拒绝绝对路径/`../`；构造 evidence 负向测试。
- **§3.3.3 replayability**：`is_replayable` 纳入 boundary kind/外部适配器；
  带 external 运行标 `replayable=false` 并加测试。
- **§3.3.4 canonical digest 双实现**：统一 core 与 evidence/replay 的
  canonical JSON/SHA-256，消除 U+0008/U+000C `\u0008` vs `\b` 分叉；补
  含控制字符的 digest/replay 测试。
- **SAFE-M1 event-driven stop**：`step_untimed_units` 按 quantum 分片检查
  stop 谓词，停止后不推进到 target/deadline；补回归。

**退出条件**：证据/replay 测试通过；不破坏 evidence schema 兼容（按 D3
结论）。

## 10. B9（P2）：组件生命周期、模型声明与设备健壮性

**覆盖**：ds-flash §3.5 全组、ARCH-M3 落地（按 D5）。

- **Memory 类生命周期**：按 D5 将 memory 类纳入 Unit 生命周期或提供显式
  memory reset/unrealize 契约；修 `Sram/Dram/Gddr` reset 不可达；
  conformance 补 memory reset/unrealize 用例。
- **SDHCI 契约**：`kind()` 对齐 `rhetsim-io-sdhci`；IRQ 查找失败
  fail-closed；移出 conformance waiver 并补 conformance。
- **性能模型声明与行为**：KPU/AI2D perf 模型 `EVENT_TIMED`/`io_contract`
  与实际不写输出对齐（明确纯延时语义或校验输出）；conformance cross-model
  覆盖；逐步消化 28 个 waiver；core/virtio 等无 ModelDesc class 的声明
  补齐策略。
- **设备健壮性**：virtio-rng/console PCI `DmaPortGuestMem` 使用
  `ctx.world`；virtio-iommu ATTACH/MAP 容量上限/映射查找优化；UART 输入/
  输出队列有界；slirp `clock_get_ns` 接仿真时间源；manifest 内存尺寸上限
  校验；virtio-net RX 小缓冲不楔死 available ring；virtio-PCI MSI-X
  padding/function mask 低项。
- **ARCH-M3（按 D5 ADR 结论）**：parent-reset-with-children / unrealize
  最小实现与测试。

**退出条件**：conformance 用例补齐并通过；内存/设备边界测试覆盖；全量
测试通过。

## 11. B10（P2，治理后置，可再拆）：架构收敛、门禁、测试与文档

> 待 B1–B9 收口后单独立项评审；体量大、决策点多，不阻塞常规修复批次。

**覆盖**：ds-flash §3.4/§3.6/§3.7（按 D4/D6）及两份评审 §5 Low 清单。

- **编排层体量**：拆 `boundary_ext.rs`（按 kind）、`Session`（evidence/
  command/runtime 子结构）；统一 Realizer 6 入口（`PreparedDocument`/
  `RealizePipeline` 管线）；合并批处理与 Session 双执行引擎；CLI 去产品
  逻辑（boot/quick 归 control/realizer）；SIZE 预算改递减 ratchet；monitor/
  replay 装配去重。
- **Boundary/Unit 契约**：按 capability 拆 `Boundary` 可选子能力（或提供
  capability 查询），减少默认 `NotSupported` 胖 trait；hotplug 去
  `Any`/`downcast_mut` 改类型化 PCI host 接口（不只是 ARCH-005 正则补洞）。
- **架构策略下移**：`builtin_presets` x86 bzImage 解析/RISC-V profile
  白名单/x86 quick 拓扑 + `request/quick` 架构专用字段迁到 CPU/board
  组件或 provider；`manifest_overrides` 去硬编码 PCI/PLIC 拓扑、缺 IRQ
  provider 显式报错（不再静默丢弃）、统一 PCI 窗口常量。
- **空置契约（按 D6）**：Data/Reset/Power/Interconnect 总线、
  `coherence`/`network`/`dataflow`、未接线内存时序——删除/标注
  experimental/接线；README“8 种总线 first-class”同步修正。
- **错误模型**：编排层 `Result<_, String>`（287 处）收敛为结构化错误或
  专有错误 + `From`；移除 `Omni*` 别名。
- **门禁补洞**：`check-arch-contracts.py` 修 `strip_tests` 只剔
  `#[cfg(test)] mod` 块、`/tests/` 路径跳过，补自测；`check-layer-deps.sh`
  未知顶层目录报错；`check-doc-crates.py` 加强语义检查；SIZE 预算记录
  基线并递减。
- **测试与 CI（按 D4）**：测试布局政策落文档 + 门禁；`rhetsim-external`
  双轨收口；评估 292 个 `[[test]]` target 构建成本；ARM 补基本
  difftest/MTTCG 测试；KVM/monitor CI 覆盖策略与 skip 白名单复核（禁止
  skip-as-pass）。
- **运行时与配置卫生**：隐藏 `RHETSIM_*` env（`RHETSIM_*_DEBUG`/
  `JIT_HOT`/`RVV_CENSUS` 等）收口到 CLI/tracing 并进入 evidence；Timeline
  容量上限/采样；`Session::push_event remove(0)` 改环形/双端队列；
  `BusSet`/`IrqRouter` HashMap → 有序映射；`MttcgTuning::ticks_to_ns` 用
  `u128`；`quick_presets` 去 panic；`core/capability` 表驱动/宏简化评估。
- **文档与小重复**：README MSRV 1.82 → 实际使用 1.88（补 `rust-version`）；
  manifest re-export 运行时契约说明；诊断 span 保留/启发式改进；DTB
  writer/overlay 重复、FNV 哈希重复、`diagnostics` 定位等小项；
  `external-adapters.md §14` 类型归属表修正；ds-pro §5 Low 与 ds-flash
  §3.7 其余 Low 按主题清理；ARCH-M9 标注设计取舍（保留/迁移按 D6 精神
  评估，不作为硬缺陷）。

**退出条件**：所有门禁自测 + `./run.sh status check` 通过；文档口径与实现
一致；Low 项清零或有明确 defer 列表。

## 12. 后续独立任务（Backlog，不在本轮常规批次）

- **ARM 完整 MTTCG / 跨核内存序**：共享 `AtomicMonitor`/`fence_epoch`、
  icache 远端失效、ARM `Ldar`/`Stlr`/exclusive/LSE 完整 acquire/release
  与 JIT 内存序对齐（D2 选短期禁用后单独立项）。**重新暴露
  `mttcg_hart` 前必须完成本项全项并通过 litmus/stress 验证；未完成前
  不得声称 ARM MTTCG/内存序完整支持。**
- **RISC-V RVWMO / 弱内存宿主可移植性**：完整 RVWMO 语义验证、形式化/
  系统级 litmus 测试与弱内存宿主（非 x86 TSO）重排防护；不含 B7 的
  `Amo aq/rl` 窄修复。
- **CXL/coherency / 真实 QEMU/SystemC/RTL bridge**：仅保留规格/既有声明，
  不在本修复计划范围。

## 13. 已修正/不需要修复的记录

- 原 ds-pro riscv-virt M1（FENCE.I 指令计数“少计 idx 条”）经交叉核验为
  误报，已在 ds-pro 报告删除并降为 Low 诊断项（`raw_insn = 0` 未写
  `state.raw_insn`）；无需按误报修复。
- ds-flash fast-TLB 页粒度 PMP 问题为**潜伏缺陷**（`set_direct_memory`
  无生产调用方）；保留在 B6 作为重新启用 direct-memory 前的前置修复，
  不列为当前现役 High。

## 14. 相关

- 评审：[`2026-12-25-simulator-code-architecture-review-ds-flash.md`](../reviews/2026-12-25-simulator-code-architecture-review-ds-flash.md)、
  [`2026-12-25-simulator-review-ds-pro.md`](../reviews/2026-12-25-simulator-review-ds-pro.md)
- 历史统一稿/候选稿（已合并删除）：ds-pro 与 ds-flash 候选稿及 pro/flash 统一稿
- 上一轮计划：[`review-2026-12-22-plan.md`](review-2026-12-22-plan.md)
- 计划规则：[`../plans/README.md`](../plans/README.md)
- 知识库索引：[`MEMORY.md`](MEMORY.md)
- 记忆链接：[[review-2026-12-22-plan]]、[[convergence-over-expansion]]、
  [[merge-task-branch-to-dev]]、[[rhetsim-clippy-pre-existing-lints]]
