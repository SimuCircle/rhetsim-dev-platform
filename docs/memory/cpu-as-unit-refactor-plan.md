---
name: cpu-as-unit-refactor-plan
description: CPU as complex Unit refactor plan
status: completed
metadata:
  type: project
---

# CPU as complex Unit：平台契约与 P0–P3 重构设计

**记录日期：** 2026-12-18
**对象：** `repos/rhetsim` pin `5ad37f3`，`rhetsim-dev-platform` 当前 `main`
**状态：** P0/P1/P2/P3 已完成；D2（cpu-arm）与 D3（门禁/夹具/回归）已于
2026-12-19 收口，证据见 `d2-cpu-arm-closeout.md` 与 `d3-closeout.md`。

本文整理多轮讨论中的结论：对当前模拟器的客观评估、目标抽象（CPU 是
更复杂的 Unit、平台不含架构特化）、当前差距，以及 P0–P3 重构清单与
逐层设计。相关评审背景见 [[simulator-review-2026-12-18]]、
[[simulator-architecture-code-review-2026-12-18]]、
[[post-review-work-plan-2026-12-18]]，以及更早的
[[code-architecture-review-2026-12-17]]、[[source-review-2026-12-17]]。

---

## 1. 目标与原则

用户的核心目标：

1. **平台是通用引擎**：manifest 解析/校验/展开、组件 catalog 与生命周期、
   realizer、总线/边界、调度/时钟、boot 资产管道、证据/checker。平台不
   知道具体 CPU、具体架构或具体设备 kind。
2. **已有组件拼新 SoC → 只写 manifest**，不改平台代码。
3. **新增 CPU type → 只写组件 crate**：前端指令解码/翻译 + CPU 架构状态/
   执行/MMU/异常等架构代码 + 组件注册与元数据；不需要修改
   `simulator/`、`foundation/`（架构契约部分）或 `entry/` 平台代码。
4. **CPU 就是一个更复杂的 Unit**：CPU 的复杂度封在组件内部，对外和普通
   Unit 一样通过能力（capability）与契约（trait）接入平台；平台不认
   “CPU” 这个品类，也不按 kind/架构分支。

判断标准不是代码量或 crate 数（模拟器复杂度是硬件建模本身带来的），
而是：**平台层是否还出现具体组件/架构的名字、类型或枚举**。

### 1.1 共同 vs 架构独立

以 ARM 和 RISC-V 为例，按“平台只认 Unit 契约、架构语义归组件”的划分：

**共同（平台/foundation 契约）**
- Unit 生命周期与接入面：组件注册、配置解析/校验、capability 声明、复位、
  暂停/恢复、电源/热插拔；
- 内存主端口：`GuestMem`/`MemTarget`/`MemBus`、访问类型与访问异常回报；
- 中断端口：外部中断注入/响应、IPI、timer 事件；控制器本身是独立组件；
- 时钟/调度契约：时间片、tick、确定性运行 vs FreeRunning/KVM、MTTCG
  hart 执行句柄；
- 可观测/调试契约：trace、metrics、证据、halt/step/断点、寄存器/内存
  读写、反汇编钩子；
- 执行引擎框架：通用执行驱动循环、共享 JIT 基础设施（如 `rhetsim-tcg`
  的 IR、TB cache、Cranelift host backend）、解释器骨架；
- 启动管道：平台统一加载 boot 资产、digest、`BootContext`、通用
  `BootProtocol` 流程；
- 系统描述生成管道/容器：DTB 写入器、ACPI 表容器；
- profile 描述框架与 ModelDesc/证据声明方式；
- 异常/MMU/Timer 等只共享 trait 和结果类型，不共享语义实现。

**架构独立（留在组件内部）**
- 指令集：编码、译码、语义、扩展体系（RISC-V RV64IMAC/RVV/T-Head vs
  AArch64 条件标志/NEON/SVE/AArch32 等）；
- 架构状态：寄存器、CSR/系统寄存器、特权级；
- 异常/特权/陷出模型：RISC-V M/S/U、trap delegation、SBI vs ARM EL0–EL3、
  向量表/ESR/ERET；
- MMU：RISC-V Sv39/48/57、PMP vs ARM VMSAv8-64 Stage1/2、TCR/TTBR；
- 中断/定时器语义：PLIC/CLINT/SBI vs GICv3/PPI/SGI/Generic Timer、PSCI；
- 启动协议与固件约定：OpenSBI/Linux 移交 vs ARM Linux Image、spin-table/
  PSCI、ATF/EL3；系统描述内容（DTB 属性/ACPI 表）各自实现；
- JIT 前端 lowering（指令→IR、TB 切分、内存序/原子语义）；host codegen
  共享；
- profile 表、性能模型、PMU 事件、反汇编。

---

## 2. 对当前模拟器状态的评估（`5ad37f3` 快照）

### 2.1 支持的功能：平台级覆盖很宽，定位是“功能 + 粗粒度时序”

**真实打通**
- RISC-V：RV64 多 profile（rv64imac、rv64-advanced、U74、C908 等），
  解释器 + Cranelift JIT，1/2/4/8 hart，4/8 hart 可选 MTTCG + 虚拟时钟；
  OpenSBI + Linux 完整启动，含 PLIC/CLINT/SSTC、RVV 子集、位操作/T-Head。
- x86-64：KVM 后端启动 Linux bzImage/flat，ACPI、PCIe root complex、现代
  virtio-pci（blk/net/console/rng）、MSI-X/INTx、raw/qcow2、socket/TAP。
- 异构与虚拟化：PCIe endpoint 内嵌 4-hart RISC-V SoC 独立启动 Linux；
  virtio-iommu/VIOT、SR-IOV PF/VF、per-VF IOMMU、vDPA 路径；热插拔 slot
  与 guest pciehp 端到端。
- 设备面：8 类总线、PLIC/CLINT/GICv3、UART、I2C、mailbox、SDHCI、DMA、
  virtio 全家、K230 媒体/misc、NPU/DPU/KPU/AI2D/GPGPU 加速器模型。
- 工程设施：分层 manifest、插件 ABI、IP 包/conformance、hotplug、
  evidence/checker/replay/digest、JSON monitor/QMP、CLI 统一入口。

**边界与短板**
- 时序是事务/事件级 + ns 虚拟时钟，不是 cycle-accurate；缓存/流水线微架构
  基本不建模；QoS 只在边界 DMA 事务生效，跨域 MMIO 未接。
- x86 完全依赖宿主 KVM，无软件 x86 CPU；无 KVM 环境跑不了 x86。
- ARM 有 CPU 模型和 GICv3，但没有与 RISC-V/x86 对等的端到端启动验收，
  成熟度明显低一档。
- GPGPU 是功能级 SIMT 原型，无 PCIe 端到端和软件栈；CXL/一致性数据面和
  外部模拟器适配仍是声明/loopback。
- 外部资产类测试（difftest、ISA compliance、dpu child）缺环境时会跳过，
  覆盖不如单元测试扎实。

结论：它定位是**异构平台 bring-up 与软件验证模拟器**，不是性能模拟器或
RTL 替代品；在这个定位内功能完成度相当高。

### 2.2 架构：概念模型清晰自洽，但偏重、仍有工程妥协

**优点**
- 分层干净：`foundation` → `simulator` → `components` → `entry`，有脚本
  强制依赖方向。
- 统一硬件抽象：Domain / ExecutionScope / Boundary、8 类总线、DmaPort/
  IOMMU 安全边界、Composite child domain、BootSequencer、clock domain +
  timeline/SyncBus/TimingCoordinator。
- 控制流收口到 `Request → MachineProvider → execute`，确定性/真机模式
  边界清楚；manifest authoring units/buses → expanded domains/boundaries/
  scopes。
- 契约意识强：组件自注册 + exactly-once 校验、ModelDesc/ModelEvidence/
  Tolerance、checker/evidence 流水线、插件 ABI 校验、锁 poisoning 恢复。
- A2 cross-model、A3 QoS、kind 元数据化已进入运行时（见 `5ad37f3` 前后的
  commits）。

**要打折扣的**
- 抽象体量偏大：69 个 workspace crate、约 13.9 万行生产源码（去除测试
  模块）；新人理解 manifest→realizer→runtime→control 整条链成本不低。
- “一切声明式”尚未完全成立：machine 策略仍集中在 `control/providers.rs`、
  `manifest_overrides.rs`；`--kpu-model`/`--ai2d-model` 等仍有 kind 知识；
  加新 machine 仍需碰策略层。
- boot 与 free-running 已收敛但仍是两套适配，历史兼容路径有残留。
- 精度模型与抽象承诺有落差：clock domain/QoS/coherence 有接口，但实际
  推进只有粗粒度虚拟时钟和少数 timed adapter，coherence 只是接口声明。
- 组件粒度不统一：部分组件是标准 kit 声明式单元，CPU/加速器则是大块
  手写状态机，绕开部分 kit 抽象。

### 2.3 代码框架：工程质量中上，结构合理性不均

**客观数据（生产源码）**
- 69 个 workspace crate，约 13.9 万行；
- `unsafe` 约 259 个 token，集中在 plugin-host/plugin/ABI、virtio-net
  user、JIT 和 CPU 少数文件；对需要 JIT/FFI 的模拟器这个量很低；
- 热点文件：`kpu-model-api/src/isa/table.rs` 3164 行、
  `accel-kpu/src/vm.rs` 2757、`pci/lib.rs` 2530、
  `accel-dpu/lib.rs` 2169、`cpu-riscv/src/cpu.rs` 1796、
  `cpu-arm/src/cpu.rs` 1488、`kit/src/class.rs` 1408、
  `control/src/providers.rs` 1406、`realizer/realizer.rs` 1371、
  `cpu-riscv/src/frontend/jit.rs` 1357。

**优点**
- Rust 类型系统和 trait 边界用得住；`GuestMem`/`MemTarget`/`IrqSink`/
  `DmaPort`/`Boundary` 等接口干净；错误类型统一；`ComponentConfig` +
  反序列化校验；`RegisterBank`/helper 减少样板。
- 注册与校验机制可靠：ComponentClass 静态+运行时 exactly-once、
  conformance crate、模型证据门禁、插件结构大小/指针/长度上限检查。
- 工程门禁完整：fmt、clippy、layer/component 依赖检查、workspace 测试、
  boot/coverage 脚本接入 CI。
- 大部分组件风格一致、注释和文档密度高，RISC-V CPU 单测 4000+ 行，还有
  Spike difftest/ISA compliance。

**缺点**
- 热点文件依然巨（见上）；核心 CPU/加速器/PCI 仍是单体大模块。
- API 卫生一般：大量 `rhetsim_kit::rhetsim_core::...` 深层路径、40 处
  `too_many_arguments`、若干 `#[allow]`。
- unsafe 安全论证不足：`SAFETY` 注释覆盖不够；`RhStr::to_str` 仍返回
  `&'static str` 这类易悬垂签名；JIT/KVM unsafe 不变式主要靠约定。
- 并发面复杂（MTTCG 线程、锁 poisoning、工作时钟同步），测试以单元和启动
  回归为主，缺少系统性并发压力/模型检验。
- 测试结构不均衡：CPU/加速器测试厚，设备模型多为定向单测 + 启动冒烟，
  缺少统一 golden model；部分集成测试依赖外部资产会静默跳过。

### 2.4 “当前不是最终状态”：过渡项 vs 设计选择

**属于过程状态（会随 P0–P3 和后续工作消掉）**
- 插件 ABI unsafe 生命周期与 `SAFETY` 覆盖（原 11 步计划第 11 步）；
- 热点文件继续拆、legacy 路径与 API 清理；
- ARM 端到端、GPGPU 的 PCIe 集成、QoS 跨域 MMIO、CXL/一致性、外部模拟器
  适配等路线图项；
- P3/P4 发布工程、P7 性能实验。

**属于设计选择（不会因“走到最终状态”自动消失）**
- 功能级 + 粗粒度时序的定位（除非明确增加 cycle-level 精度层）；
- x86 走 KVM 的独立性与可移植性取舍；
- 框架重量（69 crate、多层 manifest/realizer/runtime/control）；
- machine 策略留在 `control/providers` 的阶段 0 决策；
- Rust + 大量 trait 对象、大模块倾向是团队结构习惯，重构只能缓解。

**决定最终成色的三条线**
1. 扩展性是否名副其实：新增组件/SoC/CPU 是否真的无需改 `simulator/`；
2. 精度分层是否清晰：功能/性能/时序能力有没有明确 contract 和验收；
3. 门禁能否独立信任：证据/checker/conformance 能否在无作者照顾时拦住错误，
   文档口径和实现不漂移。

---

## 3. 当前差目标的距离（CPU/平台）

### 3.1 平台侧残留的架构耦合点

- **`CpuArch` 枚举与 kind→arch 映射**：
  `foundation/rhetsim-cpu-profile/src/lib.rs` 有 `CpuArch` enum、
  `from_unit_kind`（匹配 `"rhetsim-cpu-riscv"` 等 kind 字符串）、
  `profile_key`/`has_profiles` 架构分支；ARM/AArch64 profile lookup 永远报错。
- **CLI boot 路径按 RISC-V 写死**：
  - `entry/rhetsim-cli/src/boot/plan.rs:15`（`detect_root_arch` 用
    `CpuArch::from_unit_kind`）、`:39`（`validate_root` 只认 `Riscv`，其余
    报 boot not implemented）、`:60,67`（`units_of_kind("rhetsim-cpu-riscv")`）；
  - `entry/rhetsim-cli/src/boot/platform.rs:37` 直接
    `use rhetsim_builtin::boot::{Clint, Plic, ResetRequest, RiscvCpu, SiFiveTest}`；
  - `boot/platform/attach.rs:136` 按 `rhetsim-cpu-riscv` 过滤、`:171-186`
    `into_any` + `downcast::<RiscvCpu>`、`:350-354`/`:803-810`
    `find_shared::<Clint/Plic/SiFiveTest>`、`:637,858` `set_jit_enabled`、
    `:679,872` `set_dram_direct`；
  - `boot/platform/prepare.rs:255`、`quick.rs:311,323,951,1061` 按 kind 判
    CPU/dram；
  - `validate_riscv_root` 按 kind 白名单要求
    `rhetsim-mem-dram`/`rhetsim-intc-clint`/`rhetsim-intc-plic`。
- **BootRole 固定词汇**：`foundation/rhetsim-kit/src/behavior.rs` 的
  `BootRole { Cpu, Dram, Clint, Plic, Console }` 基本是 RISC-V 词汇；
  `default_behavior(kind)` 保留 kind table。
- **系统描述/DTB 在平台侧按架构实现**：
  `simulator/rhetsim-manifest/src/plans/dtb.rs` 直接读 `riscv,isa`；
  `simulator/rhetsim-dtb/src/{lib,riscv,aarch64}.rs` 按架构分发，
  `aarch64` 是 `unsupported` 占位；x86 ACPI 在
  `components/cpu/rhetsim-cpu-x86/src/acpi.rs` 内生成表，与 DTB 路径不统一。
- **machine 策略仍在 platform**：`control/providers.rs`（RISC-V/x86 quick
  manifest 构造，`:11,248` `RiscvCpuType`）、`manifest_overrides.rs`
  （virtio/PCI/PLIC 注入）、CLI `--kpu-model`/`--ai2d-model`。
- **core 中断词汇泄漏**：`foundation/rhetsim-core/src/irq.rs` 的
  `HartIrqLine` 带 `SupervisorSoft/Timer/External` 这类 RISC-V 词汇。
- **builtin 链接锚点**：`entry/rhetsim-builtin/src/lib.rs` 的 `pub use`
  列表是 `linkme` 链接所需，属于链接约束而非架构耦合，但严格算是平台
  改动点（插件/IP 路径可绕过）。

### 3.2 cpu-riscv

**已对上的**
- ISA 层拆出：解码/指令定义在 `foundation/rhetsim-riscv-isa`（1240 行），
  `frontend/` re-export decode + fp/jit/profile；执行语义分
  `cpu/execute.rs`、`vector_*`、`bitmanip`、`fp_exec`、`thead`；
  `csr.rs`（1043）、`mmu.rs`（427）、`pmp.rs`（428）、`smp.rs`、
  `mttcg.rs`、`rvv_census.rs`。
- 执行引擎复用 foundation：`frontend/jit.rs` 实现 `TcgFrontend`，使用
  `rhetsim_tcg::engine::TcgEngine` 与 `NativeHostBackend`；宿主 codegen
  不在组件内，只保留 lowering（`jit.rs` + `jit/emit.rs`）。
- 平台契约走 unit：`RiscvCpu` 实现 `Unit`（`EXECUTABLE`、
  `execution_backend`、`as_boot_protocol`、`into_mttcg_hart`）、
  `BootProtocol`、`ExecutionBackend`（exec/reset/pause/resume/save/load）；
  类元数据声明 caps `EXECUTABLE`、roles `Executable + BootProtocol`；
  `Unit::realize` 中通过 `HartIrqProvider` 扫描 registry 找 timer/软中断/
  外部中断和时间源（`wire_hart_providers`），不写死 PLIC/CLINT 类型；
  Boot ELF/raw 解析与 handoff 在组件内。

**未对上的**
- `cpu.rs`（1796 行）混合：machine 状态/trap、JIT/interp 步进、IRQ 行、
  timer 接线、`MemBackend`（含 flat 内存 + 硬编码 `uart_output`/`uart_addr`
  设备行为）、ELF 加载（goblin）、快照、console、WFI；
- flat 内存里的 UART 输出是设备行为混入 CPU；
- `rhetsim-cpu-profile`（profile 表 + `CpuArch`）在 foundation，组件只是
  re-export；DTB/`riscv,isa` 在平台生成，不在组件；
- 没有实现 `DebugBackend`；trace 散落 `tracing` 宏；`metrics_source` 未实现；
- 平台侧 CLI boot 仍按 RISC-V 具体类型写死（见 3.1）；
- `RiscvIrqLine` 在组件内部可用，但依赖 core 的 `HartIrqLine` 词汇。

### 3.3 cpu-arm（原型级）

**已对上的**
- 注册 `ComponentClass`（`rhetsim-cpu-arm`，`EXECUTABLE`），typed config、
  unit factory；实现 `Unit` 与 `ExecutionBackend`；
- 目录骨架方向正确：`frontend/decode.rs`（1310 行，AArch64 整数子集）、
  `frontend/jit.rs`（1430 行，整数子集 lowering，复用同一个 `TcgEngine`/
  `TcgFrontend`/`NativeHostBackend`）、`frontend/sysreg.rs`（12 行常量）、
  `mmu.rs`（18 行恒等映射占位，实现 `AddressTranslator`）、`cpu.rs`（1488
  行，单文件解释器+JIT+GIC+内存混在一起）；
- 测试：`tests/components/cpu-arm/{conformance,arm_boot}.rs`、
  `tests/runtime/{arm_gicv3_irq,arm_soc,hetero_arm_riscv,hetero_arm_rv_gpgpu}.rs`
  （直接 `ArmCpu::new/with_bus` 手工装配）。

**未对上的**
- ISA 仅 “core integer subset”：无 FP/SIMD、原子/独占、完整异常、EL2/EL3、
  AArch32；系统寄存器只有 12 个常量；
- MMU 是恒等映射占位；`rhetsim-cpu-profile` 的 arm/aarch64 lookup 永远
  报错，`ArmCpuConfig.cpu` 是 reserved；
- 没有 `BootProtocol`、没有 `BootRole`/behavior、没有 `SystemDescriber`
  （`rhetsim-dtb` aarch64 `unsupported`）、没有 MTTCG hart、没有
  `Unit::realize` 的 provider 接线；
- 中断走 `rhetsim-arm-intc-api::ArmGic` + `attach_gic(Arc<dyn ArmGic>, cpu_id)`
  直接注入，不是通用 `IrqProvider`/timer 契约；
- 平台 boot 拒绝非 RISC-V（`boot/plan.rs`），CLI boot 只认
  `RiscvCpu/Clint/Plic`；ARM 目前只在测试里直接构造，没有走通用 boot 路径；
- 因此“多 ISA 共用一个平台”的证据停留在 unit/调度层，未在平台 boot/
  manifest 路径证明。ARM 是这块抽象的试金石。

---

## 4. 重构清单（P0–P3 总览）

- **P0：平台公共契约去 CPU/架构特化**
  - 删除架构枚举与 kind→arch 映射；
  - Boot 编排按能力/角色通用装配；
  - BootRole/中断词汇去架构化；
  - 系统描述（DTB/ACPI）契约化；
  - machine 策略/quick 路径与主路径分离；
  - CPU 能力/角色契约写入组件类。
- **P1：cpu-riscv 组件内部归位**
  - 拆 `cpu.rs`、去设备行为（flat/UART）、profile/系统描述归组件、
    DebugBackend/观测、IRQ/timer 词汇收敛、JIT 公共部分上收。
- **P2：cpu-arm 从原型补齐到契约等价**
  - ISA/machine/MMU/异常/定时器/GIC/BootProtocol/SystemDescriber/profile、
    拆单体、通用平台 boot 端到端（试金石）。
- **P3：门禁与验收**
  - 架构耦合静态门禁 + 棘轮基线 + 自测；虚拟 CPU/新 SoC/manifest-only/
    新 profile 动态测试；回归矩阵；旧路径禁止回归。

---

## 5. P0 契约设计

### 5.1 设计原则

- 平台/foundation 不出现具体架构名、CPU 类型、设备 kind；架构身份对平台
  是不透明字符串/数据。
- 契约分两层：
  - **静态声明（可序列化）**：挂在 `ComponentClass` 上，供 manifest 校验、
    规划、`--list-units`、插件描述符使用；
  - **运行时服务（trait object）**：组件实现，平台通过 capability/角色与
    `RealizeCtx` 服务目录获取，不做具体类型 downcast。
- 固定流水线：`validate（声明+配置校验）→ load assets → prepare_boot →
  realize（服务发现）→ run（ExecutionBackend）`。
- 非目标：不改调度/时钟模型、不改设备语义、不改插件 C ABI（仅保证新
  元数据可序列化）。

### 5.2 能力与角色（替换 `BootRole`）

`ComponentRole` 作为通用服务角色，只增不出现架构词汇：

```rust
pub enum ComponentRole {
    MmioDevice, IrqSource, IrqSink,
    IrqProvider, TimerSource,          // 替代 CLINT/PLIC 这类 BootRole
    DmaInitiator, Executable, BootProtocol,
    SystemDescriber,                   // 新增
    Memory, MainMemory, Console,       // MainMemory 替代 BootRole::Dram
    ShutdownSink,                      // 新增，替代 SiFiveTest 具体类型
    Debuggable, Composite, TimingModel,
}
```

```rust
pub struct ComponentBehavior {
    pub memory: Option<MemoryBehavior>,   // MemoryBehavior.primary 替代 BootRole::Dram
    pub translation_domain: bool,
    pub model_family: Option<&'static str>,
    pub auxiliary: bool,
    pub boot: Option<BootBehavior>,
    pub system_description: Option<SystemDescriptionBehavior>,
}

pub struct BootBehavior {
    pub requirements: BootRequirements,
    pub description: Option<SystemDescriptionRequirement>,
}

pub struct BootRequirements {
    pub assets: Vec<AssetRequirement>,        // { kind, required }
    pub services: Vec<ServiceRequirement>,    // { role: ComponentRole, min: u32 }
}
```

约束：
- 删除 `BootRole`；`default_behavior(kind)` 退出生产路径，catalog 是唯一
  元数据来源（无 catalog 路径仅测试使用显式 catalog）；
- `ComponentCategory::Cpu` 仅展示分类，平台逻辑不得按其分支；
- 校验顺序：先按 class `validate_config`（profile 等架构内部校验在这里），
  再按 `BootRequirements` 检查域内（含 shared-device 域）是否存在所需通用
  角色；命名级细节（具体哪条中断线）在 realize 时由组件解析失败报错。

### 5.3 中断/定时器契约

去掉 core 里的架构词汇（`SupervisorSoft/Timer/External`），改为不透明、
由组件对齐的命名线：

```rust
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(transparent)]
pub struct IrqLineId(pub String); // 名字由 CPU 与 provider 组件约定

pub trait IrqProvider: Send + Sync {
    fn irq_lines(&self) -> &[IrqLineDesc];
    fn line(&self, hart: u32, id: &IrqLineId) -> Option<Arc<dyn IrqLineSource>>;
}

pub trait TimerSource: Send + Sync {   // 从 HartIrqProvider 拆出
    fn time_ticks(&self) -> u64;
    fn tick(&self, steps: u64) {}
    fn shared_clock(&self) -> Option<Arc<AtomicU64>> { None }
    fn hart_deadline(&self, hart: u32, horizon: u64) -> Option<u64> { None }
    fn set_wake_hook(&self, hook: Option<WakeHook>) {}
}
```

- `Unit` 已有 `as_hart_irq_provider` 改名/扩展为 `as_irq_provider`、新增
  `as_timer_source`；`UnitCaps` 补 `IRQ_PROVIDER`；角色与 caps 一致性由
  catalog/conformance 校验。
- `HartIrqProvider`/`HartIrqLine` 删除；平台只传 `IrqLineId`，从不解释。
- 后续若需要，可扩展通用 `IrqController`（ack/eoi/priority）承载 GIC
  ICC 等控制器侧操作，ARM P2 采用。

### 5.4 启动资产与通用 Boot 流程

资产类型开放化：

```rust
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(transparent)]
pub struct AssetKind(pub String);
impl AssetKind {
    pub const FIRMWARE: &'static str = "firmware";
    pub const KERNEL: &'static str = "kernel";
    pub const INITRD: &'static str = "initrd";
    pub const DTB: &'static str = "dtb";
    // 新类型不再改 enum；BootDesc 可加 extra_assets: BTreeMap<String, ...>
}
```

`BootAssetKind` 现有 4 个标准值保留为常量/兼容 serde；`BootDesc` 现有
TOML 字段不变，新增开放 `extra_assets` 表。

通用流程：
1. **Validate**：按域找 boot-core（`Executable` + `BootProtocol`）；按
   `BootBehavior.requirements` 校验资产（required/optional）和通用角色
   是否满足。删除 `validate_riscv_root` 与按 kind 找
   `rhetsim-mem-dram/intc-*`。
2. **Load**：平台统一读资产、算 digest、构造 `BootContext`（按
   `AssetKind` 索引）。
3. **Prepare**：对所有带 `BootProtocol` 的可执行单元调用
   `prepare_boot(&BootContext)`；架构相关检查（必需 DTB、镜像格式、地址
   范围）在组件内做。
4. **Describe**：若 `BootBehavior.description` 要求生成，收集
   `SystemDescriber` 贡献，平台通用序列化。
5. **Realize**：按确定性顺序给 `EXECUTABLE` 单元分配 `hart_id`，构建
   `ServiceDirectory` 后调用 `Unit::realize(ctx)`；组件通过服务目录自接线。
6. **Run**：调度器只通过 `Unit::execution_backend()`/`into_mttcg_hart`
   执行。

`RealizeCtx` 增加只读服务目录，替代组件自己锁 registry 扫描：

```rust
pub struct ServiceDirectory { /* 由 realizer 从 class 角色 + 实例 accessor 构建 */ }
impl ServiceDirectory {
    pub fn irq_providers(&self) -> Vec<Arc<dyn IrqProvider>>;
    pub fn timer_sources(&self) -> Vec<Arc<dyn TimerSource>>;
    pub fn memory_regions(&self) -> Vec<MemoryRegionView>;
    pub fn consoles(&self) -> Vec<ConsoleEndpoint>;
    pub fn exit_sinks(&self) -> Vec<Arc<dyn ShutdownSink>>;
    pub fn system_describers(&self) -> Vec<UnitId>;
}
```

`Unit::into_any`/`shared_handle` 对平台路径标记弃用；迁移完成后平台禁止
downcast（`shared_handle` 仅供边界内部/工具，不用于 boot 编排）。

### 5.5 系统描述契约（DTB/ACPI）

平台只做通用容器/序列化，架构数据由组件贡献：

```rust
pub trait SystemDescriber: Send {
    fn supported_formats(&self) -> SystemDescFormats; // DTB / ACPI 位图
    fn describe(&mut self, ctx: &SystemDescCtx, out: &mut dyn SystemDescSink) -> OmniResult<()>;
}

pub trait SystemDescSink {
    fn add_node(&mut self, path: &str) -> OmniResult<()>;
    fn set_property(&mut self, path: &str, name: &str, value: PropValue) -> OmniResult<()>;
    fn add_acpi_table(&mut self, signature: [u8; 4], table: Vec<u8>) -> OmniResult<()>;
}

pub struct SystemDescCtx<'a> {
    // 平台提供的通用域视图：unit id、角色、地址窗口、IRQ 号、板级参数；
    // 不暴露具体 Unit 类型。
}
```

- CPU/machine-core 贡献 CPU 节点、ISA 属性、拓扑、兼容串、中断控制器引用；
  PLIC/GIC/UART/virtio 等设备各自贡献节点；x86 CPU/chipset 贡献 ACPI 表；
- 平台负责合并节点/表、通用 chosen/bootargs/initrd 参数、地址定位、交付给
  `BootProtocol` 或 fw_cfg；
- `rhetsim-dtb` 变通用 DTB 写入器，删除 `riscv.rs`/`aarch64.rs` 架构逻辑；
  `manifest/plans/dtb.rs` 删除 `riscv,isa` 读取；ACPI 容器（RSDP/XSDT）
  通用化，x86 组件只提供表；
- 外部提供预编译 DTB 时仍作为资产处理；`SystemDescriber` 仅负责生成路径。

### 5.6 Profile 契约（删除 `CpuArch`）

- 删除 `foundation/rhetsim-cpu-profile` 的 `CpuArch` enum、`from_unit_kind`、
  `profile_key`、`has_profiles`、按架构 `lookup` 分发；
- profile 表归组件所有（可放组件或其专属数据 crate）：`cpu-riscv` 拥有 RV
  profile 表，`cpu-arm` 拥有 ARM/AArch64 profile 表；
- 平台三件事分别落地：
  1. 配置校验 → 组件 `validate_config`；
  2. 系统描述 → 组件选好 profile 后直接贡献描述数据；
  3. 工具展示 → `ComponentClass` 可附带可序列化
     `ProfileDescriptor { name, aliases, summary }`（插件也能填），平台只
     显示不解释；
- 迁移后 `manifest/dtb/control/cli` 不再依赖 `rhetsim-cpu-profile`；平台无
  “架构 → 启动方式”的映射。

### 5.7 控制面端点（console / shutdown / reset）

```rust
pub enum ExitKind { PowerOff, Reset, Failure }
pub struct ExitRequest { pub kind: ExitKind, pub code: Option<u32> }

pub trait ShutdownSink: Send + Sync {
    fn take_exit_request(&self) -> Option<ExitRequest>;
}
```

- SiFiveTest、x86 ACPI shutdown/pvpanic、ARM PSCI 等都实现 `ShutdownSink`；
  平台轮询 `exit_sinks()`，不再 `find_shared::<SiFiveTest>`、不再有自己
  的 `ResetRequest` 具体枚举；
- Console 走 `ComponentRole::Console` + 现有 `Unit::console_io()`/
  `console_writer()`，CLI 按能力绑定；
- `MachineProvider` 契约收紧：输入 CLI/scenario 选项，输出普通 Manifest +
  运行选项；下游校验/realize/boot 不感知 machine 来源。`providers.rs`
  quick 构造和 `manifest_overrides.rs` kind 注入要么数据化为 manifest 模板，
  要么留在 provider 内部作为实现细节。

### 5.8 旧符号归属对照

| 现有符号/位置 | P0 处置 |
|---|---|
| `kit::behavior::BootRole`、`default_behavior(kind)` | 删除；改为 `ComponentRole` + `ComponentBehavior.boot/memory` + catalog 声明 |
| `core::irq::HartIrqLine`、`HartIrqProvider` | 删除/拆分为 `IrqLineId`、`IrqProvider`、`TimerSource` |
| `rhetsim-cpu-profile::{CpuArch,from_unit_kind,...}` | 删除；profile 表归 CPU 组件，平台仅保留可选展示用 `ProfileDescriptor` |
| `cli/boot/plan.rs` 的 `validate_riscv_root`/kind 检查 | 删除；由通用校验 + `BootRequirements` + `BootProtocol` 取代 |
| `cli/boot/platform.rs`/`attach.rs` 的 `RiscvCpu/Clint/Plic/SiFiveTest` 依赖与 downcast | 删除；改为 `ServiceDirectory` + 通用 trait 句柄 |
| `manifest/boot_plan.rs` 的 `boot_role_of`/memory kind 解析 | 改读 `ComponentBehavior`（memory.primary、requirements） |
| `dtb/{riscv,aarch64}.rs`、`manifest/plans/dtb.rs` 的 `riscv,isa` | 删除；改由 `SystemDescriber` 贡献 + 通用序列化 |
| `x86/acpi.rs` 中的表生成 | 保留表内容生成，改为通过 `SystemDescriber` 输出 ACPI 表，容器由平台统一组 |
| `entry/rhetsim-builtin` 的 `pub use` 列表 | 保留为链接锚点（非架构耦合），文档注明或后续自动生成 |
| `control/providers.rs`/`manifest_overrides.rs` | 限定为 provider 内部实现/数据；输出标准 Manifest |

### 5.9 P0 验收

1. 静态门禁：`simulator/`、`entry/`（除 builtin 锚点）不得出现
   `rhetsim-cpu-*` kind 字符串、具体 CPU 类型、`CpuArch`、具体 intc/console
   类型或 downcast；`foundation/` 不得有架构 profile 表或架构枚举。
2. 虚拟 CPU 测试：测试中注册最小虚拟 CPU 组件（`Executable + BootProtocol
   + SystemDescriber` + 内存/IRQ provider），只通过 manifest 完成
   validate→boot plan→realize→run，全程不改平台代码。
3. 回归不变：RISC-V 全链路（OpenSBI/Linux、SMP、MTTCG、JIT/interp）、
   x86 KVM、K230 保持通过；每迁完一处删除旧路径，不保留双轨。

---

## 6. P1 设计：cpu-riscv 组件内部归位

### 6.1 目标模块结构与依赖方向

```text
isa/       纯架构语义（零平台依赖、无 I/O、无 host）
machine/   hart 运行态与平台契约实现（Unit / ExecutionBackend / DebugBackend）
engine/    解释器循环、JIT lowering、MTTCG 适配（依赖 isa + rhetsim-tcg）
system/    配置/profile、BootProtocol、SystemDescriber、组件元数据
lib.rs     只做 ComponentClass 注册与对外 re-export
```

依赖规则：
- `isa` 不依赖 `rhetsim-kit`/`rhetsim-tcg`/`goblin`/设备类型；
- `machine` 只依赖 `isa` + foundation 契约，不出现 UART 等设备逻辑；
- `engine` 依赖 `isa` + `rhetsim-tcg`，不碰 boot、DTB、平台 registry；
- `system` 是唯一接触 `BootContext`、profile 表、描述符和 class 元数据的
  地方；
- 平台侧不出现 `RiscvCpu` 具体类型或 RISC-V kind 判断（P0 改写编排，P1
  删除组件侧为平台开的特例方法）。

### 6.2 现有文件目标归属

| 现文件 | 去向 |
|---|---|
| `cpu.rs`（1796 行） | 拆为 `machine/{state,trap,irq,memory,wfi,debug,unit}.rs` + `engine/{runner,interp}.rs` + `system/{boot,description}.rs` |
| `cpu/execute.rs`、`bitmanip.rs`、`fp_exec.rs`、`thead.rs`、`vector_*.rs` | `isa/` 执行语义模块 |
| `csr.rs`、`mmu.rs`、`pmp.rs` | `isa/` |
| `frontend/jit.rs`、`frontend/jit/emit.rs` | `engine/jit/`（lowering 留组件，通用部分上收 `rhetsim-tcg`） |
| `frontend/fp.rs`、`frontend/decode` re-export | `isa/fp.rs`、`isa/decode.rs`（decode 继续复用 `rhetsim-riscv-isa`） |
| `frontend/profile.rs` + `foundation/rhetsim-cpu-profile` 的 RISC-V 表 | `isa/profile.rs`（组件自有 profile 数据） |
| `mttcg.rs`、`smp.rs` | `engine/mttcg.rs`、`machine/smp.rs` |
| `config.rs` | `system/config.rs`；class 元数据在 `lib.rs`/`system/class.rs` |
| `rvv_census.rs` | `isa/` 或测试/工具子模块 |

### 6.3 分层契约

**isa 层**：把当前 `impl RiscvCpu` 上的执行方法改为操作显式架构状态 + 窄
接口：

```rust
pub struct ArchState {
    pub regs: [u64; 32],
    pub fregs: [u64; 32],
    pub vregs: [[u64; 2]; 32],
    pub pc: u64,
    pub priv_mode: u8,
    pub csr: CsrFile,
    // vstart/vl/vtype 等向量状态
}

pub trait MemoryOps {
    fn load(&mut self, va: u64, size: MemAccessSize, access: AccessType) -> Result<u64, AccessFault>;
    fn store(&mut self, va: u64, size: MemAccessSize, val: u64, access: AccessType) -> Result<(), AccessFault>;
    fn amo(&mut self, ...) -> Result<u64, AccessFault>;
}

pub enum StepOutcome {
    Continue,
    Trap { cause: u64, tval: u64 },
    Wfi,
    Halt,
}
```

- 执行模块只拿 `&mut ArchState` + `&mut dyn MemoryOps`，不得接触 `MemBus`、
  JIT、MTTCG、平台类型；
- `csr.rs`/`mmu.rs`/`pmp.rs` 保持纯函数/状态机；
- 过渡：先按文件移动保持方法签名；再把架构字段聚合成 `ArchState`，执行
  模块改为接收 `ArchState`+`MemoryOps`；
- profile 表从 `rhetsim-cpu-profile` 迁入：`RiscvProfile` 包含 ISA 串、
  扩展集合、MMU 类型、compatible、vendor/arch/impid、校验函数，不再有共享
  enum。

**machine 层**：`RiscvCpu` 变薄壳：

```rust
pub struct RiscvCpu {
    id: UnitId,
    arch: ArchState,
    profile: RiscvProfile,
    mem: MemorySystem,       // Bus 生产路径；Flat 仅测试
    engine: EngineState,     // interp 标志、JitEngine、mttcg 上下文
    irq: IrqLines,           // 组件内部线句柄，来自 P0 IrqProvider
    time: Option<Arc<dyn TimerSource>>,
    boot: BootState,         // entry/dtb 地址/hartid
    debug: DebugState,       // 断点、单步
}
```

- `state.rs`：构造、reset、`load/save_state`、`ArchState` 访问、Drop 清理；
- `trap.rs`：`take_trap`、`check_interrupt`、`mret/sret`、
  `pending_interrupt`、WFI 唤醒；
- `irq.rs`：按 P0 `IrqLineId` 定义 RISC-V 线名（component 与 CLINT/PLIC
  约定），`realize` 通过 `ServiceDirectory` 查询 `IrqProvider`/
  `TimerSource`，不再 import `HartIrqLine`/`HartIrqProvider`；
- `memory.rs`：物理读写、原子、翻译（`mmu::Tlb` + fast TLB）、PMP 检查、
  JIT helper 的 load/store/cbo 入口；生产只有 `MemBus` 路径；
- `debug.rs`：实现 `DebugBackend`（寄存器 ID 约定：`x0..x31=0..31`、
  `f0..f31=32..63`、PC/CSR/向量寄存器用文档化偏移）、断点、
  `single_step`、`StepResult`；
- `unit.rs`：`Unit`/`ExecutionBackend` 实现；`exec` 只负责预算循环/时间
  记账/WFI 边界；`realize` 做 hart id/initiator 赋值 + 通用服务接线 +
  `BootProtocol` 已记录的 handoff；
- 补 `save_snapshot`/`load_snapshot` 与 `metrics_source()`（指令计数、JIT
  统计、TLB/退出原因计数），与 `UnitCaps::SNAPSHOTTABLE/DEBUGGABLE` 对齐。

**engine 层**
- `runner.rs`：统一 `exec` 循环，区分解释执行与 JIT 步进，处理中断轮询、
  `fence.i` 失效、WFI 脉冲、计数器更新；
- `interp.rs`：`fetch_raw_insn`、`step_one_interp`、非法指令处理，基于
  `isa` 执行入口；
- `jit/`：`RiscvFrontend` lowering + `JitEngine` 包装
  `rhetsim_tcg::engine::TcgEngine<RiscvFrontend, NativeHostBackend>`；
- 上收通用部分到 `rhetsim-tcg`（与 `cpu-arm/src/frontend/jit.rs` 对照）：
  - JIT 状态布局的偏移断言与 host 指针/生命周期约束；
  - helper load/store 的 `extern "C"` trampoline 与 `HelperSymbol` 注册样板；
  - 翻译块缓存/hot-threshold/tiering/统计的通用封装；
  - Cranelift `FunctionBuilder`/ABI signature 公共 helper；
- 组件只保留指令到 IR 的 lowering、架构寄存器映射、退出原因语义；
- `mttcg.rs`：`RiscvMttcgHart` 与 `MttcgContext`（共享 clock/fence epoch/
  monitor）放 engine；通过 `Unit::into_mttcg_hart` 交给平台，删除
  `into_mttcg_hart_boxed` 这种 CLI 专用入口。

**system 层**
- `RiscvCpuConfig`：`cpu_type`/`isa`（兼容 alias 可标 deprecated）、
  `mem_base`/`mem_size`/`socket`、backend/JIT 选项；`validate_config` 调用
  组件内 `RiscvProfile::lookup` + `ensure_implemented`；
- 组件不再依赖 `rhetsim-cpu-profile`，只向 catalog 暴露通用展示元数据；
- `BootProtocol`：ELF/raw 加载（`goblin` 只出现在该模块）经 machine 通用
  内存写入接口；按 P0 开放 `AssetKind`/`BootRequirements` 校验
  firmware/kernel/initrd/dtb；`apply_boot_handoff` 只由 `realize` 调用；
  behavior 声明 assets（firmware required，其余 optional）、services
  （MainMemory ≥1、IrqProvider ≥1、TimerSource ≥1、Console optional）、
  `description = dtb`；
- `SystemDescriber`：贡献 RISC-V DTB 片段（每个 hart 的 `cpu@N` 节点：
  `device_type`、`compatible`、`riscv,isa`、`mmu-type`、`reg`/hart id、
  `status`；拓扑/`cpu-map` 的 socket 线索）；memory/chosen/bootargs/initrd
  由平台生成，设备节点由各设备组件贡献；用 profile 数据生成 `riscv,isa`，
  平台不再读 `riscv,isa`；需要 golden 对比当前 DTB/DTS 保证等价；
- class 元数据：`ComponentCategory::Cpu`（仅展示）；roles
  `Executable + BootProtocol + SystemDescriber`；caps
  `EXECUTABLE | DEBUGGABLE | SNAPSHOTTABLE`；behavior
  `boot.requirements`、`description = dtb`、profile 展示列表。

### 6.4 移除 CPU 里的设备行为

`MemBackend::Flat { memory, uart_output, uart_addr }` 及
`set_uart_addr()`/`uart_output()` 必须移除：
- 生产仅保留 `MemBus` 路径；`Flat` 移到测试支持（`tests/support` 或组件
  `testing` feature/module），通过 `MemTarget` 挂到 `MemBus`；
- `uart_output` 测试迁移为 `MemBus` 上挂测试 UART/Mock 内存设备，或检查
  内存内容；`tests/runtime/hello_riscv.rs` 与组件内部 `cpu/tests.rs` 按此
  改写；
- 删除 `set_uart_addr`、`uart_output`、生产 `MemBackend::Flat`；`set_dram_direct`
  改为实现 `HostMemory`/由 `realize` 通用内存视图提供。

### 6.5 平台特例方法清理对照（组件侧）

| 现方法/用法 | P1 处理 |
|---|---|
| `into_any` + `downcast::<RiscvCpu>`（`attach.rs:186`） | P0 改为通用 capability 句柄；P1 删除 `into_any` |
| `set_hartid`/`set_initiator`/`apply_boot_handoff` | 移到 `Unit::realize` + `Context`，由 `BootProtocol` 记录 |
| `set_time_source`/`set_irq_line` | `realize` 通过 P0 `ServiceDirectory`/`IrqProvider`/`TimerSource` 自接线 |
| `set_jit_enabled`/`set_jit_hot_threshold` | 放进 `RiscvCpuConfig`/执行选项或通用运行时属性契约 |
| `set_dram_direct` | 通用 `HostMemory`/内存视图契约 |
| `enable_mttcg` + `into_mttcg_hart_boxed` | 通用 `Unit::into_mttcg_hart`，删除专用 boxed 入口 |
| `uart_output`/`set_uart_addr` | 删除，测试走模拟 UART 单元 |

### 6.6 P1 分阶段与验收

- **P1.1 结构移动（不改行为）**：建目录、拆 `cpu.rs`，re-export 保持编译；
  workspace tests/fmt/clippy/layer gate。
- **P1.2 契约归位**：profile 表迁入；`BootProtocol`/`SystemDescriber`/
  `DebugBackend`/`metrics`/`BootRequirements` 实现；class 元数据补齐；P0
  IRQ/timer 接入改 `ServiceDirectory`。
- **P1.3 去设备行为**：移除 flat/UART hack，迁移测试；删除平台特例方法
  （依赖 P0 CLI 改造）。
- **P1.4 ISA/machine 解耦与引擎收口**：抽出 `ArchState`/`MemoryOps`，执行
  模块纯化；runner/JIT 整理；通用 JIT 部件上收 `rhetsim-tcg`。

验收：
1. 模块依赖检查：`isa/` 无 `rhetsim_kit::{bus,unit,boot}`、`rhetsim_tcg`、
   `goblin`；`machine/` 无 `goblin`/profile/DTB；`cpu-riscv` 无
   `rhetsim-cpu-profile`、`BootRole`、`HartIrqLine`、`CpuArch`；
2. 行为回归：现有 CPU 单测；RISC-V Linux 1/2/4/8 hart（解释器/JIT/MTTCG）；
   OpenSBI、K230、hetero DPU、evidence/A2/A3 全绿；
3. 生成描述等价：`SystemDescriber` 生成 DTB/DTS 与当前 RISC-V DTB 关键
   属性一致（golden 对比）；
4. 调试/观测：`DebugBackend` 单测、`save_snapshot/load_snapshot` 往返、
   `metrics_source` 增长断言；
5. 移除项确认：生产路径无 flat 内存/UART；平台代码无 `RiscvCpu` 引用
   （P0 完成后静态门禁为零）。

P1 契约类改动依赖 P0；P1.1 结构移动可先做。

---

## 7. P2 设计：cpu-arm 从原型补齐到契约等价

### 7.1 目标模块结构

与 P1 对齐：

```text
isa/      纯 AArch64 架构语义（decode/execute/sysreg/mmu/exception/profile）
machine/  hart 运行态 + 平台契约（Unit/ExecutionBackend/DebugBackend/BootProtocol 委托）
engine/   解释器循环、JIT lowering（复用 rhetsim-tcg）、MTTCG 适配（可选）
system/   ArmCpuConfig、profile 元数据、BootProtocol、SystemDescriber
lib.rs    ComponentClass 注册与 re-export
```

删除 `gic: Option<Arc<dyn ArmGic>>`、`attach_gic()` 直接注入，改 P0 通用
service 契约。

### 7.2 范围边界

**纳入首批完整里程碑（能启动 AArch64 Linux/裸机负载）**
- 执行状态：EL0 / EL1（EL2/EL3 预留），AArch64；
- 基础整数指令：完整数据处理/逻辑/移位/分支/条件执行、各种 load/store
  （pre/post-index、writeback、配对、符号扩展）、LL/SC 独占访问、常用
  barriers（DMB/DSB/ISB 语义化）、WFI/WFE、SVC/HVC、ERET、MSR/MRS；
- 系统寄存器：通用寄存器表 + EL1 核心寄存器（`SCTLR_EL1`、`TTBR0/1_EL1`、
  `TCR_EL1`、`MAIR_EL1`、`VBAR_EL1`、`ESR/ELR/SPSR_EL1`、`DAIF`、`NZCV`、
  `SPSel`、`CPACR_EL1` 等），`ICC_*` 经通用中断控制器契约转发；
- MMU：Stage-1 EL1 翻译（首批 4K granule，可扩展 16K/64K）、权限/AF/XN/AP
  检查与 ESR/FAR fault 编码、ASID/TLBI、TLB 失效；Stage-2 后置；
- 异常模型：AArch64 向量表（VBAR）、同步异常/IRQ/FIQ/SError 进入与 ERET、
  ESR 生成、DAIF 屏蔽；
- 定时器：Generic Timer 寄存器在 CPU 内实现，时间基准由 P0 `TimerSource`/
  平台时钟提供，比较中断通过通用 IRQ 端点上送 GIC PPI；
- 中断：GICv3 CPU 接口（ICC 寄存器）通过通用 `IrqController`/`IrqProvider`
  契约连接；删除 `rhetsim-arm-intc-api` 特殊 trait 或并入通用契约；
- FP/SIMD：标量 FP 和 Linux/用户态工具链实际用到的最小 NEON 子集（预留
  完整 SIMD 寄存器组与位宽，非首批全部实现）；
- Boot：AArch64 Linux Image（`ARM\x64` 头）/ELF/flat；DTB 资产或
  `SystemDescriber` 生成；x0 = DTB 地址、MMU/缓存关闭、IRQ 屏蔽的启动
  状态；SMP 首批用 DTB `spin-table`（`cpu-release-addr`），PSCI 后续。

**明确不在首批**
- AArch32；EL3/TrustZone/TF-A 固件启动、SVE/i8mm、加密扩展、Pointer
  Authentication；
- Stage-2/EL2 虚拟化与 PSCI SMC 固件路径（预留契约，后续加）；
- 性能调优（JIT 覆盖先跟随指令集语义，以解释器为正确性基准）。

### 7.3 分层契约设计

**isa**：
```rust
pub struct ArchState {
    pub x: [u64; 31],
    pub sp_el0: u64,
    pub sp_el1: u64,
    pub pc: u64,
    pub nzcv: u32,
    pub daif: u32,
    pub pstate: PState,  // EL, SPSel, ...
    pub sysregs: SysRegFile,
    pub fp_simd: FpSimdState,
}

pub trait MemoryOps {
    fn load(&mut self, va: u64, size: u8, access: AccessType) -> Result<u64, AccessFault>;
    fn store(&mut self, va: u64, size: u8, val: u64, access: AccessType) -> Result<(), AccessFault>;
    fn instruction_fetch(&mut self, va: u64) -> Result<u32, AccessFault>;
    fn exclusive_load/store(...) -> ...
}

pub enum StepOutcome {
    Continue,
    Trap { ec: u8, iss: u64, far: Option<u64> },
    Wfi,
    Halt,
}
```
- `decode.rs`：完整 AArch64 解码；
- `execute.rs`：只操作 `ArchState` + `MemoryOps`；
- `sysreg.rs`：系统寄存器文件（编码 → 读写行为/EL 限制；MSR/MRS 解码），
  替代 12 个分散常量；
- `mmu.rs`：实现 Stage-1 EL1 `AddressTranslator`（页表遍历、权限/AF、
  fault、ASID/TLB），替换 18 行恒等映射占位；
- `exception.rs`：向量选择、ESR 编码、进入/返回；
- `profile.rs`：ARM/AArch64 profile 表（`rhetsim-aarch64`、可选 Cortex-A
  系列兼容描述），含 ISA 特性校验。

**machine**：
```rust
pub struct ArmCpu {
    id: UnitId,
    arch: ArchState,
    profile: ArmProfile,
    mem: MemorySystem,          // Bus 生产路径；Flat 仅测试
    engine: EngineState,
    irq: IrqLines,              // 来自通用 IrqProvider/IrqController
    timer: GenericTimer,
    boot: BootState,
    debug: DebugState,
}
```
- `state.rs`：构造、reset、保存/加载状态、`PState`/EL 切换、`SCTLR`/
  `CPACR` 控制位；
- `trap.rs`：异常进入/返回、向量偏移、ESR/ISS、SVC/HVC/BRK/未定义指令；
- `irq.rs`/`timer.rs`：通过 `ServiceDirectory` 获取 `IrqProvider`/
  `IrqController`/`TimerSource`，接线 GIC PPI、外部 IRQ、SGI；删除
  `ArmGic`/`attach_gic` 和 `rhetsim-arm-intc-api` 依赖；
- `memory.rs`：物理读写、翻译 + TLB、barrier/缓存维护、独占监控；
- `debug.rs`：实现 `DebugBackend`；
- `unit.rs`：`Unit`/`ExecutionBackend`、`realize` 服务发现与 hart id/MPIDR
  赋值、`into_mttcg_hart`（首批 `None`，契约声明）；
- 删除单体 `cpu.rs`。

**engine**：
- `interp.rs`：基于 `isa` 的解释循环，作为正确性 oracle；
- `jit/`：复用 P0/P1 上收后的 `rhetsim-tcg`，ARM 只保留 AArch64 lowering
  （从当前整数子集扩展到 MMU/异常/系统寄存器/FP 对应的 IR）；
- 解释器与 JIT 交叉差分测试；
- `mttcg.rs` 可选后续。

**system**：
- `ArmCpuConfig`：去掉 reserved 的 `cpu` 字段语义，改为真实 profile 选择
  （校验在组件内）；
- `BootProtocol`：ARM64 Image（解析 `text_offset`/`image_size`/magic）、
  ELF、flat；`prepare_boot` 记录 entry/DTB/启动配置；`realize` 应用启动
  状态；behavior：assets kernel required、dtb required（或生成）、initrd
  optional、firmware optional；services MainMemory≥1、IrqProvider≥1、
  TimerSource≥1、Console optional；description = dtb；
- `SystemDescriber`：`cpu@N` 节点（`compatible`、`enable-method` =
  `spin-table`/`psci`、`cpu-release-addr`、`reg`/MPIDR）、GICv3 节点由 GIC
  组件贡献、timer PPI、chosen/memory 由平台生成；删除 `rhetsim-dtb` 的
  `aarch64` 占位与 `boot/plan.rs` 非 RISC-V 拒绝分支。

### 7.4 平台端到端验证（试金石）

- 新增 ARM 平台 manifest（`rhetsim-cpu-arm` + dram + gicv3 + 通用 timer/uart
  等），走通用 manifest 校验/boot plan/realize/调度：
  1. 最小 AArch64 裸机程序：UART 输出 + 通过 P0 `ShutdownSink` 正常结束；
  2. 进阶：Linux arm64 Image + initramfs 启动到 `/init` marker；
  3. SMP：2 hart spin-table 启动。
- 现有直接 `ArmCpu::new/with_bus` 的 runtime 测试
  （`arm_gicv3_irq`、`arm_soc`、`hetero_arm_riscv`、`hetero_arm_rv_gpgpu`）
  迁移到新内部 API/通用 IRQ 接线后保留；平台级启动另立用例；
- 平台代码静态门禁：`simulator/`、`entry/`（除 builtin 锚点）不得出现
  `rhetsim-cpu-arm`/`ArmCpu` 或 ARM 专用启动分支。

### 7.5 P2 分阶段与验收

- **P2.1 结构与契约**：建目录；现有整数解码/解释器/JIT 移入；实现 class
  元数据；删除 `ArmGic` 直连接入通用 IRQ/ServiceDirectory；`Flat` 测试化；
  保持现有测试绿；
- **P2.2 ISA 基线补齐**：系统寄存器文件、EL/异常/向量、Stage-1 MMU、
  barriers/原子/WFI/SVC/ERET、Generic Timer；解释器先达正确性；扩大
  decoder/executor 单测与特权级测试；
- **P2.3 启动与系统描述**：`BootProtocol`、`SystemDescriber`；接入通用
  boot plan/CLI；完成裸机平台启动测试；
- **P2.4 用户态与加固**：FP/NEON 必要子集、LSE/缓存维护指令；JIT 扩展
  与差分；Linux initramfs 启动验收；DebugBackend/快照测试；MTTCG/PSCI/
  EL2 后续。

验收：
1. AArch64 EL0/EL1 基线、Stage-1 MMU、异常/中断、Generic Timer、GICv3
   CPU 接口、spin-table SMP 可用；Linux arm64 + initramfs 到 `/init`
   （或明确的裸机等价里程碑）通过；
2. ARM 通过 P0 通用 manifest/boot/realize/run 路径启动，平台无 ARM 类型/
   kind 特判；`rhetsim-arm-intc-api` 不再是平台特殊旁路；`rhetsim-dtb`
   aarch64 占位删除；
3. ISA/MMU/异常单测；解释器 vs JIT 差分；现有 ARM/hetero 测试迁移后仍
   通过；平台级 ARM 启动测试通过；DebugBackend/快照契约测试通过；
4. RISC-V 与 x86 KVM 路径全绿，分层/依赖/静态门禁无回归。

---

## 8. P3 设计：门禁与验收

### 8.1 三条证明线

| 证明 | 形式 | 位置 |
|---|---|---|
| 平台去架构特化 | 源码/依赖静态门禁 + 负例自测 | `rhetsim` 新脚本 + CI |
| 抽象可用 | 虚拟 CPU 夹具跑通通用流水线；现有组件只靠 manifest 拼新 SoC；同 ISA 新 CPU profile 只加数据 | `tests/` 集成测试 |
| 行为不回退 | 既有全量回归矩阵保持绿；旧路径删除后禁止重新引入 | CI + dev-platform `sim`/closeout + boot-matrix |

### 8.2 静态门禁：架构耦合检查

新增 `rhetsim/scripts/check-arch-contracts.py`（与 `check-layer-deps.sh`/
`check-component-deps.sh` 同级），带 `--self-test`；规则注册表形式
`id + scope + pattern + exclude + message`；输出
`file:line: rule-id: 说明`；复用 `strip_test_modules()` 思路忽略注释与
`tests/`。

**A. 平台通用层禁止项**（作用域：`simulator/rhetsim-manifest`、
`rhetsim-realizer`、`rhetsim-runtime`、`rhetsim-control` 非 provider
数据/模板模块、`entry/rhetsim-cli`，`entry/rhetsim-builtin/src/lib.rs`
的 `pub use` 锚点行除外）：

- `ARCH-001` 禁止具体 CPU/设备 kind 字面量：`"rhetsim-cpu-[a-z0-9-]+"`、
  `"rhetsim-intc-(plic|clint|gicv3)"`、`"rhetsim-misc-sifive-test"` 等；
- `ARCH-002` 禁止具体类型名/路径：`RiscvCpu`、`ArmCpu`、`X86Cpu`、`Clint`、
  `Plic`、`SiFiveTest`、`Gicv3` 等（显式清单）；
- `ARCH-003` 禁止架构枚举/架构契约 crate：`CpuArch`、`rhetsim-cpu-profile`、
  `rhetsim-arm-intc-api`；
- `ARCH-004` 禁止已删除契约符号重现：`BootRole`、`HartIrqLine`、
  `HartIrqProvider`、`default_behavior(`、`boot_role_of(`、
  `validate_riscv_root`；
- `ARCH-005` 禁止类型逃逸：`.downcast::<`、`.into_any(`（平台路径）；
- `ARCH-006` 禁止架构分支：`CpuArch::`、`detect_root_arch` 等。

**B. foundation 规则**（`foundation/`）：
- `FOUND-001` 禁止架构枚举/profile 表：`CpuArch`、per-arch `riscv.rs`/
  `arm.rs`/`aarch64.rs`；
- `FOUND-002` 平台可用 foundation crate 不得依赖架构专属 crate（通过
  `cargo metadata` 检查）；ISA 库可由组件所有/组件专用，平台不得依赖。

**C. 更新现有依赖门禁**：
- `scripts/check-component-deps.sh`：从 `FOUNDATION_ALLOWLIST` 删除
  `rhetsim-cpu-profile`、`rhetsim-arm-intc-api`；通用组件不得依赖架构专属
  crate，只允许按组件白名单（CPU 组件及明确批准的架构相关加速器，如
  `rhetsim-cpu-riscv -> rhetsim-riscv-isa`、`rhetsim-accel-gpgpu ->
  rhetsim-riscv-isa`；GPGPU 的 SIMT 执行器共享 RV64 解码器，不依赖
  CPU 组件）；增加自测用例；
- `check-layer-deps.sh`：补 foundation 不得依赖架构组件校验；
- `control` 内 machine provider/数据模板模块：允许 machine 名称与 kind
  字符串作为模板数据，但禁止具体 Rust 类型与架构分支；白名单写入脚本并
  随数据化逐步收缩。

**D. 棘轮机制（Ratchet）**
- `scripts/arch-contracts-baseline.txt` 记录当前已知违规
  （`rule-id | 相对路径 | 规范化片段`）；
- 不在基线的违规必须失败；基线中已不存在的条目必须报错要求删除；
- P0/P1/P2 每完成一处同步删除基线条目，P3 收尾时基线清空并删除基线参数，
  最终门禁无豁免。

**E. 接入点**
- `rhetsim/.github/workflows/ci.yml`：新增
  `scripts/check-arch-contracts.py --self-test` 与正式检查；
- dev-platform `scripts/tests/sim.sh` 新增调用
  `$src/scripts/check-arch-contracts.py`；
- dev-platform `.github/workflows/build.yml`（`check_5a_invariants.py` 附近）
  增加同一检查；
- 保留现有 `check_5a_invariants.py --self-test`、layer/component self-test；
  所有门禁必须有负例自测。

### 8.3 动态验收测试（抽象成立的证明）

新增测试夹具 `tests/fixtures/virtual_cpu/`（普通组件 crate，**不进入
生产 `builtin_catalog`**，测试中注入 catalog）与集成测试
`tests/runtime/cpu_as_unit.rs`（`tests/Cargo.toml` 注册 `[[test]]`）。

**Fixture A：虚拟 CPU 组件**
- 注册新 kind `rhetsim-fixture-vcpu`（category Cpu 仅展示），caps
  `EXECUTABLE | DEBUGGABLE`，roles `Executable + BootProtocol +
  SystemDescriber`，behavior `boot.requirements + description = dtb +
  profiles 列表`；
- 极简 ISA（load imm/store/out/halt/svc），`BootProtocol` 解析自己的 boot
  资产，`SystemDescriber` 产出节点，`ExecutionBackend` 完成后通过通用
  `ShutdownSink` 发退出请求；只依赖 foundation 通用契约。
- 测试：
  1. **正例**：manifest（fixture vcpu + 现成 dram + console）走
     `validate → boot plan → realize → run`，输出/退出符合预期，全程不
     参考 kind 白名单或 `CpuArch`，平台代码零改动；
  2. **正例（插件/IP 元数据）**：class 元数据通过插件/IP 描述符序列化往返，
     确认 roles/requirements/profile 展示字段跨边界保留（ABI 不支持的能力
     文档标明）；
  3. **负例**：缺服务（console/memory）→ 通用角色/资产错误；未知角色/
     格式 → catalog/conformance 拒绝；缺必须资产 → 规划阶段失败。

**Fixture B：现有组件拼新 SoC（manifest-only）**
- 在 `tests/manifest/` 或 `tests/cli/` 增加与参考平台不同的 SoC manifest
  （不同地址窗口、hart 数、外设组合，全部已有组件），走 validate/`--dry-run`
  以及 realize + 裸机负载启动（UART 输出 + 通用关机端点上送结果），全程
  不改平台代码。

**Fixture C：新增 CPU type（同 ISA，仅组件数据）**
- 测试 catalog 中为已有 ISA 组件注册新增 profile/型号（如合成
  `rhetsim-rv64-test`），只通过组件 profile 表和描述符元数据暴露：
  manifest `cpu_type` 通过组件 `validate_config`；boot plan、
  `SystemDescriber` 使用新属性；同一最小负载通过。

### 8.4 回归矩阵与完成定义

每个阶段收尾必须通过同一套门禁（写入 `scripts/tests/arch-contract-closeout.sh`
或扩展 `sim.sh`）：

**Rust 基础**
- `cargo fmt --all -- --check`
- `cargo clippy --workspace --all-targets -- -D warnings`（含定向 clippy）
- `cargo test --workspace`（KVM 主机 `RHETSIM_REQUIRE_KVM=1`）

**门禁**
- `scripts/check-layer-deps.sh --self-test && scripts/check-layer-deps.sh`
- `scripts/check-component-deps.sh`
- `scripts/check-arch-contracts.py --self-test && scripts/check-arch-contracts.py`
- dev-platform `python3 scripts/lib/check_5a_invariants.py repos/rhetsim`
  及 `--self-test`
- `./run.sh status check` / `./run.sh test a6-coverage`

**启动与能力回归**
- RISC-V：OpenSBI + Linux 1/2/4/8 hart（解释器/JIT/MTTCG）、ISA compliance
  （riscv-tests）、Spike difftest、boot-matrix（custom/U74/C908 base/full）；
- K230 k4、hetero x86+DPU、x86 KVM smoke（`x86-smoke.yml` 必跑路径）、
  A2 `--cross-model`、A3 QoS 边界 DMA、插件/IP/hotplug/CLI tests。

**旧路径删除规则**
- P0/P1/P2 合入的同一里程碑删除对应旧符号/旧路径（`BootRole`、
  `HartIrqLine`、`CpuArch`、`default_behavior`、per-arch DTB builder、CLI
  downcast、flat/UART hack、`rhetsim-arm-intc-api` 旁路等），不保留兼容
  shim；
- 删除的符号加入 `ARCH-004` 清单，防止回退；
- 每次清理同步缩小 ratchet 基线，最终基线为空。

**文档/状态一致**
- `docs/status/coverage.md`、架构/layering 文档随契约落地更新；
  `./run.sh status check` 保证状态块/链接不漂移；设计文档与实际类型/文件名
  在收尾时对齐。

### 8.5 P3 落地顺序与完成标准

1. **P3.1 门禁先行（棘轮）**：实现 `check-arch-contracts.py --self-test` +
   基线；接入 rhetsim CI 与 dev-platform `sim.sh`/`build.yml`；先保证违规
   不增加。
2. **P3.2 动态夹具**：虚拟 CPU、manifest-only SoC、同 ISA 新 profile 测试
   随 P0/P1 契约落地；测试 catalog 注入优先，插件元数据往返作为附加验证。
3. **P3.3 回归接线**：扩展 closeout/sim 脚本与 CI 矩阵，确认既有 RISC-V/
   x86/hetero 路径在 CI 必跑。
4. **P3.4 收尾**：P0–P2 完成 → 清空 ratchet 基线、删除豁免 → 所有门禁
   自测+正式检查+动态验收+回归矩阵全绿；在 `docs/memory/`、`docs/status/`
   记录收尾 evidence。

**P3 完成标准**：架构耦合门禁无豁免通过且 `--self-test` 命中每条规则；
虚拟 CPU、manifest-only SoC、同 ISA 新 profile 测试全绿；旧路径全部删除
且被禁止重现；RISC-V/x86/K230/hetero/A2/A3/CLI 回归矩阵通过。

---

## 9. 执行顺序与状态

```text
P0（契约设计与落地）
  → P1（cpu-riscv 归位，保持回归）
  → P2（cpu-arm 补齐并走通通用 boot，验证抽象）
  → P3（门禁/夹具/回归固化）
```

当前状态（2026-12-19 更新）：**P0/P1/P2/P3 已完成**。P2（D2 cpu-arm）
验收见 `d2-cpu-arm-closeout.md`；P3（D3）静态架构门禁无豁免、虚拟 CPU /
manifest-only SoC / 同 ISA 新 profile 夹具、RISC-V/x86/K230/hetero/A2/A3/CLI
回归矩阵、sim/closeout 与 CI 接线及收口 evidence 见 `d3-closeout.md`。
CPU-MOD / D3 closeout 报告位于
`workspace/instances/riscv-virt/logs/cpu-mod-closeout/`。

后续非 P3 清理项（锁策略、文档/CLI/模型语义、源码卫生等）按
`post-review-work-plan-2026-12-18b.md` 的 D4 清单继续推进。

**相关：** [[simulator-review-2026-12-18]]、
[[simulator-architecture-code-review-2026-12-18]]、
[[post-review-work-plan-2026-12-18]]、[[component-dependencies]]、
[[layer-gate-docs]]、[[machine-profile]]、
[[architecture-plan-review]]。
