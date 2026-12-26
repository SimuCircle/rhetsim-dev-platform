---
name: vcpu-execution-plan
plan_id: PLAN-VCPU
description: "vCPU 执行架构 v1 落地计划（PLAN-VCPU）：ISA 无关共享执行核心 + 薄 ISA 前端，S0–S9 阶段与工作包、门禁与迁移策略（P1 单 hart 稳态计算超越或追平 QEMU、P0 启动/重复运行、P2 多 hart free-running 扩展与确定性开销）"
status: planned
metadata:
  type: project
---

# vCPU 执行架构 v1 落地计划（PLAN-VCPU）

> 状态：**planned（草案）· 2026-12-26**。本计划是跨切面的执行架构落地
> 计划，不占用 `REL-M` 编号，不改变 [`PLAN-REL`](../roadmap.md) 的版本边界。
> 架构契约见 [`../../architecture/vcpu-execution-architecture.md`](../../architecture/vcpu-execution-architecture.md)
> （架构定稿、暂存 dev-platform；S0–S9 落实并稳定后迁移到模拟器仓库
> `docs/architecture/`）。本计划只管理工作包、阶段依赖、验证命令与门禁，
> 不重复契约正文；live 状态只由 [`../../status/status.json`](../../status/status.json)
> 表达，不在本文件抄写。
>
> 相关：[`../README.md`](../README.md)（计划体系与注册表）、
> [`../roadmap.md`](../roadmap.md)、[`../master-plan.md`](../master-plan.md)、
> [`../../ops/testing.md`](../../ops/testing.md)、
> [`../../architecture/vcpu-execution-architecture.md`](../../architecture/vcpu-execution-architecture.md)。

## 1. 目标与范围

- 目标：按架构文档落地 **vCPU 执行架构 v1**：ISA 无关共享执行核心（自有
  多块 SSA IR、T0 共享 IR 解释器、区域/链接/缓存、TLB、多 hart 上下文）+ 薄
  ISA 前端；现阶段只做 x86_64 自研宿主后端，aarch64 宿主后端后置。
- 性能目标优先级（详见架构文档 §1.2/§10）：
  - **贯穿约束**：确定性/证据/replay 语义不劣化；正确性门禁；QEMU 只作外部
    基准/参照。
  - **P0**：启动与重复运行（cold boot + warm boot / CI 吞吐）。
  - **P1**：**单 hart 稳态计算超越或追平 QEMU**（不慢于 QEMU = 追平，明确
    快于 QEMU = 超越）。
  - **P2**：多 hart free-running 扩展 + 确定性模式低开销。
  - **P3**：异构 / MMIO 平台特化 + FP/RVV/加密语义负载（按产品场景）。
- 范围：RISC-V + AArch64 guest 前端；host 先 x86_64，aarch64 后置；
  T0/T1/T2/T3 分层；平台 hints/MMIO 特化在 T2 之后；多 hart free-running
  MTTCG；ARM D2-A 约束不变（验证前不暴露 `mttcg_hart`）。
- 非目标：不引入 QEMU 代码/库/进程作为实现或依赖；不扩 ARM-M6G/DPU-SAPPHIRE/
  新 ISA 功能面；不替换 SoftFloat（按既有决定留到 RISC-V server 阶段）；
  不做动态 vCPU 插件；不做 cycle-accurate/时序模型。
- 策略：新核心**并行新增**、配置开关选择；旧解释器/JIT 在新核心通过 G1 前
  保持默认兜底；G1 后经确认切换默认，稳定一个周期后退役旧 JIT，T0 共享
  IR 解释器成为唯一语义源。不整块重写大爆炸，每阶段独立分支、独立验证、
  可回退。

## 2. 技术路线与契约

架构契约以 [`../../architecture/vcpu-execution-architecture.md`](../../architecture/vcpu-execution-architecture.md)
为准，关键决定摘要（不重复正文）：

- **执行模型**：多基本块区域/超级块/循环的 SSA 控制流图，guard 侧退出 +
  exit 表（架构文档 §3.1/§3.3）。
- **IR**：自有 ISA/宿主无关 SSA IR；state slots、值级 `cond`、高层 guest
  访存 op、副作用/PC 元数据、`retire/safepoint`、helper call；T0 共享 IR
  解释器（唯一语义源），T1/T2/AOT 消费同一 IR（§3、§8.1）。
- **宿主后端**：现阶段只做自研 x86_64 后端（自有最小 encoder，第三方仅
  dev 测试对照），aarch64 后置；T0/T1/T2/T3 分层（§8.2、§6.4）。
- **Guest 状态与 ABI**：单一权威 GuestState + GuestLayout；不做全局固定
  寄存器映射；区域 regalloc + dirty 写回（T1 全量、T2 state map）；
  `(state_ptr, ctx_ptr)` 区域 ABI；精确异常模型（快路径不 fault、慢路径
  精确状态写回）（§4）。
- **访存/TLB**：per-hart load/store/fetch Fast TLB；只有整页校验的普通 RAM
  可填，快路径永不 fault；代码页不进写 TLB（SMC）；epoch/代次失效；多 hart
  共享 RAM 直连 + guest 内存序降级；宿主 MMU 辅助只留接口（§5）。
- **区域/链接/缓存**：自然循环 + 超级块/trace、回边 OSR、共享不可变区域
  代码缓存 + per-hart 上下文 + epoch 延迟回收、可补丁尾跳直接链接、IC/RAS、
  回边/出口安全点、AOT/持久化缓存 key 与 `workspace/shared/jitcache/`（§6）。
- **多 hart/多引擎/确定性**：deterministic scope 顺序伪时间（协作式虚拟时间
  片，预算不超支）；free-running 每 hart 独立宿主线程/上下文、取消共享预算
  锁；快照只在 quiesce 安全点、派生状态重建（§7）。
- **前端/后端边界**：CPU 组件薄前端（decode→IR、GuestLayout、MemoryOps、
  SystemOps、helpers、退出映射），禁止依赖后端/Cranelift 或自建调度/TLB/缓存；
  后端禁止依赖 guest ISA；静态依赖门禁（§8）。
- **平台 hints/MMIO**：`PlatformHints` 类型化/带版本 hash、来自 manifest +
  组件能力；T1 全部通用慢路径，T2 起 MMIO 直接桩/超页 TLB/无检查变体须
  guard + epoch 失效 + 语义等价（§9）。
- 契约变更控制：架构文档正文是权威；实现中若必须扩展契约（IR op、
  GuestLayout/ABI、后端 trait、hints 字段等），先修订架构文档并评审，不
  静默偏离。

## 3. 阶段与工作包（VCPU-S0–VCPU-S9）

阶段编号与架构文档 §10.2 的 S0–S9 对齐；每包建议独立描述性任务分支（从
最新 `dev` 建），不叠加未合并分支。

### VCPU-S0 架构契约冻结（文档 + 骨架）

| 包 | 交付 | 验收 |
|---|---|---|
| S0.1 | 架构文档/ADR 落位（dev-platform `docs/architecture/`，落地后迁模拟器 `docs/architecture/`）；IR 规范、ABI/偏移、exit/state map、GuestLayout、HelperContext、TLB 布局、HostBackend trait、PlatformHints 类型定义 | 文档评审通过；`./run.sh status check` |
| S0.2 | 共享核心模块骨架 + 静态依赖门禁（CPU 组件禁依赖后端/Cranelift；后端禁依赖 guest ISA）+ 引擎开关骨架 | 编译通过；现有测试/行为不变 |

建议分支：`vcpu-core-skeleton`（S0.2）。退出门禁：契约冻结、无行为变化。

### VCPU-S1 自有 IR + T0 共享 IR 解释器 + RISC-V 前端

| 包 | 交付 | 验收 |
|---|---|---|
| S1.1 | 自有 IR：多块 SSA CFG、block params、类型/op 集合、effect/PC 元数据、state slots、side-exit/exit 表、retire/safepoint、helper call、trap/indirect exit；verifier + dump | IR 单元测试/verifier |
| S1.2 | 共享 IR 解释器（T0）：执行全部 IR op、精确异常、退休计数/安全点、helper ABI、访存慢路径接口 | IR 语义单测 |
| S1.3 | RISC-V 前端：decode→IR、GuestState/GuestLayout、mode word、块边界/控制流元数据（RV64GC + 已支持扩展；复杂/向量先 helper） | 前端单测、IR 对拍 |
| S1.4 | MemoryOps/SystemOps 钩子 + MemBus 慢路径 + helper 注册（pure/stateful slot 元数据） | 内存/CSR/trap/中断测试 |
| S1.5 | T0 全量正确性验证 | `test isa` 171/171、Spike difftest、boot 到 `INIT_OK`、校验和不变；旧路径仍默认 |

建议分支：`vcpu-ir-t0`、`vcpu-riscv-frontend`。退出门禁：T0 成为语义参考，
上述测试全绿；旧路径仍默认。

### VCPU-S2 x86_64 encoder + 自有 T1 后端

| 包 | 交付 | 验收 |
|---|---|---|
| S2.1 | 自写最小 x86-64 encoder：指令子集、label/fixup、固定补丁槽；dev 对照 objdump/iced-x86 | 字节级差分测试 |
| S2.2 | T1 后端：IR 降级/指令选择、简单 regalloc/栈帧、`(state_ptr, ctx_ptr)` ABI、SysV helper、状态槽 load/store/dirty、exit 桩、分支/间接跳转 | T1 编译单测 |
| S2.3 | T1 访存快 TLB 内联 + 慢桩、safepoint/预算检查、可补丁尾跳槽、最小区域缓存/dispatcher、引擎开关 | 功能测试 |
| S2.4 | T0↔T1 差分 + T1 基线性能 | 随机/ISA/boot 差分一致、校验和一致、记录性能基线 |

建议分支：`vcpu-x86-encoder`、`vcpu-x86-t1-backend`。退出门禁：T0/T1 语义
一致；T1 仅在开关下启用。

### VCPU-S3 访存/TLB 完整协议与精确异常

| 包 | 交付 | 验收 |
|---|---|---|
| S3.1 | per-hart load/store/fetch Fast TLB、fill/refresh 协议、快路径降级、4K 页、context flush | TLB 单测 |
| S3.2 | 精确异常：慢路径状态写回/state map、fault PC/cause/tval、跨页/非对齐/原子慢路径 | 异常精确性测试 |
| S3.3 | SMC/失效/epoch：代码页不进写 TLB、页→区域失效、SFENCE/FENCE.I 等价、CSR/特权/satp/PMP/安全世界/动态映射/hotplug/snapshot 触发 | 失效协议测试 |
| S3.4 | 负向测试与全量正确性 | PMP/安全世界/checker/动态 map/SMC/跨页/非对齐测试；ISA/difftest/boot 全过 |

建议分支：`vcpu-tlb-memory`、`vcpu-precise-faults`。退出门禁：TLB/失效/
精确异常全部通过，T1 行为稳定。

### VCPU-S4 区域形成、链接、共享缓存、安全点与确定性 scope（G1）

| 包 | 交付 | 验收 |
|---|---|---|
| S4.1 | 区域形成：自然循环 + 超级块/trace、回边热度/OSR、RegionKey/mode word、物理代码页记录 | 区域形成测试 |
| S4.2 | 共享不可变区域缓存 + per-hart 快速查找 + epoch 延迟回收（先顺序 scope） | 缓存/回收测试 |
| S4.3 | 链接/退出：exit 表/state map、可补丁尾跳直接链接、dispatcher fallback、基础间接 IC | 链接/SMC/失效测试 |
| S4.4 | 安全点/预算/IRQ/epoch 精确性；deterministic scope 调度集成（1 insn = 1 ns、预算不超支、小预算退回 T0、预算按下一事件截断）；canonical 事件/evidence/replay 接入 | 确定性/replay/evidence/budget 精确性测试 |
| S4.5 | tier 不变性测试（T0/T1 强制切换）+ 性能基线 | T0/T1 结果/校验和/事件一致；无回退 |

建议分支：`vcpu-region-linking`、`vcpu-deterministic-scope`。**G1 门禁**：
新路径行为/性能与旧基线不回退；经确认后把 RISC-V 新路径切为默认（旧路径
保留开关）。

### VCPU-S5 第二 ISA（AArch64）接入验证

| 包 | 交付 | 验收 |
|---|---|---|
| S5.1 | AArch64 前端接入：decode→IR、GuestLayout、MemoryOps/SystemOps/helpers；复用共享 IR/T0/T1/区域/TLB（共享核心不改，除非契约扩展评审） | ARM 既有测试/boot/ISA/差分 |
| S5.2 | 契约验证收口 | tier 不变性；x86_64 宿主验证；证明非 RISC-V 形状 |

建议分支：`vcpu-arm-frontend`。退出门禁：新 ISA 只写前端即跑通，多 ISA 契约
成立。

### VCPU-S6 T2 优化层 + 后台编译 + PGO（P1 门禁）

| 包 | 交付 | 验收 |
|---|---|---|
| S6.1 | SSA 优化 pass：常量/拷贝/DCE/GVN/循环/冗余消除/条件化简/死状态写回消除（保持 retire/safepoint 语义） | 优化 pass 单测 + tier 不变性 |
| S6.2 | 更好 regalloc + 指令选择 peephole：flags 融合、寻址模式、宿主标量 FP/惰性 fflags、aligned 原子内联、bitmanip/SIMD（CPUID 特性变体） | 代码生成/性能测试 |
| S6.3 | 后台编译 + 热度/T2 切换 + 确定性 trace PGO；编译延迟统计 | 后台编译/并发发布测试 |
| S6.4 | P1 性能验证与 profile | **单 hart 稳态计算超越或追平 QEMU**（参考 43.1 ns/iter）；全正确性门禁 |

建议分支：`vcpu-t2-optimizer`。**P1 门禁**：达到“超越或追平 QEMU”。

### VCPU-S7 T3 AOT/持久化缓存 + 平台特化（P0 门禁）

| 包 | 交付 | 验收 |
|---|---|---|
| S7.1 | AOT/持久化缓存：内容哈希 key、序列化/重定位、已知 ELF 文本离线编译、`workspace/shared/jitcache/` 加载校验/失效/开关、PGO 持久化 | 缓存命中/哈希失效/安全测试 |
| S7.2 | PlatformHints 管线：manifest/realizer + 组件能力 → 类型化/版本化 hints（RAM/MMIO/保护状态/IRQ/scope 约束）；校验失败回退 | hints 校验/回退测试 |
| S7.3 | MMIO 直接桩（DirectMmio capability 条件）、超页 TLB/ROM 缓存、无检查变体（guard/epoch 失效） | hint 开/关语义等价、动态失效测试 |
| S7.4 | 冷/热启动测量 + snapshot 兼容（派生状态重建） | **warm boot ≤ QEMU（参考 1.43 s）**；cold boot 目标；正确性门禁 |

建议分支：`vcpu-aot-cache`、`vcpu-platform-hints`。**P0 门禁**：warm boot
达标，cold boot 接近/达标。

### VCPU-S8 多 hart free-running MTTCG + 多引擎（P2 门禁）

| 包 | 交付 | 验收 |
|---|---|---|
| S8.1 | 每 hart 宿主线程 + 独立 HartExecContext/TLB/预算，取消共享预算锁；线程安全区域查找 | 线程/上下文单测 |
| S8.2 | 共享代码缓存并发发布/epoch 回收、跨 hart TLB shootdown/代码页失效；guest 原子/fence 宿主降级（x86-64 TSO；RVWMO 映射）、LR/SC monitor | atomics/litmus、失效测试 |
| S8.3 | per-hart 时钟/timer、WFI 停车/唤醒、supervisor；设备/边界线程安全接口；多引擎调度与 MMIO 串行化 | SMP/设备测试 |
| S8.4 | 多 hart 性能与确定性开销验证 | **8 hart 聚合扩展 ≥ QEMU multi（参考 4.10×）且吞吐更高**；确定性 scope 开销 ≤5% |

建议分支：`vcpu-mttcg-runtime`。**P2 门禁**：SMP 扩展达标，atomics/litmus/
SMP boot 全过。

### VCPU-S9 aarch64 宿主后端 + P3 语义负载（后置）

| 包 | 交付 | 验收 |
|---|---|---|
| S9.1 | aarch64 宿主后端（同 IR/ABI/后端 trait）：encoder/指令选择/regalloc/ABI/补丁 | 跨宿主正确性 |
| S9.2 | P3：FP/向量/加密 JIT 特化、异构/MMIO 场景性能 | 对应专用性能门禁 |

建议分支：`vcpu-aarch64-backend`。退出门禁：跨宿主正确性 + 专用性能门禁。

### 依赖与并行

- 主线：S0 → S1 → S2 → S3 → S4 → S6（P1）→ S7（P0）。
- S4 后优先 S5（AArch64 契约验证）；S6/S7 可在 S4 后按依赖并行准备部分；
  S8 在 S3/S4 后启动；S9 最后。
- 关键停止点：S0 契约确认、S4/G1 默认切换、S6/P1 性能门禁、S7/P0、S8/P2；
  每阶段结束汇报结果/门禁数据并经确认后进入下一阶段。

## 4. 验收标准与证据

- **正确性（每阶段适用）**：IR verifier；T0↔T1/T2/AOT 差分与 tier 不变性；
  RISC-V ISA compliance 171/171 + Spike difftest；AArch64 既有套件；boot
  matrix；SMP/MTTCG atomics/litmus；snapshot/restore；确定性 replay/evidence
  digest；校验和不变；TLB/权限/SMC 负向测试；静态依赖门禁。
- **性能**：固定宿主绑核、同 guest kernel/initramfs/固件（差异注明）、
  校验和一致、1 轮 warmup + ≥3 轮中位数；QEMU 11.2 对照；确定性/free-running
  分别标注；记录 `compile_ms`、区域/IC/TLB/safepoint 统计。
- **性能门禁**（参考基线见架构文档 §1.4）：
  - **G1**：新路径行为/性能与旧基线不回退。
  - **P1**：单 hart 稳态计算**超越或追平 QEMU**（参考 43.1 ns/iter）。
  - **P0**：warm boot ≤ QEMU（参考 1.43 s）；cold boot 目标；hint 开/关
    语义等价/失效测试。
  - **P2**：8 hart 聚合扩展 ≥ QEMU multi（参考 4.10×）且吞吐更高；确定性
    scope 开销 ≤5%；atomics/litmus/SMP boot。
  - **P3**：按具体语义负载/异构场景的专用性能门禁。
- **证据与记录**：每阶段收口记录写 dev-platform `docs/memory/`（closeout，
  含测试命令/结果/性能数据/已知限制）；live 状态只更新
  [`../../status/status.json`](../../status/status.json)，经
  `./run.sh status render` 生成状态块；计划文档不抄写 live 状态。
- **文档同步**：架构契约变更先改架构文档并评审；计划/注册表/索引同步更新；
  运行 `./run.sh status check`。

## 5. 跨项目接口与依赖

- **架构文档**：本计划依赖 [`../../architecture/vcpu-execution-architecture.md`](../../architecture/vcpu-execution-architecture.md)；
  S0–S9 落实并稳定后，该架构文档迁移到模拟器仓库 `docs/architecture/`，
  本计划与 README/索引同步更新链接；架构文档在迁移前是权威记录。
- **模拟器仓库**：共享执行核心落 foundation/rhetsim-tcg（abi/ir/interp/
  emit/engine/runtime/tlb/host_backends/cache 模块）；CPU 组件（rhetsim-cpu-riscv、
  rhetsim-cpu-arm）只做薄前端与适配；simulator/rhetsim-runtime 保持
  ISA-agnostic；实现遵循模拟器仓库 `docs/architecture/layering.md` 与
  CPU-MOD 契约。
- **平台与测试**：dev-platform 构建/测试/基准脚本（`./run.sh test ...`、
  `./run.sh bench ...`，见 [`../../ops/testing.md`](../../ops/testing.md)）；
  QEMU 11.2 参考构建与基准脚本留在 workspace（gitignored，不进生产路径）。
- **分支/提交/pin**：每工作包从最新 `dev` 建描述性任务分支，不叠加未合并
  分支；提交批次后同回合 fast-forward 本地 `dev`；pin 只在确认后用
  `./run.sh pin` 更新；不推送/不合并上游除非用户要求；每个提交带
  `Signed-off-by`、无 AI attribution。
- **开关与默认路径**：新核心先用配置/开关启用；G1 前旧路径保持默认；G1
  经确认后切换 RISC-V 默认；稳定周期后退役旧 JIT；旧路径保留回退开关直到
  退役。

## 6. 风险与缓解

| 风险 | 缓解 |
|---|---|
| 抽象/共享层拖慢热路径 | 泛型单态化、模板内联、热路径禁 `dyn`/锁/分配；每步同机 A/B 门禁；保留 ISA lowering escape hatch |
| 前端绑死在 Cranelift/后端 | 自有 IR/emit API 隔离；CPU 组件禁止 import 后端/Cranelift（静态门禁） |
| 契约被 RISC-V 形状化 | S5 AArch64 第二消费者验证；共享 conformance 套件；接口评审 |
| 性能优化破坏确定性/证据 | 精确退休计数、安全点、epoch 失效与 replay/evidence/快照回归门禁；tier 不变性测试 |
| AOT/持久化缓存过期/安全 | 内容哈希 + ABI/manifest/profile key；加载校验；失效与开关；缓存仅在 workspace/shared |
| 范围蔓延 | 遵守“收敛与深入”；只做 RISC-V/AArch64 执行层；不扩 ARM-M6G/DPU/SoftFloat；QEMU 只作参照 |
| 分支/合并风险 | 从最新 `dev` 建任务分支，不叠未合并分支；每包可独立回退；开关切回旧路径 |

## 7. 排期与状态引用

- **排期**：无固定日期承诺；按 §3 依赖顺序逐阶段推进，每阶段以门禁结果和
  你的确认作为进入下一阶段的条件；S6（P1）与 S7（P0）完成前不宣称“超越
  QEMU”目标达成。
- **状态**：live 状态（阶段进展、focus、pin review）只由
  [`../../status/status.json`](../../status/status.json) 表达，经
  `./run.sh status render` 同步 `docs/status/roadmap.md`、`README.md`、
  `docs/memory/current-plan.md`；本计划文档的 frontmatter `status` 随计划
  生命周期变更（`planned` → 开始执行时 `active` → 全部达成后 `completed`），
  不抄写百分比或 live 状态。
- **停止/回退**：每包失败或性能不达标时可停在该包回退开关/分支，不影响旧
  路径；S4/G1 默认切换、旧 JIT 退役时机需单独确认。
