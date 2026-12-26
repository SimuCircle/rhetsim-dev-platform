# vCPU 执行架构 v1（架构定稿，待落地）

> 状态：**架构定稿（待落地）** · 2026-12-26
>
> 暂存位置：dev-platform `docs/architecture/`。S0–S9 全部落实并稳定后，
> 迁移到模拟器仓库 `docs/architecture/vcpu-execution-architecture.md` 并同步
> 模拟器文档索引；本文在此之前是 vCPU 执行架构的权威记录。
>
> 目标：定义 ISA 无关的共享执行核心 + 薄 ISA 前端，并以**超越 QEMU TCG**
> 为性能目标（优先级与口径见 §1）。
>
> 相关：dev-platform [`project-map.md`](../project-map.md)、
> [`plans/roadmap.md`](../plans/roadmap.md)、
> [`plans/projects/riscv-virt.md`](../plans/projects/riscv-virt.md)、
> [`ops/testing.md`](../ops/testing.md)；模拟器仓库 `docs/design/cpu.md`
> （CPU 模型/CPU-MOD）、`docs/architecture/layering.md`。
>
> S0.1 契约正文：[`vcpu-contracts/README.md`](vcpu-contracts/README.md)
> 与 `vcpu-contracts/vectors/` 测试向量。
>
> 规范用语：**MUST**（必须）、**MUST NOT**（禁止）、**SHOULD**（建议）、
> **MAY**（可选）。本文是架构契约与迁移计划，不是具体实现说明；实现阈值
> 与调参项见 §11。

## 1. 目标、范围与性能口径

### 1.1 目标

1. **三条轴正交**（沿用 CPU-MOD）：CPU type、guest ISA、host ISA 独立演化。
2. **单一共享执行核心**：IR/优化、区域编译与缓存、寄存器驻留、链式执行、
   安全点、TLB 快路径、状态同步、每 hart 上下文归共享核心；CPU 组件只保留
   薄的 ISA 语义前端。
3. **性能目标**：按 §1.2/§1.3 分轴**超越 QEMU 11.2 TCG**。
4. **保持 RhetSim 既有契约**：确定性伪时间（1 条退休指令 = 1 个模拟 ns）、
   canonical 事件/timeline/digest/replay/evidence、组件/插件/IP、
   manifest/domain/boundary、安全世界/checker、snapshot、MTTCG Safe only。

### 1.2 性能目标优先级

- **贯穿约束（不是最后做）**：确定性/证据/replay 语义不劣化；正确性门禁；
  QEMU 只作外部基准/参照。
- **P0：启动与重复运行**（cold boot + warm boot / CI 吞吐；boot 门禁以
  `boot_work` 为主、同会话比值，见 §1.4.1）。
- **P1：单 hart 稳态计算超越或追平 QEMU**（不慢于 QEMU = 追平，明确快于
  QEMU = 超越）。**分步检查点**：S4/G1 记录 T1 基线（对比 QEMU 与旧 V2.3，
  不设比例硬门禁）；S6 按暂定 ≤2× QEMU → ≤1.5× QEMU → 最终 ≤1× QEMU 分步
  检查（同会话中位比值；数值在 T1 实测后确认），不达标即停在该检查点重评估。
- **P2：多 hart free-running 扩展 + 确定性模式低开销**。
- **P3：异构 / MMIO 平台特化 + FP/RVV/加密语义负载**（按产品场景立项）。

### 1.3 范围与非目标

- guest ISA：RISC-V（RV64GC 及已支持扩展）、AArch64（`rhetsim-cpu-arm`）；
  x86 guest 保持 host-driven KVM，不走 TCG。
- host ISA：**现阶段只做 x86_64 自研宿主后端，aarch64 宿主后端后置**。
- 非目标：
  - 不引入 QEMU 的代码、库、进程或适配器作为执行路径或依赖；QEMU 只作
    外部性能基准与架构参照；
  - 不扩展 ARM-M6G/DPU-SAPPHIRE/新 ISA 功能面；不改 ARM D2-A 结论
    （完整跨核内存序/litmus 验证前不暴露 `mttcg_hart`）；
  - 不替换浮点库为 SoftFloat（按 2026-12-26 决定留到 RISC-V server 阶段）；
  - 不做动态 vCPU 插件（dlopen/C ABI）；CPU 仍是编译期组件（CPU-MOD 非目标）；
  - 不做 cycle-accurate / 时序模型。

### 1.4 性能基线与对比口径

2026-12-26 实测，参考宿主 8 vCPU Intel Ultra 9 275HX VM（宿主噪声约
±20–30%）。同一 guest（Linux 6.1 SMP `Image` + `rhetsim-bench` 整数基准，
64M 内存，`-machine virt`，1 hart；校验和一致）：

| 指标 | QEMU 11.2 TCG | RhetSim 参考基线 |
|---|---:|---:|
| intbench 10M loop 中位 | 431.1 ms（43.1 ns/iter） | 3484.7 ms（348.5 ns/iter） |
| boot_total 到 `RHETSIM_INIT_OK`（含 `/init sleep 1`） | 1.43 s | 7.64 s（含 `/init` 固定 `sleep 1`） |

说明：QEMU 使用 `-cpu rv64` 与自带 OpenSBI 1.8.1（RhetSim 的 OpenSBI v1.12
`fw_jump.bin` 在 QEMU 11.2 上卡住）；计算基准是同一用户态二进制。多 hart
参照：QEMU `thread=multi` 2/4/8 hart 聚合扩展 1.72×/2.82×/4.10×；RhetSim
现有 free-running 实现物理上已每 hart 一个宿主线程，但历史测得多 hart 聚合
扩展 0.51×/0.69×/1.08×（最好 1.14×@2 hart），根因是共享 MemBus 锁/`Arc`
clone/全局 monitor/slice 预算锁与多 hart 下 fast-TLB direct 句柄被禁用。
本文架构不沿用现有实现的约束，只以其作为差距参照。

注（基线脚注，2026-12-26）：规范参考基线来自
`workspace/shared/bench/qemu-vs-rhetsim/jitv2/now2/`（gitignored）3 轮中位：
QEMU 431.1 ms / 43.1 ns/iter，RhetSim 3484.7 ms / 348.5 ns/iter；最新 V2.3
复测（`jitv2/v23thr/`）为 QEMU 438.6 ms / 43.9 ns/iter、RhetSim
3474.5 ms / 347.4 ns/iter，差异在宿主噪声内。基线仅作背景参考，门禁一律
使用同会话交替比值（§1.4.1）。

#### 1.4.1 冻结基准协议（S0 固化）

- **boot 指标定义**：`boot_work` = 全新进程启动 → 首次收到 guest
  `RHETSIM_INIT_SLEEP` marker（休眠前最后 marker，不含固定 `sleep 1`）；
  `boot_total` = 全新进程启动 → `RHETSIM_INIT_OK`（含 `sleep 1`）。RhetSim 与
  QEMU 使用同一 guest/镜像和同一串口 marker 检测方式；P0 boot 门禁以
  `boot_work` 为主，`boot_total` 同时报告作诊断/参考。QEMU `boot_work` 参考
  值（约 0.43 s，待 S0 实测冻结）。
- **Cold boot**：全新进程 + 无持久化代码缓存；报告 `boot_work`（主门禁）与
  `boot_total`（参考）。
- **Warm boot**：全新进程 + 同 guest/ABI/宿主/平台下**持久化 AOT 缓存命中**
  （必须确认实际命中而非 fallback）；缓存由 CI/setup 或前一次运行提前构建并
  通过校验；缓存构建/离线编译时间（`cache build time`、`compile_ms`、缓存
  大小/命中率）单独统计，不计入 warm boot 计时；缓存缺失或校验失败算 cold
  boot。不是 snapshot 恢复；snapshot resume 单独作为独立指标，不计入“超越
  TCG”的 boot 门禁（§7.5）。
- **确定性 scope 的 sleep/WFI**：伪时间可推进到下一个 timer deadline；boot
  门禁比较统一用 host wall-time 的 `boot_work`（sleep 段不计入），WFI/sleep
  快进策略冻结为协议项，不用于抬高 raw 数字。
- **确定性 scope 对比**：主门禁基线取 QEMU `thread=single`（**非 `-icount`**）
  绝对耗时；QEMU `-icount` 作为次要参考记录（语义不同，不作硬门禁，除非
  另行明确要求）。
- **QEMU 参数冻结**：`-machine virt -cpu rv64 -accel tcg,thread=single|multi`、
  QEMU 自带 OpenSBI（1.8.1）、无插件/trace；同一 guest kernel/initramfs/
  固件（固件差异注明）、校验和一致；确定性/free-running 分别标注。对比映射：
  - QEMU `thread=single`（主）/ `-icount`（次） ↔ RhetSim **deterministic scope**
  - QEMU `thread=multi`（MTTCG） ↔ RhetSim **free-running scope**
- **同会话交替门禁协议**：固定宿主绑核；同会话内 QEMU ↔ RhetSim 交替 A/B
  （轮换顺序），1 轮 warmup + ≥5 对计时轮（每侧 ≥5 轮），记录各轮原始数据、
  中位数、最小值/最大值与宿主 load。门禁只看**同会话中位比值**
  `RhetSim / QEMU`，不拿历史绝对值跨会话判门禁；若中位比值落在门禁线 ±5%
  内，追加一轮会话复测，按预先规则（多轮合并中位数或要求复测同向通过）裁决，
  不得挑选有利轮次。报告必须包含原始各轮数据。

## 2. 架构总览

```text
entry/rhetsim-cli/             # CLI/env/config；无 ISA 特定执行逻辑
        │
simulator/rhetsim-runtime/     # 通用调度：scope、预算/时间、每 hart 上下文所有权、
        │                      # deterministic / free-running MTTCG；ISA-agnostic
        │
components/cpu/<isa>/          # 薄 ISA 前端 + CPU Unit
  isa/                         # decode、语义、MMU、CSR/SysReg、trap/irq、FP/向量/加密、profile
  jit/                         # GuestLayout、块边界规则、经共享 API 的 lowering、arch helper 声明
  cpu/                         # Unit、状态/快照/调试/指标、ExecutionBackend/MttcgHart 适配
        │
foundation/rhetsim-vcpu/       # 新共享执行核心（无 Cranelift 依赖）
  abi/                         # GuestLayout、ExitInfo/ExitEntry/StateMap、HelperContext、偏移断言
  ir/                          # 自有 ISA/宿主无关 SSA IR（多基本块控制流图）
  interp/                      # T0 共享 IR 解释器（唯一语义参考）
  emit/                        # 共享发射/降级辅助：state 驻留、退出/安全点、TLB 快路径模板
  engine/                      # 区域/块缓存、tiering、编译分层、失效/代次、AOT/持久化接口
  runtime/                     # 区域执行循环、链接/退出分派、安全点、预算/IRQ/epoch、统计
  tlb/                         # 通用 FastTlb 表布局、fill/刷新协议、快路径降级
  host_backends/               # x86_64（先做）、aarch64（后置）
  cache/（预留）                # 持久化/AOT 代码缓存与 PGO
        │
foundation/rhetsim-tcg/        # LEGACY：旧 JIT 依赖（冻结，只做 bugfix；退役后删除/归档）
foundation/rhetsim-core/ ...   # MemBus/时间/时钟/IRQ/capability 等既有契约
```

依赖方向保持 `components -> foundation`、`simulator -> foundation`，不得反向；
新共享核心全部位于 `foundation/rhetsim-vcpu`，不得依赖 Cranelift/
`rhetsim-tcg`/宿主后端具体类型，且与 `foundation/rhetsim-tcg` 双向不互相
依赖；现有 `foundation/rhetsim-tcg` 为 legacy 冻结、不新增模块。**新 vCPU
路径**（`rhetsim-vcpu` 与 CPU 薄前端）不得引用宿主后端具体类型或 Cranelift；
过渡期旧 JIT 目录（`components/cpu/*/src/engine/jit/` 与 `foundation/rhetsim-tcg`
中现役 Cranelift 适配文件，见 §8.3）由显式 legacy allowlist grandfather
豁免，只许 bugfix、不新增依赖；`runtime` 保持 ISA-agnostic；平台不按
ISA/CPU 类型分派（CPU-MOD-B 不变）。

### 架构不变量

- **A1 ISA 无关热路径**：TB/区域缓存与分派、链式执行、寄存器驻留、安全点、
  TLB 快/慢协议、状态同步、每 hart 上下文由共享核心实现；CPU 组件 MUST NOT
  自建调度循环、链式/区域形成机制或第二份解释器。
- **A2 薄前端**：CPU 组件只做 decode、语义 lowering 到共享 IR、GuestLayout、
  MMU walk/fault、CSR/SysReg/trap/中断、FP/向量/加密语义、profile、arch
  helper；MUST NOT 直接依赖后端/Cranelift 类型。本限制适用于新 vCPU 前端；
  legacy JIT 在退役前由显式 grandfather allowlist 豁免（§8.3），期间只许
  bugfix、不得新增后端/Cranelift 依赖或目录。
- **A3 宿主 ISA 正交**：宿主后端只做“共享 IR → 宿主机器码”，与 guest ISA
  解耦；现阶段 x86_64，aarch64 后置。
- **A4 热路径纪律**：生成代码与 dispatch 热路径 MUST NOT 有 `dyn` 分派、
  共享锁、临时堆分配或逐指令回 Rust；预算/IRQ/epoch 检查由共享模板/生成
  代码完成；布局 `#[repr(C)]` + 编译期偏移断言；引擎按前端/后端泛型单态化。
- **A5 确定性只在安全点**：伪时间、IRQ、canonical 事件/evidence/replay/snapshot
  在块/区域退出或安全点处理；退休指令计数在生成代码里精确维护。
- **A6 快路径可证明正确**：MemBus 是权威；fast TLB direct 只在整页校验通过
  的普通可缓存 RAM 上启用；快路径不 fault；MMIO/设备/checker/安全世界走慢
  路径；失效按 epoch/代次。
- **A7 QEMU 只作参照**：不以 QEMU 源码/库/进程作为实现或依赖。
- **A8 性能演进只改共享核心**：优化层、AOT、区域 JIT、宿主特化、平台特化
  在共享核心实现一次，全部 guest ISA 受益；ISA 特有 lowering 用 escape
  hatch 表达，不复制整套架构。

## 3. 执行模型与 IR

### 3.1 执行模型：多基本块区域（选 B）

- IR/执行单元是**多基本块 SSA 控制流图**（区域/超级块/循环），不是 QEMU 式
  单基本块线性 TB。
- 条件分支在区域内部消化；只有 guard 失败、异常、慢路径、安全点才侧退出。
- 区域为**单入口**函数；侧退出通过 exit 表描述（见 §3.3）。
- 区域形成与停止规则见 §6.1。

### 3.2 IR 形态

- **结构**：SSA；基本块用参数（block params）代替 phi；一个编译单元是一个
  区域函数；入口在 block 入口；出口是显式终结符（`side_exit`/`trap`/
  `indirect_exit`/`jump`/`brif` 等）。
- **类型**：`i8/i16/i32/i64/i128`、`f16/f32/f64`、`v128`（可扩展向量类型）、
  `cond`、`ptr`。比较统一使用条件码（eq/ne/slt/ult/…）；有符号/无符号只在
  div/rem/shift 等必要处区分。
- **操作类别**：
  - 纯值操作：算术、位运算、移位、比较、选择、转换、sext/zext/trunc、
    bitmanip 通用化；
  - 控制流：`jump`、`brif(cond, bt, bf)`、`switch`（可选）、`guard`；
  - **guest 访存（高层）**：`g.load` / `g.store` / `g.atomic_rmw` /
    `g.lr` / `g.sc` / `fence` / `g.fetch`，携带大小、符号、对齐、原子/内存序、
    MMU 上下文、fault guest PC；
  - FP：带舍入模式与异常行为标签的 `f.add/f.sub/f.mul/f.div/f.sqrt/fma/
    f.cmp/f.cvt`；精确语义由前端/helper 决定，后端可走宿主 FP 快路径 +
    边界回落；
  - 状态访问：`state.load(slot)` / `state.store(slot, v)`，slot 由前端
    GuestLayout 描述；
  - 运行时交互：`call_helper(id, args...)`（静态 helper id + effect/clobber/
    fault 元数据）；guest 系统调用/异常走 `trap`/exit，不是宿主 call；
  - 安全点/退休：`retire(n)` / `safepoint`（显式标注，优化不可跨/删）；
  - 终结符：`side_exit(exit_id)`、`trap(cause, tval)`、`indirect_exit(target_pc)`；
  - 向量：先用少量 `v.*` 通用操作或 helper，RVV 等按扩展逐步内联。
- **效果标注**：每个 op 带 effect 元数据（pure / 读内存 / 写内存 / 可能
  fault / 可能 trap-exit / 读状态 / 写状态 / 内存序约束），供优化做 DCE/GVN/
  搬移。
- **元数据**：可能 fault/exit 的 op 带 guest PC；block/边带源指令范围；
  带 verifier 与文本 dump（测试/反汇编/调试）。

### 3.3 已定的关键表示

- **guest 状态**：状态槽模型——`state.load/store(slot)` 是一等操作，
  GuestLayout 描述 slot；优化器可把热 slot 提升为 SSA/宿主寄存器，只在
  exit/safepoint 按 dirty 集写回；别名分析和 state map 统一。
- **条件/flags**：值级 `cond`——`icmp` 产生 `cond`，`brif`/`select`/`setcc`
  消费；guest flags 由前端按需物化；后端做 `icmp+brif` → 宿主 flags 的
  peephole 融合。IR 不引入 ISA 原生 flags op。
- **访存**：高层 `g.load/g.store`，由共享 emit/后端统一降级为内联 TLB 快
  路径 + 慢 helper；前端只提供 MMU walk/fill/权限/fault 钩子。
- **侧退出/精确异常/状态重建**：side-exit 为一级终结符 + exit 表；每个
  exit 带 guest PC、退休计数、state map（当前 SSA 值如何对应 guest 状态）；
  退出桩把 dirty 状态写回规范状态块。T1 可全量写 dirty，T2 用 state map
  精简；state map 架构上预留。

## 4. Guest 状态、寄存器驻留与 ABI

### 4.1 单一权威 GuestState

- 每个 ISA 在 CPU 组件定义 `#[repr(C)] GuestState`：JIT/解释器/helper 共用
  的固定布局状态块（GPR、PC、FP/向量寄存器或指针、fcsr/flags、JIT 需要的
  mode/CSR 热字段、reservation、exit 结果字段等）。
- CPU unit 拥有该状态；解释器/T0、JIT、helper 直接引用，**不保留第二份 JIT
  状态副本**，不做来回 commit/restore。冷状态（完整 CSR、页表、PMP 数组、
  缓存、设备引用）放 CPU runtime 侧，通过 `HelperContext`/CPU 指针访问。
- `GuestLayout` 描述 slot（id、宽度、偏移、类型/别名、dirty 规则），带
  layout version/hash 进 AOT 缓存 key；快照/证据直接使用该状态。

### 4.2 寄存器驻留与写回

- 规范状态在内存；区域执行时按需加载为 SSA 值/宿主寄存器，块内由优化器/
  regalloc 处理，退出/慢路径/安全点按 dirty 集写回。
- **不做全局固定寄存器映射**（x86-64 约 14 个可用 GPR，装不下 RISC-V 32 个
  或 AArch64 31+SP 个寄存器）；由区域 regalloc 决定驻留，profile/PGO 可给
  热 slot 加权。
- T1：退出/慢路径前全量写回已写状态槽；T2：结合 exit 表的 state map 只写
  回该 exit 真正需要的槽。

### 4.3 精确异常模型

- **TLB 命中快路径不 fault**（权限/PMP/安全世界/MMIO/跨页/watchpoint/
  checker 条件在 TLB fill 校验并编码进表项）。
- 所有可能 fault 或需要慢路径的处理（TLB miss、MMIO、设备、跨页、原子慢
  路径、helper）都走 exit/slow 桩；进慢路径前按 dirty/state map 写回指令
  边界上精确的 guest 状态（PC、pre-instruction 寄存器），再由 runtime 填
  TLB 重试或交付 guest trap。
- 中断/预算/epoch 只在 safepoint 检查；退休指令数精确，不影响确定性伪时间。

### 4.4 Helper 调用约定

- **纯值 helper**：只接收参数、返回结果，不读写 guest 状态，无需状态同步。
- **状态 helper**：接收 `state_ptr`/`ctx_ptr`，读写 GuestState；注册时声明
  读/写哪些 slot（或 `all`）；后端按声明在调用前写回、调用后视为对应 slot
  被修改。Helper 注册表带静态 id、签名、effect/clobber/fault 元数据。
- 宿主调用约定：helper 调用用系统 C ABI（x86-64 SysV）；区域入口/退出可用
  自定义 ABI；`state_ptr`/`ctx_ptr` 放固定宿主寄存器（角色化，不写死 x86
  寄存器名进 IR/前端）。

### 4.5 区域 ABI 与退出

- 区域入口统一为 `(state_ptr, ctx_ptr)` 两个指针。
- 退出一律写 `ExitInfo`（exit id/kind、guest PC、退休指令数等，固定偏移/exit
  表索引），然后：
  - 链接命中：后端直接尾跳到下一区域入口（原生 tail-jump/补丁）；
  - 否则：返回 runtime trampoline。
- `HelperContext` 包含：state/CPU runtime 指针、TLB 基址、链/代次/预算/IRQ
  字段、fault、统计；共享布局 + 偏移断言，ISA 扩展字段放尾部。

## 5. 访存 / TLB 架构

原则：MemBus 权威；快路径只覆盖整页已验证的普通可缓存 RAM，命中不 fault；
其他一切慢路径，慢路径退出时保证精确状态；TLB per-hart；翻译后端可插拔。

### 5.1 Fast TLB 组织

- **per-hart**，按访问类型分三张直接映射表：`load TLB / store TLB /
  fetch TLB`。快路径只做 valid/tag/ctx 比较与页内/对齐/原子属性检查（不做
  权限位判断）；权限在 fill 时校验——没有权限就不填对应表，访问自然 miss
  走慢路径（交付 guest fault 或慢处理）。
- 表项布局（32 字节，完整位域见 [`vcpu-contracts/tlb.md`](vcpu-contracts/tlb.md)
  §2）：

```text
FastTlbEntry {
  tag:     u64   // VA 页号（52 位规范页号；v1 固定 4K 页号）
  ctx:     u64   // 完整规范 mode_word（ASID/world/priv/MMU 模式等）
  addend:  u64   // host_addr = addend + va（整页 host 映射可线性加）
  flags:   u64   // VALID/允许属性/页大小（v1 固定 4K）/对齐/原子/epoch_lo
}
```

- 大小可配置（`FastTlbSet` 头 + 三张表，N 为 2 的幂）；按访问类型懒填充。
- **v1（T1/T2）fast TLB 只支持 4K 表项**；超页（64K/2M/1G）fast TLB 留待
  v1 后契约版本单独设计表/索引（guest 页表大页按 4K 展开或走慢路径）。
- T1：4K 页、context 变化（satp/TTBR/特权/world）时 flush；
  T2：可依赖 ctx 匹配保留表项（ASID/context tag）、更大表/组相联。
- 以上精确定义（`mode_word` 位、各 ISA 映射、FastTlbEntry tag/ctx/flags
  位域、FastTlbSet 布局、fill/快路径规则、flush/失效触发矩阵、代码页反向
  索引协议）已在 S0.1 冻结为可测试契约（[`vcpu-contracts/tlb.md`](vcpu-contracts/tlb.md)），
  由 `vcpu-abi-conformance` 向量覆盖，实现阶段不得各自定义。

### 5.2 快路径与慢路径

- 快路径（由共享 emit/后端降级 `g.load/g.store` 生成）：
  1. 计算 `va_page = va >> 12`，索引取表项；
  2. 检查 VALID，比较 `tag` 与 `ctx == mode_word` → miss 跳到慢桩；
  3. 读 addend，检查页大小/跨页/访问大小/非对齐/原子属性（快路径只处理
     单页内访问）；
  4. 直接宿主 load/store（x86-64 可用宿主寻址模式）。
  - 目标约 5–6 条宿主指令；**命中绝不 fault/不触发 guest 异常**。
  - 原子操作：对齐、单页、表项允许时用宿主原子指令；非对齐、跨页、非标量
    原子先走慢路径（T2 再优化）。
  - `g.fetch` 用 fetch TLB；JIT 区域入口的翻译走运行时/页表 walk；T0 解释器
    用 fetch TLB 取指。
- 慢路径：TLB miss/不可填页 → 慢桩（§4.3 精确状态写回）→ 共享慢 helper →
  ISA `MemoryOps::translate/walk(fault)`：
  - 普通 RAM 且整页校验通过（MMU/PMP/安全世界/checker/watchpoint/MemBus
    映射/直接映射连续等）→ 填 TLB，返回重试或直接完成访问；
  - MMIO/设备/只读→写等不可填页 → 走 MemBus/设备慢处理或交付 guest fault。
- **代码页写保护（SMC）**：代码区域的 guest 物理页写入时，写 TLB 不填该页，
  store 走慢路径 → 运行时失效对应编译区域并执行写入；取指重新走翻译/fetch
  TLB。

### 5.3 失效与 epoch

- 每个 hart 的 TLB 带 generation/flush；表项可记录映射 epoch（fill 时快照）。
- 失效触发：
  - guest page table/模式变化：satp/TTBR/CR3 写、SFENCE.VMA/TLBI/INVLPG、
    特权/world 切换；
  - 映射变化：MemBus map/unmap/dynamic（`mapping_epoch`）、DMA/IOMMU、
    热插拔、checker/security 变化、snapshot 恢复；
  - SMC：代码页写慢路径；
  - 代码缓存失效联动：涉及取指/页表的失效同时触发对应区域代码失效/代次递增。
- 确定性 scope 单线程即时 flush；free-running MTTCG 通过每 hart 的 epoch
  检查 + 安全点/跨 hart 失效请求（TLB shootdown），快路径不查 epoch（只在
  慢路径、区域退出、安全点与 fill 时校验）。

### 5.4 多 hart 内存模型与可插拔后端

- 每 hart 独立 TLB/上下文，无共享 TLB 锁；guest RAM 是共享宿主内存，快路径
  直连依赖宿主缓存一致。
- guest 内存序由 IR 原子/fence 表达，按宿主实现：x86-64 TSO 比 RISC-V RVWMO
  强，普通访问可直接用宿主 load/store，原子/RMW 用 `lock` 前缀/宿主原子，
  fence 按 guest 语义降级；aarch64 宿主后置映射 LSE/屏障。
- 设备/DMA：MMIO 不走 fast TLB；设备访问 guest RAM 走 MemBus 同一宿主后备
  内存；可见性通过共享内存 + 显式屏障；确定性 scope 在安全点/调度边界
  串行化。
- LR/SC reservation：per-hart reservation + 共享 monitor/epoch 保证 SC 失败
  语义。
- **宿主 MMU 辅助翻译**：作为可插拔 `MemoryTranslationBackend` 预留接口，
  **v1 不实现**，等软件 TLB 版本跑通且有数据后再评估。

## 6. 区域形成、链接与分层编译

### 6.1 区域形成

- 区域 = 单入口、多基本块的 IR 函数，两类：
  - **循环区域**：自然循环（回边 target < pc，且回边计数器热）→ 整个循环体
    作为一个区域，循环内分支为内部边，回边留在区域内部；
  - **超级块/trace**：从热入口沿高频路径串多个基本块；未走分支变 guard
    侧退出，附 exit 表条目（PC/kind/state map/stub 偏移；退休数由 `retire`
    动态累计）。
- 停止/侧退出条件：间接分支（JALR/RET 等，可先目标预测 guard + miss 侧
  退出，T2 加 IC/RAS）、系统/特权指令（CSR 写、SFENCE/FENCE.I/WFI/ECALL/
  SVC/MRET/ERET 等）、可能 trap/fault 的指令边界、区域指令数或 IR 大小
  上限、预算/IRQ 安全点边界；FP/向量指令正常进 IR。
- 入口 key：`RegionKey { entry_pc, mode_word }`；mode_word 含特权/MMU 模式/
  satp 或 ASID/PMP/安全世界等影响翻译的模式位；模式变化不触发全量失效，
  旧 key 区域自然不再命中（之后按 epoch 回收）。
- **SMC 追踪**：区域记录覆盖的所有 guest 物理代码页；代码页被写 → 通过
  页→区域反向表失效该页所有区域。
- 热度与 OSR：T0 在块入口/回边维护轻量饱和计数器；回边达到阈值触发 OSR
  （按当前 GuestState 在循环头编译/进入区域，无需 deopt）；热侧退出可触发
  trace 扩展。

### 6.2 编译结果与共享代码缓存

- 每个编译区域产出：代码字节 + 入口 + exit 表（PC/kind/state map/stub
  偏移；退休数由 IR `retire` 动态计数并在 `ExitInfo.retired` 累计）+
  guest PC→代码偏移表 + 覆盖的物理代码页 + 可补丁槽位表 + 布局/ABI/编译器
  版本。
- **共享不可变区域代码缓存**：每 ISA/地址空间域共享一份（多 hart 共用）；
  每 hart 有私有快速查找缓存/ExecContext。编译完成原子发布；失效标记 +
  代次递增；所有 hart 过安全点/epoch 后延迟回收（RCU 风格）；退出槽有代次
  校验避免悬垂跳转。确定性顺序 scope 实现最简单，free-running 按同一协议
  扩展。

### 6.3 链接与调度

- 所有侧退出/慢路径/正常出口走统一 exit 桩：写 `ExitInfo`、按 dirty/state
  map 写回 GuestState，然后：
  - 正常出口（BlockEnd/直接分支）：目标区域已编译且同 mode → **原生尾跳/
    tail-jump 直接进入**（可补丁槽位：固定长度 `jmp` 或间接目标指针，原子
    更新）；否则回 runtime dispatcher 查找/编译；
  - 侧退出（guard 失败/间接 miss）：带目标 PC 回 dispatcher，按需编译并
    patch 回跳；
  - 慢路径（TLB miss/MMIO/trap）：交共享慢 helper/运行时，按 §4/§5 精确
    状态协议处理后继续或退出。
- 间接分支：每分支点小型 inline cache（目标 PC + mode → 区域入口，组相联），
  miss 回 dispatcher 解析回填；call/return 可加返回地址栈（RAS）；预测目标
  先用 guard，失败侧退出。
- 安全点/预算/中断：
  - 退休数由 IR `retire` 按路径精确维护，并在 `ExitInfo.retired` 累计；
  - 在**循环回边**和**区域出口**检查预算/IRQ/epoch：预算与 IRQ 窗口在生成
    代码里扣减/比较；耗尽/中断挂起/代次变化才回 runtime；
  - 确定性伪时间、canonical 事件/evidence/replay 只在 runtime 安全点处理；
    编译时间/后台线程不进入 guest 时间。
- runtime dispatcher：按 `(pc, mode)` 查区域快速缓存→共享缓存→触发编译或
  回 T0；负责 safepoint 同步、预算补充、中断检查、失效/epoch、统计。

### 6.4 分层编译 T0–T3

| 层 | 职责 | 说明 |
|---|---|---|
| **T0 共享 IR 解释器** | 冷代码、启动、正确性参考 | 直接执行同一套 IR；唯一语义参考，所有 ISA 共用；可做预译码/threaded 优化；维护热度与精确退休计数 |
| **T1 基线 JIT** | 热区域快速编译 | 自有 IR + x86_64 后端，关闭重优化、简单 regalloc；低编译延迟；fallback 与差分对象 |
| **T2 优化 JIT** | 热循环/热 trace | SSA 优化（常量/拷贝/DCE/GVN/循环不变量/冗余消除/条件化简/死状态写回消除）+ 更好 regalloc + 指令选择 peephole；确定性 trace 做 PGO（分支布局、间接目标、热路径内联）；后台编译、原子发布 |
| **T3 AOT/持久化缓存** | 已知镜像离线编译 + 跨运行缓存 | 同一 IR/优化器/后端离线翻译已知 ELF/text；内容哈希 key = guest 代码哈希 + mode + ISA/profile + 布局/ABI/编译器版本 + 宿主 target + 平台 hints；存 `workspace/shared/jitcache/`；加载校验哈希/版本；PGO 持久化 |

- 层级切换：T0 计数器 → 热回边触发 T1/OSR；更热/循环/PGO 命中触发 T2；
  切换无需 deopt（退出时 GuestState 即规范状态，回同 PC 用新区域继续）；
  编译在后台进行时先继续 T0/T1。
- **Tier 不变性门禁**：同一 guest 在 T0-only/T1-only/T2/AOT 下必须产出相同
  状态、校验和、canonical 事件与 replay 结果。
- T1 范围：T0 + 自有 IR + x86_64 基线区域编译、exit 表、原生尾跳补丁槽、
  直接分支链接、精确 safepoint/退休计数、共享区域缓存（先单线程/顺序 scope，
  MTTCG 后补并发发布/回收）。
- T2 范围：间接 IC/RAS、state map 精简写回、SSA 优化、后台编译、trace/
  超级块扩展、PGO；并发共享缓存回收/跨 hart 失效完善。
- T3 范围：AOT/持久化缓存 + PGO 复用。

## 7. 多 hart、多引擎调度与确定性边界

沿用已冻结的 Domain/ExecutionScope/Boundary 契约（Domain 无执行、scope
拥有调度/时间/线程、跨 scope 事件显式排序）。

### 7.1 对象所有权

```text
ExecutionScope（runtime，拥有调度/时间/线程）
  ├─ deterministic scope：顺序伪时间调度器，按 budget 驱动各 Unit
  ├─ free-running scope：per-hart worker 线程 + supervisor（observed/非回放）
  └─ host-driven scope：x86 KVM（后置）

CPU Unit（CPU 组件）
  └─ 每 hart 一个 HartExecContext
       ├─ GuestState（唯一权威状态块，CPU 组件拥有）
       ├─ per-hart Fast TLB（load/store/fetch）
       ├─ 预算/IRQ/epoch、reservation、统计
       └─ 区域快速查找/指针（指向共享区域代码缓存）

scope 内共享：不可变区域代码缓存、MemBus/宿主 RAM、设备模型与 Boundary、
             helper 注册表、区域元数据、AOT/持久化缓存
```

`ExecutionBackend`/`MttcgHart` 适配器留在 CPU 组件但保持薄；调度循环、
预算/时间、安全点同步归 runtime/共享核心。

### 7.2 deterministic scope

- 单宿主线程顺序推进（不同 hart/Unit 按调度器顺序轮转，非宿主并行）；
  这是确定性/可回放的必然选择。
- 调度器传 `exec(budget_ns)`，Unit 返回精确消耗的伪时间（1 退休指令 = 1
  模拟 ns）；预算在生成代码里按区域/回边/出口的静态退休数扣减，不是逐指令
  回 runtime。
- **时间片语义**：协作式虚拟时间片，不是宿主 OS 抢占式时间片；片内 JIT
  原生速度运行；退出只在预算耗尽/安全点/异常；退出时按 dirty/state map
  写回状态并返回精确退休数。
- **不超预算**：区域入口/回边先判断剩余预算是否够本段静态指令数；不足时退回
  T0 精确逐条执行。
- **安全点间隔不变量**：翻译保证任何无安全点代码段 ≤ 中断/预算检查窗口
  （默认参考 1024 条，可调）。
- 中断、timer、设备 hook、MMIO 副作用在 runtime 安全点按调度器顺序交付；
  canonical 事件/timeline/digest/replay 只在这里记录；证据不进逐指令热路径。
- 预算策略：调度器按“下一个待发生事件”和 quantum 取 budget，尽量让 vCPU
  连续运行到下一个事件，避免小时间片频繁回调度器。
- **层不变性**：T0/T1/T2/AOT 在相同确定性输入下必须给出相同状态、退休数、
  canonical 事件与 replay 结果。

### 7.3 free-running MTTCG scope

- 每 hart 独立宿主线程 + 私有 `HartExecContext`；**取消共享 slice budget
  锁**；supervisor 只做设备/时钟/idle/生命周期。
- 共享不可变区域代码缓存与宿主 RAM；跨 hart 失效走 epoch/安全点/失效请求
  （TLB shootdown、代码页写、模式变化），热路径不做全局同步。
- 内存序按 §5.4；时钟/定时器策略归 runtime scope：每 hart 虚拟时钟/guest
  timer 读取与 timer IRQ 注入走固定接口；WFI 停车/唤醒由 runtime 管理。
- 输出 observed/best-effort 时间线（`replayable=false`）；与 deterministic
  共用同一执行核心/IR/区域编译，仅调度/时钟/IRQ 注入不同。
- 现状说明：现有实现物理上已每 hart 一个宿主线程，但扩展受共享 MemBus 锁/
  `Arc` clone/全局 monitor/slice 预算锁与多 hart fast-TLB 禁用拖累（§1.4）；
  本架构通过 per-hart 上下文/无锁热路径解决。
- ARM 维持 D2-A：跨核内存序/litmus 验证前不暴露 `mttcg_hart`；free-running
  多 hart 先只开 RISC-V。

### 7.4 多引擎 / MMIO / 设备

- deterministic scope：MMIO/设备/其他引擎（NPU/DPU/DMA）调用经 runtime/bus
  在安全点和调度顺序中串行化；vCPU 慢路径只交给 runtime，不直接并发调用
  组件模型。
- free-running：设备/边界提供线程安全接口（队列/锁/原子）或走 supervisor；
  MMIO 热路径特化桩仅在 scope/设备保证顺序与同步时启用（§9）。
- 其他引擎以同一预算/时间接口（`ExecutionBackend::exec`/事件 hook）参与
  调度；scope 不依赖具体 CPU，CPU 不依赖具体设备；中断路由/DMA/IOMMU 归
  平台/组件；vCPU 提供每 hart IRQ pending/timer 接口与 TLB epoch 失效协议。

### 7.5 快照、失效与观测

- 快照只在 scope quiesce 的安全点：保存 GuestState + CPU cold state + 内存 +
  设备/scope 状态；TLB、区域快速查找、chain/IC、epoch 等派生状态不保存，
  恢复时清空/重建（代码缓存按内容哈希校验后可复用）。snapshot resume 是独立
  指标，单独报告，不计入 §1.4 的 warm boot/P0 门禁。
- 热插拔/电源/domain 生命周期触发 hart 停止、epoch 失效和安全点同步；不改
  Domain 无执行、scope 拥有时间的契约。
- 统计（per-hart + scope）：退休数、预算耗尽、safepoint、中断交付、TLB
  失效、区域退出原因、tier 切换、多 hart 等待/idle；不影响证据/回放。

## 8. 多 ISA 前端契约与宿主后端接口

### 8.1 前端契约（薄 ISA 前端）

前端只经共享 IR builder 与共享契约输出内容，MUST NOT 做宿主指令选择/编码、
区域形成/链接/调度、TLB 表管理（只提供 fill 内容与 walk/fault 钩子）、状态
同步/写回、tiering/AOT 缓存，MUST NOT 依赖任何后端或 Cranelift 类型（适用于
新 vCPU 前端；legacy JIT 退役前由 §8.3 allowlist 豁免）。

- **`GuestIsa`**：ISA 名称/ABI 版本、CPU profile/扩展集合、支持模式、
  `mode_word` 编码规则（特权/MMU 模式/ASID 上下文/world 等影响翻译与 TLB
  的位）。
- **`GuestLayout`**：canonical GuestState 的槽描述（GPR/FP/向量/PC/flags/
  mode/热 CSR/reservation/exit 字段）、宽度/偏移/别名、dirty 规则、layout
  version/hash。
- **翻译/IR lowering**：给定 `(pc, mode)` 解码并 lower 到共享 IR（多块、
  分支、guard 侧退出、guest 访存/原子/fence、retire/safepoint、helper call、
  trap/exit）；返回块边界与控制流元数据供共享区域形成。
- **`MemoryOps`**：MMU 页表 walk/翻译、TLB fill 内容（页大小/权限/world/
  PMP 校验结果/MMIO 标记）、fault cause/tval 映射、内存序/fence/原子语义、
  取指边界与失效粒度（SFENCE/TLBI 等价物）。
- **`SystemOps`**：CSR/SysReg 读写语义、特权切换、trap 进入/返回、中断
  pending/take、WFI/halt、timer/clock 读取；mode/权限变化的失效通知。
- **Helper 注册**：arch helper 符号（pure/stateful），声明参数/返回值、
  读写 state slots、effect/fault 属性；共享慢路径 helper 由前端提供 fault/
  trap 映射。
- **退出映射**：共享基础 exit 区间 + arch 保留区间；arch exit handler 负责
  架构级退出语义（CSR 写、ECALL/MRET、WFI 等）。
- **T0 唯一语义源**：前端只负责 decode → IR lowering；T0 由共享 IR 解释器
  执行，T1/T2/AOT 消费同一 IR；复杂/系统语义通过 helper call/SystemOps 钩子
  实现（所有层共用同一 Rust helper）。前端不另写解释器或 JIT，避免多套语义
  与分叉。

### 8.2 宿主后端接口（x86_64 先做）

- **`HostBackend` 接口**：
  - `compile_region(ir, metadata) -> CompiledRegion { entry, code, exit/stub
    table, patch slots, pc_map, code_pages, layout/abi version }`
  - `patch_slot(handle, target_entry) / patch_ic(...)`
  - `capabilities()`（GPR 数、flags/条件码、非对齐、原子宽度、fence、
    SIMD/AVX/AES/SHA/BMI 等）
  - 代码内存分配（W^X/双映射）、指令缓存（x86 no-op）
  - 调试用 `disassemble`（可用 objdump/iced-x86 做 dev 工具）
  - 可选 `serialize/deserialize` 给 T3 持久化缓存
- **ABI**：区域入口 `(state_ptr, ctx_ptr)` 放固定参数寄存器（SysV rdi/rsi
  起步；内部可自定义但角色化）；helper 调用用 SysV C ABI；callee-saved/栈帧/
  溢出约定由后端负责；退出槽支持 tail-jump（固定长度补丁槽或间接目标指针，
  原子更新）。
- **后端负责**：IR 降级（含 `g.load/g.store` → 内联 TLB 快路径 + 慢桩）、
  指令选择、regalloc、栈帧/溢出、exit 桩、状态写回/state map 物化、PC map、
  代码布局；共享引擎按后端给出的槽位元数据做链接/失效。
- **MUST NOT 知道 guest ISA**：不引用前端 ISA 类型；宿主特化只在后端。
- **x86_64 分级**：
  - **T1 基线（明确子集）**：整数 ALU、移位/旋转、乘除（可先 helper）、
    比较/条件码、分支/调用/返回、栈、`lea`、`movzx/movsx`、8/16/32/64 位
    load/store、REX/ModRM/SIB、简单 regalloc；不含 SSE/AVX、内联原子、BMI。
    FP/原子/特殊指令先走 helper；状态槽/exit/safepoint/访存快路径按 §4/§5/
    §6 模板。宿主环境仍以 x86-64 + SSE2 为基线，但 T1 生成代码自身不发射
    SSE/AVX 指令。
  - **T2 优化（分族独立工作包）**：每族作为独立 WP，带 CPUID 特性变体、
    objdump/iced-x86 字节级差分 + T0↔T1/T2 对拍后合入：1) flags 融合
    （icmp+brif/select→宿主 flags）与寻址模式/内存操作数；2) 内联 aligned
    原子（lock xadd/cmpxchg）；3) 宿主标量 FP（SSE2）+ 惰性 fflags；
    4) bitmanip；5) SIMD/AVX、AES/SHA/PCLMUL 各自独立 WP；另有更好
    regalloc。AOT key 包含宿主特性变体。
- **Encoder**：自写最小 x86-64 encoder（label/fixup/补丁槽/固定布局），
  T1 仅覆盖上面的 T1 子集，T2 按族扩展；每族用 objdump/iced-x86 做字节级
  差分并配 T0↔T1/T2 对拍后合入；第三方 encoder 不进热路径。
- **aarch64 宿主后端后置**；IR/ABI/后端接口不泄漏 x86 细节。

### 8.3 门禁与完成定义

- **静态依赖门禁（新 vCPU 路径硬门禁 + 过渡期 allowlist）**：新共享核心位于
  `foundation/rhetsim-vcpu`（模块 `abi/ir/interp/emit/engine/runtime/tlb/
  host_backends/cache`），不得依赖 Cranelift/`rhetsim-tcg`/具体宿主类型；
  `cargo tree -p rhetsim-vcpu` 必须无任何 `cranelift-*`；`foundation/rhetsim-tcg`
  保留为 legacy 旧 JIT 依赖并冻结（不新增模块，与 `rhetsim-vcpu` 双向不
  依赖）。新 vCPU 的 CPU 前端模块禁止 import 后端/Cranelift/具体宿主类型；
  后端禁止引用 guest ISA 模块。过渡期 CPU 组件 Cargo 仍含 legacy Cranelift
  依赖，用“新模块路径 import 扫描 + legacy allowlist（模拟器仓库
  `scripts/legacy-cranelift-allowlist.txt`）”过渡：allowlist 显式列出旧 JIT
  路径（至少 `components/cpu/rhetsim-cpu-riscv/src/engine/jit/`、
  `components/cpu/rhetsim-cpu-arm/src/engine/jit/`、`foundation/rhetsim-tcg`
  现役 Cranelift 适配文件），allowlist 内只许 bugfix、不得新增依赖/路径；
  旧 JIT 退役后删除 allowlist/Cranelift 依赖，并对 `cargo tree -p
  rhetsim-cpu-*` 执行全量硬门禁（退役条件见 §10.4）。
- **语义裁决与差异台账（S0/S1）**：裁决优先级：1) guest 架构规范/平台契约 +
  ISA compliance/Spike difftest 是最高权威；旧路径违反规范的按旧路径 bug
  处理并记入 `vcpu-difftest-ledger`；2) 规范未定义/实现定义细节（WARL 选择、
  未定义 trap 优先级、既成事件/伪时间顺序等）在 G1 前以旧路径为兼容基线，
  差异必须进台账并分类（规范差异/实现定义/新核心 bug），附规范引用或旧行为
  依据；未解释差异 = 0 才能过 G1（按 ISA 分别计算）；3) G1 后以 T0 为权威，
  旧路径只作回退，退役后 T0 唯一语义源。
- **ABI 契约门禁**：S0.1 冻结的 `mode_word` 位定义与各 ISA 映射规则、
  FastTlbEntry tag/flags 位域、flush/失效触发矩阵、代码页反向索引、exit 表/
  state map 格式、ExitInfo/HelperContext/GuestLayout 编码与版本，全部由
  [`vcpu-contracts/`](vcpu-contracts/README.md) 正文与 `vectors/` 测试向量
  定义，并由 `vcpu-abi-conformance` 测试套件覆盖，作为 S0 门禁。
- **第二 ISA 前置夹具**：S1/S2 必须增加轻量合成第二 ISA fixture（不同寄存器
  数/宽度、定长/变长取指、条件码模型、最小 MemoryOps/SystemOps）和最小
  AArch64 lowering fixture；S1 跑通共享 IR/T0/GuestLayout，S2 跑通 T1/TLB，
  提前暴露 RISC-V 形状假设；S5 再做完整 AArch64 前端接入。
- IR verifier + T0 对拍 T1/T2/AOT；tier 不变性（状态/校验和/canonical 事件/
  replay）。
- 每 ISA 必备测试：ISA compliance、difftest（RISC-V Spike/AArch64 既有）、
  异常/CSR/trap/中断/WFI、TLB 失效/SMC、多 hart（若支持）、性能基线。
- 新 ISA 完成定义：只改该 CPU 组件 + profile/boot 资产 + 测试，不改共享 IR/
  区域/引擎/TLB/T0/后端；如果必须扩展契约，单独评审。

## 9. 平台特化 hints、MMIO 与组件边界

- **`PlatformHints`**：ISA 无关、类型化、带版本/hash，由 realize/scope 绑定
  产生，来源 manifest/realizer + 组件自声明能力；realizer 校验（地址重叠、
  宽度、设备 id、scope 兼容性），失败回退通用慢路径：
  - RAM 区域：`base_pa/size`、宿主后备指针/addend、是否允许 direct、最大页
    粒度（4K/2M/1G）、只读 ROM 标记；
  - MMIO 窗口：`base_pa/size`、合法访问宽度、对应组件/设备 unit 或边界能力、
    `fast_stub` 能力、线程/时间属性（同步有界、线程安全、时间无关）；
  - 保护/检查状态：MPU/PMP/安全世界、checker/watchpoint、动态映射、
    DMA/IOMMU 等通用能力位（具体语义由 ISA 前端/引擎解释；平台层不按 ISA/
    CPU 类型分派，CPU-MOD-B 不变）；
  - IRQ/timer/hart 拓扑、唤醒源；scope/观测约束（deterministic/free-running、
    evidence/trace 开关、单 hart 独占等）。
- **默认慢路径（T1 唯一路径）**：guest 访存未命中普通 RAM fast TLB →
  共享慢桩（精确状态写回 + 退出信息）→ runtime/MemBus/Boundary → 组件/设备
  模型。MMIO/设备寄存器永不进 fast TLB（除满足 hint 的只读 ROM 可缓存读）；
  动态映射/hotplug/checker/安全世界/DMA/IOMMU 永远走 MemBus/Boundary。
- **T2 平台特化（受 guard 约束）**：
  - MMIO 专用退出桩：按 hints + 组件 `DirectMmio` capability 为已知窗口生成
    直接调用组件快路径的 stub；仅当设备同步、有界、时间无关；确定性 scope
    在同线程/scheduler 顺序内调用，free-running 要求线程安全；观测/evidence/
    trace 关闭或仍经共享 `MmioOp` 钩子产生 canonical 事件（开启观测/checker
    时回退慢路径）；精确状态退出且跨 fence 不被重排；
  - ROM 缓存：只读 ROM 可填只读 4K TLB 表项；超页 TLB 留待 v1 后契约版本
    单独设计（v1 Fast TLB 只做 4K，`tlb.md` §2.1）；
  - 无检查变体：平台声明无 PMP/无安全世界/无 checker 时生成去掉对应检查的
    region 变体；key 含 hint hash + mode word；guest 写入相关状态或平台变化
    时切回通用变体/失效；
  - 中断/定时器特化：按 hints 的 PLIC/CLINT 映射减少通用查询，pending/take
    逻辑仍归组件，IRQ pending 在 safepoint 被检查。
- **语义等价与失效**：同一 guest 开/关 hints 的校验和、canonical 事件、
  replay、tier 不变性一致；hints 变化（hotplug、动态 map/unmap、PMP/安全
  世界切换、checker 挂载）触发 `mapping_epoch`/hint 版本递增，失效 TLB、
  区域变体与 MMIO stub。
- **组件边界**：CPU/vCPU 核心只依赖 MemBus/Boundary/IrqRouter 既有契约和
  通用能力 trait（如 `DirectMmio`），不引用具体设备类型；插件/IP 同样适用；
  设备模型拥有寄存器状态/副作用/中断触发，stub 只替换总线分派/地址解码；
  DMA/IOMMU/设备到 RAM 访问仍走 MemBus/IOMMU。

## 10. 迁移与落地门禁

### 10.1 总体策略

- 从零新核心**并行新增**（`foundation/rhetsim-vcpu` + CPU 前端新路径），用
  配置/开关选择；旧解释器/JIT（含 legacy `foundation/rhetsim-tcg`）在过渡期
  保留兜底与对拍；新核心通过 G1 后再切默认，然后退役旧 JIT（T0 共享 IR
  解释器成为唯一解释器）。
- **语义裁决与差异台账**：S0.3 冻结 `vcpu-difftest-ledger` 模板与裁决规则
  （§8.3）；规范/compliance/Spike difftest 最高权威；规范未定义/实现定义
  细节在 G1 前以旧路径为兼容基线，所有差异分类记录；G1 前按 ISA 未解释差异
  = 0；G1 后 T0 权威，退役后 T0 唯一语义源。
- 不整块重写大爆炸：每阶段独立分支、独立验证、可回退；按 git-workflow
  从最新 `dev` 建任务分支，不叠加未合并分支。
- 先语义正确后性能；先 RISC-V 后第二 ISA 验证；先单 hart 后多 hart；
  aarch64 宿主后端后置。QEMU 只作外部基准。
- **过渡期旧/新路径维护边界**：
  - 旧 V2 JIT/解释器冻结：只做 bugfix/正确性/安全修复，不做新优化和新功能；
    新功能/性能只进新核心。
  - 新核心语义唯一来源是 T0 共享 IR 解释器；旧解释器/旧路径在 G1 前保留为
    差分 oracle（退役条件见 §10.4）。
  - 可复用的底层 Rust 模块（decode/MMU/PMP/CSR/FP math 等）按模块审计后抽到
    共享层并配 parity 测试，不能复制两份；旧 JIT 的 Cranelift 发射代码不做
    共享。
  - 旧 JIT 退役条件：G1 后稳定一个周期且经确认；随后删除 legacy Cranelift
    allowlist 与 CPU 组件 Cranelift 依赖、对 `cargo tree -p rhetsim-cpu-*`
    执行全量依赖门禁（§8.3），并删除/归档 legacy `foundation/rhetsim-tcg`。

### 10.2 阶段划分

| 阶段 | 内容 | 退出/门禁 |
|---|---|---|
| **S0 架构契约冻结** | 固化本架构文档 + ADR；S0.1 交付可测试契约（正文见 [`vcpu-contracts/`](vcpu-contracts/README.md)、测试向量见 `vcpu-contracts/vectors/`）：IR 规范/verifier、`mode_word` 位定义与各 ISA 映射规则、GuestLayout/State/HelperContext/ExitInfo 编码与版本、FastTlbEntry tag/flags 位域、flush/失效触发矩阵、代码页反向索引结构/生命周期/失效协议、exit 表/state map 二进制与物化规则、HostBackend trait、PlatformHints 类型、`vcpu-abi-conformance` 套件；S0.2 新建 `foundation/rhetsim-vcpu` 共享核心骨架 + 静态依赖门禁（`cargo tree -p rhetsim-vcpu` 无 `cranelift-*`、与 `rhetsim-tcg` 双向不依赖；`rhetsim-tcg` 冻结 legacy；CPU 新前端 import 扫描 + legacy allowlist `scripts/legacy-cranelift-allowlist.txt`；后端禁依赖 guest ISA；同步模拟器 `docs/architecture/layering.md`）；S0.3 定义 `vcpu-difftest-ledger` 模板与语义裁决规则 | 文档评审通过；`vcpu-abi-conformance` 作为 S0 门禁；`cargo tree -p rhetsim-vcpu`/allowlist 门禁通过；台账规则评审通过；不改变现有行为 |
| **S1 自有 IR + T0 共享 IR 解释器 + RISC-V 前端** | 多块 SSA IR、verifier/dump、共享 IR 解释器（T0）、RISC-V decode→IR、GuestState/GuestLayout、MemoryOps/SystemOps 钩子与 MemBus 慢路径、trap/CSR/中断；合成第二 ISA fixture + 最小 AArch64 lowering fixture 跑通 IR/T0/GuestLayout；建立并维护 `vcpu-difftest-ledger` | RISC-V `test isa` 171/171、Spike difftest、T0 启动 Linux 到 `INIT_OK`、校验和不变；第二 ISA fixture 通过；差异全部入台账并分类；旧路径仍默认 |
| **S2 x86_64 encoder + 自有后端 T1** | 自写最小 x86-64 encoder（T1 子集：整数 ALU/移位/旋转/乘除（可 helper）/比较/分支/调用/返回/栈/lea/movzx/movsx/8-64 位 load-store/REX·ModRM·SIB；label/fixup/补丁槽，dev 对照 objdump/iced-x86）、T1 基线后端（简单 regalloc、整数/控制流/状态槽/helper ABI、访存快 TLB 内联+慢桩、exit/safepoint、可补丁尾跳）、最小区域缓存/dispatcher；开关启用 T1；**最小垂直切片门 VS**（见计划 §3.1） | T0 vs T1 差分测试、boot/校验和；第二 ISA fixture 跑通 T1/TLB；T1 性能基线；VS 记录 intbench 子集/boot 指标并给出 S3–S4 go/no-go |
| **S3 访存/TLB 完整协议与精确异常** | per-hart load/store/fetch TLB、fill 整页校验、代码页不进写 TLB（SMC）、epoch/代次失效、原子/fence/非对齐/跨页慢路径、精确状态/state map | TLB 失效/权限/PMP/安全世界/checker/动态 map/hotplug/SMC/跨页/非对齐负向测试；ISA/difftest/boot 全过 |
| **S4 区域形成、链接、共享缓存、安全点与确定性 scope** | 自然循环 + 超级块/trace、回边 OSR、共享不可变区域缓存 + per-hart 上下文、可补丁尾跳链接、IC/RAS、exit 表/state map、预算/IRQ/epoch 精确安全点、deterministic scope 调度集成；**默认切换门禁 G1** | 确定性/replay/evidence 一致、预算精确性（含极小预算）、T0/T1 tier 不变性；G1：新路径行为/性能与旧基线不回退；记录 T1 基线（对比 QEMU 与旧 V2.3，仅记录、不设比例硬门禁）；`vcpu-difftest-ledger` 未解释差异 = 0（按 ISA）；G1 经确认后切默认，旧路径保留回退开关，稳定周期确认后退役旧 JIT 并移除 allowlist（§8.3/§10.4） |
| **S5 第二 ISA（AArch64）接入验证** | ARM/AArch64 完整前端按契约接入（decode→IR、GuestLayout、MemoryOps/SystemOps/helpers；S1/S2 合成 fixture + 最小 AArch64 lowering 已提前验证契约），共享核心不改（除非契约扩展评审）；x86_64 宿主验证 | ARM 测试/boot/ISA compliance/差分；证明契约不是 RISC-V 形状的 |
| **S6 T2 优化层 + 后台编译 + PGO** | SSA 优化 pass、更好 regalloc、后台编译、确定性 trace PGO；T2 分族独立 WP：flags 融合/寻址模式、aligned 原子、标量 SSE2 FP+惰性 fflags、bitmanip、SIMD/AVX/AES/SHA/PCLMUL（各含 CPUID 变体 + objdump/iced-x86 字节差分 + T0↔T1/T2 对拍）；按热度切 T2 | **分步检查点**（同会话中位比值，暂定 ≤2× QEMU → ≤1.5× QEMU → 最终 **P1 ≤1× QEMU** 追平/超越，数值 T1 实测后确认，不达标停在该检查点重评估）；tier 不变性；全正确性门禁 |
| **S7 T3 AOT/持久化缓存 + 平台特化** | 已知 ELF text 离线编译、`workspace/shared/jitcache/` 内容哈希校验缓存、PGO 持久化、MMIO 直接桩/ROM 缓存/无检查变体（超页 TLB 留待 v1 后契约扩展；带 guard/epoch 失效） | **P0 门禁**：warm boot `boot_work` 同会话中位比值 ≤1.0（§1.4.1：全新进程 + 持久化 AOT 实际命中，非 snapshot；QEMU `boot_work` 参考待 S0 冻结；`boot_total` 1.43 s 仅参考/诊断）；cold boot `boot_work` 目标；缓存命中/fallback 校验；hint 开/关语义等价/失效测试；snapshot resume 单独记录 |
| **S8 多 hart free-running MTTCG + 多引擎** | per-hart 宿主线程/ExecContext、取消共享预算锁、epoch 跨 hart 失效/TLB shootdown、线程安全设备边界、WFI/时钟、多引擎调度与 MMIO 串行化 | **P2 门禁**：8 hart 扩展比 ≥ 同会话 QEMU multi 的 8 hart 扩展比（参考 4.10×）且 8 hart 绝对聚合吞吐 > 同会话 QEMU；2/4/8 hart 无负扩展；确定性 scope 开销 B7 =（deterministic / free-running 单 hart loop 中位比值 - 1）≤5%；atomics/litmus/SMP boot |
| **S9 aarch64 宿主后端（后置）+ P3 语义负载** | 自研 aarch64 后端（同 IR/ABI）；FP/向量/加密特化与异构场景（按产品路线） | 跨宿主正确性；对应专用性能门禁 |

依赖：S1→S2→S3→S4 为主线；S1/S2 完成后先过最小垂直切片门 VS（计划 §3.1），
不通过不进入 S3/S4 大规模投入；S4 后可并行 S5/S6/S8 中互不依赖的部分（S8 也
可在 S3 后开始）；S6 完成 P1 门禁，S7 完成 P0 门禁，S8 完成 P2 门禁；S9
最后。

### 10.3 门禁矩阵

- **正确性**（每阶段）：IR verifier；T0/T1/T2/AOT 差分与 tier 不变性；
  `vcpu-abi-conformance`（S0 起）；S1/S2 合成第二 ISA fixture + 最小 AArch64
  lowering fixture；RISC-V ISA compliance 171/171 + Spike difftest；AArch64
  既有套件；boot matrix；SMP/MTTCG atomics/litmus；snapshot/restore；确定性
  replay/evidence digest；校验和；TLB/权限/SMC 负向测试；静态门禁
  （`cargo tree -p rhetsim-vcpu` 无 Cranelift；新 vCPU 前端/共享核心禁止依赖
  后端/encoder；后端禁止依赖 guest ISA；legacy allowlist 之外无 Cranelift
  依赖）；`vcpu-difftest-ledger` 未解释差异 = 0（G1，按 ISA）。
- **性能**：冻结协议见 §1.4.1（`boot_work`/`boot_total`、同会话交替比值、
  QEMU 参数、AOT 命中校验等）；G1 记录 T1 基线、不设比例硬门禁；S6 分步
  检查点（同会话中位比值 ≤2×→≤1.5×→≤1× QEMU，T1 实测后确认）；P1/P0/P2
  门禁按 §10.2；记录 compile_ms、区域/IC/TLB/safepoint 统计。
- **性能基准集**：`rhetsim-bench` 10M 单 hart/多 hart、boot-to-init（冷/
  热，`boot_work` 主 / `boot_total` 参考）、后续 P3 FP/向量/加密、MMIO/异构；
  QEMU 对照配置固定。
- G1 之前旧路径保持默认；可配置开关切回旧路径；每阶段可独立回退。

### 10.4 风险与回退

- 每阶段先跑 T0 参考语义再上 JIT；不允许“先优化后补正确性”。
- 旧 JIT/旧解释器冻结为 bugfix/正确性/安全修复（§10.1），在 G1 后稳定一个
  周期且经确认后退役；退役后删除 legacy Cranelift allowlist 与 CPU 组件
  Cranelift 依赖、对 `cargo tree -p rhetsim-cpu-*` 执行全量依赖门禁，并删除/
  归档 legacy `foundation/rhetsim-tcg`，T0 IR 解释器成为唯一语义源；ARM 仍
  遵守 D2-A。
- 基准/QEMU 构建只作外部验证，不进生产路径。

## 11. 待落地调参项（非架构决策）

以下按 profile 数据定默认值，不在本次架构讨论冻结：区域大小上限、热度与
OSR 阈值、T1/T2 切换阈值、IC 路数、RAS 深度、TLB 表大小/组相联度、预算/
IRQ 检查窗口（默认参考 1024 指令）、后台编译线程数、持久化缓存默认开关与
安全策略、MMIO 直接桩启用条件参数。

## 12. 参考与历史测量材料

- 2026-12-26 QEMU vs RhetSim 对比与 JIT V2 结果：`workspace/shared/bench/
  qemu-vs-rhetsim/`（`REPORT.md`、`QEMU_VS_RHETSIM_COMPARISON.md`、
  `FASTTLB_AB.md`、`TB_DISPATCH_E0_E1.md`、`V2_0_RESULTS.md`、
  `V2_1_RESULTS.md`、`V2_2_RESULTS.md`、`run_bench.py`；gitignored）。
- QEMU 参考源码/构建：`/home/leo/leo/workspace/qemu-11.2.0`
  （`build/qemu-system-riscv64`）。
- 当前实现基线：`rhetsim` 分支/提交与平台 `env/versions.toml` pin；
  本文架构不沿用现有实现的约束。
