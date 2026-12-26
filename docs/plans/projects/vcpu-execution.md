---
name: vcpu-execution-plan
plan_id: PLAN-VCPU
description: "vCPU 执行架构 v1 落地计划（PLAN-VCPU）：ISA 无关共享执行核心 + 薄 ISA 前端，S0–S9 阶段与工作包、最小垂直切片门 VS、工作量等级估算、门禁与迁移策略（P1 单 hart 稳态计算超越或追平 QEMU、P0 启动/重复运行、P2 多 hart free-running 扩展与确定性开销）"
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
  - **P0**：启动与重复运行（cold boot + warm boot / CI 吞吐；boot 门禁以
    `boot_work` 为主、同会话比值，详见 §4/架构 §1.4.1）。
  - **P1**：**单 hart 稳态计算超越或追平 QEMU**（不慢于 QEMU = 追平，明确
    快于 QEMU = 超越；门禁用同会话中位比值，详见 §4）。
  - **P2**：多 hart free-running 扩展 + 确定性模式低开销。
  - **P3**：异构 / MMIO 平台特化 + FP/RVV/加密语义负载（按产品场景）。
- 范围：RISC-V + AArch64 guest 前端；host 先 x86_64，aarch64 后置；
  T0/T1/T2/T3 分层；平台 hints/MMIO 特化在 T2 之后；多 hart free-running
  MTTCG；ARM D2-A 约束不变（验证前不暴露 `mttcg_hart`）。
- 非目标：不引入 QEMU 代码/库/进程作为实现或依赖；不扩 ARM-M6G/DPU-SAPPHIRE/
  新 ISA 功能面；不替换 SoftFloat（按既有决定留到 RISC-V server 阶段）；
  不做动态 vCPU 插件；不做 cycle-accurate/时序模型。
- 策略：新核心**并行新增**（`foundation/rhetsim-vcpu` + CPU 前端新路径）、
  配置开关选择；旧解释器/JIT（含 legacy `foundation/rhetsim-tcg`）在新核心
  通过 G1 前保持默认兜底；G1 后经确认切换默认，稳定一个周期且确认后退役旧
  JIT，T0 共享 IR 解释器成为唯一语义源。不整块重写大爆炸，每阶段独立分支、
  独立验证、可回退。
- **过渡期旧/新路径维护边界**：旧 V2 JIT/解释器冻结（只做 bugfix/正确性/安全
  修复，不做新优化/新功能）；新功能/性能只进新核心；新核心语义唯一来源是 T0
  共享 IR 解释器，旧解释器/旧路径在 G1 前作为差分 oracle；可复用底层 Rust 模块
  （decode/MMU/PMP/CSR/FP math 等）按模块审计后抽到共享层并配 parity 测试，
  不能复制两份；旧 JIT 的 Cranelift 发射代码不共享。旧 JIT 退役条件：G1 后
  稳定一个周期且确认，随后移除 legacy allowlist、Cranelift 依赖、执行
  `cargo tree -p rhetsim-cpu-*` 全量门禁并删除/归档 `rhetsim-tcg`（见
  §5/§6）。
- **语义裁决与差异台账**：guest 架构规范/平台契约 + ISA compliance/Spike
  difftest 是最高权威（旧路径违反规范按旧路径 bug 处理并记录）；规范未定义/
  实现定义细节在 G1 前以旧路径为兼容基线，所有差异记入
  `vcpu-difftest-ledger` 并分类（规范差异/实现定义/新核心 bug），附规范引用
  或旧行为依据；G1 前按 ISA 未解释差异 = 0 才能通过；G1 后 T0 为权威，退役后
  T0 唯一语义源。

## 2. 技术路线与契约

架构契约以 [`../../architecture/vcpu-execution-architecture.md`](../../architecture/vcpu-execution-architecture.md)
为准，关键决定摘要（不重复正文）：

- **执行模型**：多基本块区域/超级块/循环的 SSA 控制流图，guard 侧退出 +
  exit 表（架构文档 §3.1/§3.3）。
- **IR**：自有 ISA/宿主无关 SSA IR；state slots、值级 `cond`、高层 guest
  访存 op、副作用/PC 元数据、`retire/safepoint`、helper call；T0 共享 IR
  解释器（唯一语义源），T1/T2/AOT 消费同一 IR（§3、§8.1）。
- **宿主后端**：现阶段只做自研 x86_64 后端（自有最小 encoder，第三方仅
  dev 测试对照），aarch64 后置；T1 明确子集与 T2 分族独立工作包见架构 §8.2；
  T0/T1/T2/T3 分层（§8.2、§6.4）。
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
- **共享核心 crate 与依赖边界**：新共享核心独立为
  `foundation/rhetsim-vcpu`（`abi/ir/interp/emit/engine/runtime/tlb/
  host_backends/cache`），无 Cranelift/后端依赖；旧 `foundation/rhetsim-tcg`
  保留为 legacy 旧 JIT 依赖、冻结不新增模块，两者双向不依赖；
  `cargo tree -p rhetsim-vcpu` 无任何 `cranelift-*` 为硬门禁。
- **S0 冻结 ABI 契约**：`mode_word` 位定义与各 ISA 映射规则、FastTlbEntry
  tag/flags 位域、flush/失效触发矩阵、代码页反向索引、exit 表/state map 格式、
  ExitInfo/HelperContext/GuestLayout 编码与版本，以 `vcpu-abi-conformance`
  作为 S0 门禁（见 VCPU-S0）。
- **前端/后端边界**：CPU 组件薄前端（decode→IR、GuestLayout、MemoryOps、
  SystemOps、helpers、退出映射），新 vCPU 前端/共享核心禁止依赖后端/Cranelift
  或自建调度/TLB/缓存；过渡期 CPU 组件 Cargo 仍有 legacy Cranelift 依赖时用
  “新模块路径 import 扫描 + legacy allowlist”过渡，退役后删除依赖并对
  `cargo tree -p rhetsim-cpu-*` 全量硬门禁；后端禁止依赖 guest ISA（§8、
  架构 §8.3）。
- **语义裁决与差异台账**：`vcpu-difftest-ledger`（S0.3 定义字段/分类，S1 起
  维护）；G1 前按 ISA 未解释差异 = 0；G1 后 T0 权威（架构 §8.3/§10.1）。
- **平台 hints/MMIO**：`PlatformHints` 类型化/带版本 hash、来自 manifest +
  组件能力；T1 全部通用慢路径，T2 起 MMIO 直接桩/ROM 缓存/无检查变体须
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
| S0.1 | 架构文档/ADR 落位（dev-platform `docs/architecture/`，落地后迁模拟器 `docs/architecture/`）；冻结可测试契约：IR 规范/verifier、`mode_word` 位定义与各 ISA 映射规则、FastTlbEntry tag/flags 位域（context/ASID/world/priv、页大小、允许属性）、flush/失效触发矩阵（事件 × TLB/区域/链/代码缓存动作）、代码页反向索引结构/生命周期/失效协议、exit 表/state map 二进制/结构格式与物化规则、ExitInfo/HelperContext/GuestLayout 编码与版本、HostBackend trait、PlatformHints 类型定义；`vcpu-abi-conformance` 测试套件；契约正文与向量见 `docs/architecture/vcpu-contracts/` | 文档评审通过；`vcpu-abi-conformance` 作为 S0 门禁；`./run.sh status check` |
| S0.2 | 新建 `foundation/rhetsim-vcpu` 共享核心骨架（`abi/ir/interp/emit/engine/runtime/tlb/host_backends/cache`）；静态依赖门禁：`cargo tree -p rhetsim-vcpu` 无任何 `cranelift-*`、与 legacy `foundation/rhetsim-tcg` 双向不依赖；`rhetsim-tcg` 标为 legacy 冻结、不新增模块；CPU 组件新前端模块路径 import 扫描 + 模拟器仓库 legacy allowlist `scripts/legacy-cranelift-allowlist.txt`（显式列出旧 JIT 路径，至少 `components/cpu/rhetsim-cpu-riscv/src/engine/jit/`、`components/cpu/rhetsim-cpu-arm/src/engine/jit/`、`foundation/rhetsim-tcg` 现役 Cranelift 适配文件；allowlist 内只许 bugfix、不得新增依赖/路径）；后端禁依赖 guest ISA；引擎开关骨架；同步更新架构文档层级图/§8.3/§10.2 与模拟器 `docs/architecture/layering.md` | 编译通过；现有测试/行为不变；`cargo tree -p rhetsim-vcpu` 与 allowlist 门禁通过；旧 JIT 退役后删除 allowlist/Cranelift 依赖，对 `cargo tree -p rhetsim-cpu-*` 执行全量门禁（条件：G1 后稳定一个周期且确认） |
| S0.3 | `vcpu-difftest-ledger` 模板与语义裁决规则：字段（ISA/用例/PC/状态或事件差异/分类/规范引用或旧行为依据/处理结论）；优先级与分类（规范差异/实现定义/新核心 bug）；G1 前按 ISA 未解释差异 = 0 的判定规则 | 评审通过；模板可被 S1/S2/S4 使用 |

建议分支：`vcpu-core-skeleton`（S0.2）、`vcpu-difftest-ledger`（S0.3）。退出门禁：契约冻结、台账规则冻结、无行为变化。

### VCPU-S1 自有 IR + T0 共享 IR 解释器 + RISC-V 前端

| 包 | 交付 | 验收 |
|---|---|---|
| S1.1 | 自有 IR：多块 SSA CFG、block params、类型/op 集合、effect/PC 元数据、state slots、side-exit/exit 表、retire/safepoint、helper call、trap/indirect exit；verifier + dump | IR 单元测试/verifier |
| S1.2 | 共享 IR 解释器（T0）：执行全部 IR op、精确异常、退休计数/安全点、helper ABI、访存慢路径接口 | IR 语义单测 |
| S1.3 | RISC-V 前端：decode→IR、GuestState/GuestLayout、mode word、块边界/控制流元数据（RV64GC + 已支持扩展；复杂/向量先 helper） | 前端单测、IR 对拍 |
| S1.4 | MemoryOps/SystemOps 钩子 + MemBus 慢路径 + helper 注册（pure/stateful slot 元数据） | 内存/CSR/trap/中断测试 |
| S1.5 | T0 全量正确性验证 | `test isa` 171/171、Spike difftest、boot 到 `INIT_OK`、校验和不变；旧路径仍默认 |
| S1.6 | 第二 ISA 前置夹具：轻量合成第二 ISA（不同寄存器数/宽度、定长/变长取指、条件码模型、最小 MemoryOps/SystemOps）+ 最小 AArch64 lowering fixture，跑通共享 IR/T0/GuestLayout | 夹具通过；提前验证 IR/前端契约非 RISC-V 形状（不替代 S5 完整接入） |
| S1.7 | `vcpu-difftest-ledger` 落项：逐条记录 T0 vs 旧路径/ISA/Spike difftest 差异与处理结论（S0.3 模板） | 差异全部入账并分类；无未解释差异 |

建议分支：`vcpu-ir-t0`、`vcpu-riscv-frontend`。退出门禁：T0 成为语义参考，
上述测试全绿、合成第二 ISA fixture 通过、差异台账完整；旧路径仍默认。

### VCPU-S2 x86_64 encoder + 自有 T1 后端

| 包 | 交付 | 验收 |
|---|---|---|
| S2.1 | 自写最小 x86-64 encoder（T1 子集：整数 ALU、移位/旋转、乘除（可先 helper）、比较/条件码、分支/调用/返回、栈、`lea`、`movzx/movsx`、8/16/32/64 位 load/store、REX/ModRM/SIB；不含 SSE/AVX/内联原子/BMI；label/fixup/固定补丁槽）；dev 对照 objdump/iced-x86 | 字节级差分测试 |
| S2.2 | T1 后端：IR 降级/指令选择、简单 regalloc/栈帧、`(state_ptr, ctx_ptr)` ABI、SysV helper、状态槽 load/store/dirty、exit 桩、分支/间接跳转 | T1 编译单测 |
| S2.3 | T1 访存快 TLB 内联 + 慢桩、safepoint/预算检查、可补丁尾跳槽、最小区域缓存/dispatcher、引擎开关 | 功能测试；最小垂直切片门 VS-2（见 §3.1） |
| S2.4 | T0↔T1 差分 + T1 基线性能；第二 ISA fixture 走通 T1/TLB | 随机/ISA/boot 差分一致、校验和一致；fixture 通过；记录 intbench 子集/boot 指标并给出 S3–S4 go/no-go 依据 |

建议分支：`vcpu-x86-encoder`、`vcpu-x86-t1-backend`。退出门禁：T0/T1 语义
一致；第二 ISA fixture 通过 T1/TLB；T1 仅在开关下启用；VS-2 数据经评审确认
后才进入 S3/S4 全量投入。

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
| S4.5 | tier 不变性测试（T0/T1 强制切换）+ T1 性能基线 | T0/T1 结果/校验和/事件一致；无回退；记录 T1 基线（对比 QEMU 与旧 V2.3，仅记录、不设比例硬门禁） |

建议分支：`vcpu-region-linking`、`vcpu-deterministic-scope`。**G1 门禁**：
新路径行为/性能与旧基线不回退；T1 基线已记录；`vcpu-difftest-ledger` 按 ISA
未解释差异 = 0；经确认后把 RISC-V 新路径切为默认（旧路径保留开关）；G1 后
稳定一个周期且确认后退役旧 JIT、移除 legacy allowlist 与 Cranelift 依赖、
执行 `cargo tree -p rhetsim-cpu-*` 全量门禁并删除/归档 `rhetsim-tcg`
（§1/§5/§6）。

### VCPU-S5 第二 ISA（AArch64）接入验证

| 包 | 交付 | 验收 |
|---|---|---|
| S5.1 | AArch64 完整前端接入：decode→IR、GuestLayout、MemoryOps/SystemOps/helpers（S1/S2 合成 fixture + 最小 AArch64 lowering 已提前验证契约）；复用共享 IR/T0/T1/区域/TLB（共享核心不改，除非契约扩展评审） | ARM 既有测试/boot/ISA/差分 |
| S5.2 | 契约验证收口 | tier 不变性；x86_64 宿主验证；证明非 RISC-V 形状 |

建议分支：`vcpu-arm-frontend`。退出门禁：新 ISA 只写前端即跑通，多 ISA 契约
成立。

### VCPU-S6 T2 优化层 + 后台编译 + PGO（P1 门禁）

| 包 | 交付 | 验收 |
|---|---|---|
| S6.1 | SSA 优化 pass：常量/拷贝/DCE/GVN/循环/冗余消除/条件化简/死状态写回消除（保持 retire/safepoint 语义） | 优化 pass 单测 + tier 不变性 |
| S6.2 | 更好 regalloc + 指令选择 peephole；T2 分族独立 WP（各自 CPUID 变体 + objdump/iced-x86 字节级差分 + T0↔T1/T2 对拍后合入）：① flags 融合（icmp+brif/select→宿主 flags）与寻址模式/内存操作数；② aligned 原子（lock xadd/cmpxchg）；③ 标量 SSE2 FP + 惰性 fflags；④ bitmanip；⑤ SIMD/AVX、AES/SHA/PCLMUL 各自独立 WP | 各 WP 字节差分/代码生成/性能测试与 T0↔T1/T2 对拍 |
| S6.3 | 后台编译 + 热度/T2 切换 + 确定性 trace PGO；编译延迟统计 | 后台编译/并发发布测试 |
| S6.4 | P1 分步检查点与 profile | 同会话中位比值：暂定 ≤2× QEMU → ≤1.5× QEMU → 最终 **≤1× QEMU 追平/超越**（参考 43.1 ns/iter 仅背景；数值 T1 实测后确认，不达标停在该检查点重评估）；全正确性门禁 |

建议分支：`vcpu-t2-optimizer`。**P1 门禁**：分步检查点达标并最终追平/超越
QEMU（数值 T1 实测后确认）。

### VCPU-S7 T3 AOT/持久化缓存 + 平台特化（P0 门禁）

| 包 | 交付 | 验收 |
|---|---|---|
| S7.1 | AOT/持久化缓存：内容哈希 key、序列化/重定位、已知 ELF 文本离线编译、`workspace/shared/jitcache/` 加载校验/失效/开关、PGO 持久化；缓存命中/fallback 指标与构建时间/大小统计 | 缓存命中/哈希失效/安全测试；确认 warm boot 实际命中且无 fallback |
| S7.2 | PlatformHints 管线：manifest/realizer + 组件能力 → 类型化/版本化 hints（RAM/MMIO/保护状态/IRQ/scope 约束）；校验失败回退 | hints 校验/回退测试 |
| S7.3 | MMIO 直接桩（DirectMmio capability 条件）、ROM 缓存、无检查变体（guard/epoch 失效）；超页 TLB 留待 v1 后契约扩展 | hint 开/关语义等价、动态失效测试 |
| S7.4 | 冷/热启动测量 + snapshot 兼容（派生状态重建；snapshot resume 单独指标） | **warm boot `boot_work` 同会话中位比值 ≤1.0**（QEMU `boot_work` 参考待 S0 实测冻结；定义：全新进程 + 同 guest/ABI/宿主/平台持久化 AOT 实际命中，非 snapshot；缓存构建/`compile_ms` 单独统计不计入；缺失/校验失败算 cold boot）；cold boot `boot_work` 目标（`boot_total` 同时报告作诊断）；正确性门禁 |

建议分支：`vcpu-aot-cache`、`vcpu-platform-hints`。**P0 门禁**：warm boot
`boot_work` 同会话比值达标（非 snapshot 口径），cold boot 接近/达标。

### VCPU-S8 多 hart free-running MTTCG + 多引擎（P2 门禁）

| 包 | 交付 | 验收 |
|---|---|---|
| S8.1 | 每 hart 宿主线程 + 独立 HartExecContext/TLB/预算，取消共享预算锁；线程安全区域查找 | 线程/上下文单测 |
| S8.2 | 共享代码缓存并发发布/epoch 回收、跨 hart TLB shootdown/代码页失效；guest 原子/fence 宿主降级（x86-64 TSO；RVWMO 映射）、LR/SC monitor | atomics/litmus、失效测试 |
| S8.3 | per-hart 时钟/timer、WFI 停车/唤醒、supervisor；设备/边界线程安全接口；多引擎调度与 MMIO 串行化 | SMP/设备测试 |
| S8.4 | 多 hart 性能与确定性开销验证（协议见 §4） | 同会话 QEMU multi 扩展比：8 hart 扩展比 ≥ 同会话 QEMU 8 hart 扩展比（参考 4.10×）且 8 hart 绝对聚合吞吐 > 同会话 QEMU；2/4/8 hart 无负扩展；确定性开销 B7 =（deterministic / free-running 单 hart loop 中位比值 - 1）≤5% |

建议分支：`vcpu-mttcg-runtime`。**P2 门禁**：SMP 扩展达标，atomics/litmus/
SMP boot 全过（负载/指标/同会话口径见 §4）。

### VCPU-S9 aarch64 宿主后端 + P3 语义负载（后置）

| 包 | 交付 | 验收 |
|---|---|---|
| S9.1 | aarch64 宿主后端（同 IR/ABI/后端 trait）：encoder/指令选择/regalloc/ABI/补丁 | 跨宿主正确性 |
| S9.2 | P3：FP/向量/加密 JIT 特化、异构/MMIO 场景性能 | 对应专用性能门禁 |

建议分支：`vcpu-aarch64-backend`。退出门禁：跨宿主正确性 + 专用性能门禁。

### 依赖与并行

- 主线：S0 → S1 → S2（含 VS）→ S3 → S4 → S6（P1）→ S7（P0）；S1/S2 后的
  最小垂直切片门 VS 不通过则不进入 S3/S4 全量投入。
- S4 后优先 S5（AArch64 完整接入验证）；S6/S7 可在 S4 后按依赖并行准备部分；
  S8 在 S3/S4 后启动；S9 最后。
- 关键停止点：S0 契约确认、VS（S1/S2 后 go/no-go）、S4/G1 默认切换、S6 分步
  检查点与 P1 性能门禁、S7/P0、S8/P2；每阶段结束汇报结果/门禁数据并经确认后
  进入下一阶段。

### 3.1 最小垂直切片门（VS）

时间点：S1 的 T0 + RISC-V 前端通过 ISA/difftest 后，在 S2 内选择 1–2 条热
路径（循环 + load/store + 退出/TLB）走通 T1 encoder → regalloc → exit/TLB；
记录 `rhetsim-bench` intbench 子集与 `boot_work` 等 boot 指标（`boot_total`
作诊断）。VS 是 S3–S4 是否继续大规模投入的 go/no-go 依据：

- **VS-1（S1）**：T0 + RISC-V 前端通过 ISA 171/171、Spike difftest、boot；
  合成第二 ISA fixture 跑通 IR/T0/GuestLayout。
- **VS-2（S2）**：热路径走通 T1（最小 x86-64 encoder + 简单 regalloc + exit/
  状态写回 + 快 TLB）；T0↔T1 一致，记录 intbench 子集/boot 性能斜率；第二
  ISA fixture 跑通 T1/TLB。
- **决策**：VS-2 数据经评审确认后才进入 S3/S4 全量投入；未达预期则停在
  S1/S2 范围重评估（不改变旧默认路径）。

### 3.2 阶段工作量等级估算（不承诺日期）

等级：S / M / L / XL（相对工作量与不确定性；S0 细化、VS 实测后校准）。

| 阶段 | 等级 | 说明/关键耗项 |
|---|---|---|
| S0 契约冻结 + 骨架 | M | 可测试 ABI 契约 + `vcpu-abi-conformance` + 台账模板 + `rhetsim-vcpu` 骨架/allowlist 门禁 |
| S1 IR + T0 + RISC-V 前端 | XL | 新 IR/解释器/前端全量语义 + 第二 ISA 前置夹具 |
| S2 x86-64 encoder + T1 | XL | encoder 子集 + 后端/regalloc/exit/TLB + VS |
| S3 TLB/精确异常 | L | 全协议 + 负向测试 |
| S4 区域/链接/缓存/安全点/G1 | XL | 多块区域、共享缓存、确定性 scope |
| S5 AArch64 前端 | L | 已有 S1/S2 合成 fixture 前置，做完整接入 |
| S6 T2 优化 + PGO | XL | **关键风险耗项：T2 codegen/encoder**（flags/寻址/FP/原子/bitmanip/SIMD 分族） |
| S7 T3 AOT + 平台特化 | L | **关键风险耗项：T3 缓存**（序列化/重定位/失效/PGO） |
| S8 MTTCG + 多引擎 | XL | **关键风险耗项：S8 MTTCG**（并发发布/回收/TLB shootdown/设备边界） |
| S9 aarch64 后端 + P3 | XL（后置） | 跨宿主后端 + 语义负载 |

切片里程碑：M-VS1（T0/RISC-V 正确性 + 第二 ISA 前置夹具）、M-VS2（T1 垂直
切片 + intbench 子集/boot 性能斜率）、M-G1（S4 默认切换）、M-P1（S6 追平/
超越）、M-P0（S7 warm boot）、M-P2（S8 多 hart）；每节点记录数据并经确认。

## 4. 验收标准与证据

- **正确性（每阶段适用）**：IR verifier；T0↔T1/T2/AOT 差分与 tier 不变性；
  `vcpu-abi-conformance`（S0 起）；S1/S2 合成第二 ISA fixture + 最小 AArch64
  lowering fixture；RISC-V ISA compliance 171/171 + Spike difftest；AArch64
  既有套件；boot matrix；SMP/MTTCG atomics/litmus；snapshot/restore；确定性
  replay/evidence digest；校验和不变；TLB/权限/SMC 负向测试；静态依赖门禁
  （`cargo tree -p rhetsim-vcpu` 无 Cranelift、CPU 新前端 import 扫描 +
  allowlist；退役后 `cargo tree -p rhetsim-cpu-*` 全量门禁）；
  `vcpu-difftest-ledger` 未解释差异 = 0（G1，按 ISA）。
- **性能**：冻结协议（架构 §1.4.1）：固定宿主绑核；同会话 QEMU ↔ RhetSim
  交替 A/B（轮换顺序），1 轮 warmup + ≥5 对计时轮（每侧 ≥5 轮），记录原始
  各轮、中位数、最小/最大值与宿主 load；门禁只看**同会话中位比值**，不拿
  历史绝对值跨会话判门禁；若中位比值落在门禁线 ±5% 内，追加一轮会话并按
  预先规则（多轮合并中位数或复测同向通过）裁决，报告须含原始各轮数据。
  QEMU 11.2 参数固定 `-machine virt -cpu rv64 -accel tcg,thread=single|multi`、
  自带 OpenSBI、无插件/trace；同一 guest kernel/initramfs/固件（固件差异
  注明）、校验和一致；确定性 scope 主门禁基线取 QEMU `thread=single`
  （非 `-icount`），`-icount` 只作次要参考。boot 指标：`boot_work` = 进程
  启动 → 首次 `RHETSIM_INIT_SLEEP`（不含固定 sleep 1，主门禁）；`boot_total`
  = 进程启动 → `RHETSIM_INIT_OK`（含 sleep 1，诊断/参考）；QEMU 同一 guest
  与同一串口 marker 检测，QEMU `boot_work` 参考待 S0 实测冻结；cold boot =
  全新进程 + 无持久化代码缓存；warm boot = 全新进程 + 同 guest/ABI/宿主/
  平台持久化 AOT 缓存实际命中（确认命中/无 fallback；缓存构建时间/
  `compile_ms`/大小/命中率单独统计，不计入计时；缺失或校验失败算 cold boot；
  非 snapshot，snapshot resume 单独指标）；确定性 scope 的 sleep/WFI 快进
  策略单独冻结但门禁用 wall-time `boot_work`；记录 `compile_ms`、区域/IC/
  TLB/safepoint 统计。
- **参考基线脚注（架构 §1.4）**：规范参考基线来自
  `workspace/shared/bench/qemu-vs-rhetsim/jitv2/now2/`（gitignored）3 轮
  中位（2026-12-26）：QEMU 431.1 ms / 43.1 ns/iter；RhetSim 3484.7 ms /
  348.5 ns/iter；最新 V2.3 复测（`jitv2/v23thr/`）为 QEMU 438.6 ms /
  43.9 ns/iter、RhetSim 3474.5 ms / 347.4 ns/iter，差异在宿主噪声内。基线
  仅作背景参考，门禁一律用同会话交替比值。
- **P2 多 hart 测量协议（S0 冻结）**：
  - 负载：当前 harness 入口 `/bin/busybox taskset -c <i> /bench/bench run <I>
    <id>`（`rhetsim-bench` 构建产物；1 worker/hart，固定迭代数如 `I=10M`，同
    guest kernel/initrd/固件；QEMU 同配置）。
  - 指标：loop window（所有 `RHETSIM_BENCH_BEGIN` → 所有
    `RHETSIM_BENCH_DONE`）中位数；聚合吞吐 = `n × I / loop_median`（iter/s）；
    扩展比 = 同会话、同模式 `throughput(n) / throughput(1)`；job-wall 作诊断
    记录。
  - QEMU 扩展比 n=1..8 统一用 QEMU `thread=multi`（1 hart 基准亦取
    `thread=multi`），RhetSim 用 free-running；8 hart 绝对聚合吞吐与同会话
    QEMU `thread=multi` 对比。
  - P2 门禁：8 hart 扩展比 ≥ 同会话 QEMU multi 的 8 hart 扩展比（参考 4.10×
    仅参考），且 8 hart 绝对聚合吞吐 > 同会话 QEMU；2/4/8 hart 同会话扩展比
    无负扩展；确定性 scope 开销 B7 =（deterministic / free-running 单 hart
    loop 中位比值 - 1）≤5%（即比值 ≤1.05）。
- **性能门禁**（参考基线见架构文档 §1.4，仅背景）：
  - **G1**：新路径行为/性能与旧基线不回退；记录 T1 基线（对比 QEMU 与旧
    V2.3，不设比例硬门禁）；`vcpu-difftest-ledger` 按 ISA 未解释差异 = 0。
  - **P1**：S6 分步检查点（同会话中位比值，暂定 ≤2× QEMU → ≤1.5× QEMU →
    最终 ≤1× QEMU 追平/超越，数值 T1 实测后确认；不达标停在该检查点重评估）；
    单 hart 稳态计算**追平/超越 QEMU**。
  - **P0**：warm boot `boot_work` 同会话中位比值 ≤1.0（QEMU `boot_work`
    参考待 S0 冻结；`boot_total` 仅诊断）；cold boot `boot_work` 目标；
    hint 开/关语义等价/失效测试。
  - **P2**：8 hart 扩展比 ≥ 同会话 QEMU multi 的 8 hart 扩展比且 8 hart 绝对
    聚合吞吐 > 同会话 QEMU；2/4/8 hart 无负扩展；确定性开销 B7 ≤5%；
    atomics/litmus/SMP boot。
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
- **模拟器仓库**：新共享执行核心独立为 `foundation/rhetsim-vcpu`
  （`abi/ir/interp/emit/engine/runtime/tlb/host_backends/cache` 模块），无
  Cranelift/后端依赖，与 legacy `foundation/rhetsim-tcg` 双向不依赖；旧
  `rhetsim-tcg` 冻结、不新增模块、G1 稳定周期确认后删除/归档；CPU 组件
  （rhetsim-cpu-riscv、rhetsim-cpu-arm）只做薄前端与适配；simulator/
  rhetsim-runtime 保持 ISA-agnostic；S0.2 同步更新模拟器
  `docs/architecture/layering.md` 与 CPU-MOD 契约。
- **平台与测试**：dev-platform 构建/测试/基准脚本（`./run.sh test ...`、
  `./run.sh bench ...`，见 [`../../ops/testing.md`](../../ops/testing.md)）；
  QEMU 11.2 参考构建与基准脚本留在 workspace（gitignored，不进生产路径）。
- **分支/提交/pin**：每工作包从最新 `dev` 建描述性任务分支，不叠加未合并
  分支；提交批次后同回合 fast-forward 本地 `dev`；pin 只在确认后用
  `./run.sh pin` 更新；不推送/不合并上游除非用户要求；每个提交带
  `Signed-off-by`、无 AI attribution。
- **开关与默认路径**：新核心先用配置/开关启用；G1 前旧路径保持默认；G1
  经确认后切换 RISC-V 默认；稳定一个周期且确认后退役旧 JIT；旧路径保留回退
  开关直到退役。
- **过渡期旧/新路径维护边界**：旧 V2 JIT/解释器冻结（只 bugfix/正确性/安全，
  不做新优化/新功能）；新功能/性能只进新核心；T0 共享 IR 解释器是语义唯一
  来源，旧解释器/旧路径在 G1 前作为差分 oracle；可复用底层 Rust 模块（decode/
  MMU/PMP/CSR/FP math 等）按模块审计后抽到共享层并配 parity 测试，不能复制
  两份；旧 JIT 的 Cranelift 发射代码不共享。旧 JIT 退役条件：G1 后稳定一个
  周期且确认，随后删除 `scripts/legacy-cranelift-allowlist.txt` 并执行全量
  门禁。

## 6. 风险与缓解

| 风险 | 缓解 |
|---|---|
| 抽象/共享层拖慢热路径 | 泛型单态化、模板内联、热路径禁 `dyn`/锁/分配；每步同机 A/B 门禁；保留 ISA lowering escape hatch |
| 前端绑死在 Cranelift/后端 | 新共享核心独立 crate `foundation/rhetsim-vcpu`（`cargo tree -p rhetsim-vcpu` 无 `cranelift-*`，与 `rhetsim-tcg` 双向不依赖）；自有 IR/emit API 隔离；新 vCPU 前端禁止 import 后端/Cranelift；过渡期 CPU 组件用新模块 import 扫描 + `scripts/legacy-cranelift-allowlist.txt`（只许 bugfix）；退役后删除 Cranelift 依赖并 `cargo tree -p rhetsim-cpu-*` 全量门禁 |
| 契约被 RISC-V 形状化 | S1/S2 合成第二 ISA + 最小 AArch64 lowering fixture 提前验证；S5 完整 AArch64 第二消费者验证；共享 conformance 套件；接口评审 |
| 双路径并行维护/语义分叉 | 旧 V2 冻结为 bugfix/正确性/安全；新功能/性能只进新核心（`rhetsim-vcpu`）；T0 是唯一语义源、旧路径为差分 oracle；可复用底层 Rust 模块审计后共享 + parity 测试（Cranelift 发射代码不共享）；规范/实现定义差异按 `vcpu-difftest-ledger` 分类，G1 前按 ISA 未解释差异 = 0；G1 后稳定周期确认即退役，移除 allowlist/Cranelift 依赖并删除/归档 `rhetsim-tcg` |
| 性能门禁口径漂移 | 架构 §1.4.1/计划 §4 冻结基准协议（boot_work/boot_total、cold/warm boot 与 AOT 命中校验、同会话交替 ≥5 对与 ±5% 复测、QEMU 参数、非 icount 主门禁、snapshot 单列、P2 负载/扩展比/B7 公式）；S6 分步检查点，T1 实测后校准 |
| 性能优化破坏确定性/证据 | 精确退休计数、安全点、epoch 失效与 replay/evidence/快照回归门禁；tier 不变性测试 |
| AOT/持久化缓存过期/安全 | 内容哈希 + ABI/manifest/profile key；加载校验；失效与开关；缓存仅在 workspace/shared |
| 范围蔓延 | 遵守“收敛与深入”；只做 RISC-V/AArch64 执行层；不扩 ARM-M6G/DPU/SoftFloat；QEMU 只作参照；按阶段工作量等级与 VS 门控制投入 |
| 分支/合并风险 | 从最新 `dev` 建任务分支，不叠未合并分支；每包可独立回退；开关切回旧路径 |

## 7. 排期与状态引用

- **排期**：无固定日期承诺；阶段工作量等级估算（S/M/L/XL，S0 细化后校准）
  与最小垂直切片门 VS 见 §3；按依赖顺序逐阶段推进，每阶段以门禁结果和你的
  确认作为进入下一阶段的条件；S6（P1）与 S7（P0）完成前不宣称“超越 QEMU”
  目标达成。
- **状态**：live 状态（阶段进展、focus、pin review）只由
  [`../../status/status.json`](../../status/status.json) 表达，经
  `./run.sh status render` 同步 `docs/status/roadmap.md`、`README.md`、
  `docs/memory/current-plan.md`；本计划文档的 frontmatter `status` 随计划
  生命周期变更（`planned` → 开始执行时 `active` → 全部达成后 `completed`），
  不抄写百分比或 live 状态。
- **停止/回退**：每包失败或性能不达标时可停在该包回退开关/分支，不影响旧
  路径；S1/S2 后的最小垂直切片门 VS 不通过即停在 S1/S2 重评估；S4/G1 默认
  切换、旧 JIT 退役时机需单独确认。
