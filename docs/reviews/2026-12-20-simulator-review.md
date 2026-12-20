# RhetSim 模拟器源码评审报告（2026-12-20）

> 状态：评审记录 · 2026-12-20
>
> 评审基准：`rhetsim` @ `4731e935`（评审期间工作区检出的修订；平台当前
> pin `fff229b8` 在其后 44 个提交，差异为后续 refactor，未纳入本次评审）。
> 范围：70 个 crate，约 13 万行 prod 代码 + 7.3 万行测试（`tests/`）。
> 方法：7 个并行子系统深审（CPU 核 / 中断 / 内存·DMA·IOMMU / virtio /
> PCI·hotplug·FDT·ACPI / manifest·realizer·control·CLI / K230·加速器），
> 关键结论由主会话逐条复核源码。纯静态 read-only 评审，未编译、未运行。
>
> 复核标记约定：
> - ✅已复核：主会话在本评审中亲自读过对应源码确认；
> - 🔍代理验证：子系统评审代理逐行验证；全部代理报告经抽样交叉验证可靠。
>
> 后续计划关联：`docs/status/status.json` → `PLIC-SPEC`（本报告的
> 中断子系统结论是该项计划的依据）。

## 1. 总体判断

**这是一个认真的、有真实深度的虚拟原型项目，但处于"主路径能跑、缝隙
漏水"的 v0.9 状态。** 不是玩具：RISC-V/ARM 双核都是手写解码器+解释器+
Cranelift JIT 的真模型，能真机启动 Linux（RISC-V OpenSBI/Linux、ARM64
Linux 双核 SMP、x86 走 KVM）；K230 KPU 是真指令级功能解释器，输出张量
是算出来的，不是伪造的。工程纪律罕见地好：0 个 `todo!/unimplemented!`、
分层依赖有机器门禁（`scripts/check-layer-deps.sh` 等三个脚本带自测）、
文档与代码高度同步。

**但问题也是系统性的**：guest 输入几乎不做防御性算术检查（多处可触发
宿主 panic/OOM/UB）、特权架构合规是"能启动就行"的粒度、virtio/中断/
热插拔的边角语义不闭环、控制面（session/replay/evidence）只完成一半。

## 2. 架构

### 做得好的

- **分层是真分层**。`foundation → simulator → components → entry` 依赖
  方向由带自测的门禁脚本强制（`check-layer-deps.sh` /
  `check-component-deps.sh` / `check-arch-contracts.py`），组件只依赖
  契约 crate，CPU 不依赖具体中断控制器——个人项目规模下非常少见。
- **文档与代码一致性高**。`docs/architecture/` + `docs/design/` 14 篇
  设计文档大多对应到实现，且诚实标注范围（IOMMU 明确"不做完整
  SMMUv3"、SDHCI 明确"PIO-only"）。
- **fidelity 分层合理且部分落地**：功能模型（KPU 真算）/性能模型
  （计数回放+解析时序，且**真的接到 TimingCoordinator 和 IRQ deadline
  上**，guest 能感受到建模延迟）分离；证据机制有确定性设计（host
  观测排除在 canonical digest 外）。

### 存在的问题

- **`Unit` 是 30+ 方法的 god-trait**（✅已复核
  `foundation/rhetsim-core/src/unit.rs`）。power/reset/security/
  snapshot/QMP/profile/irq/timer/transaction 每种横切能力都是
  `Option<&dyn X>` 视图 + `UnitCaps` 位图重复声明——QEMU Object 模型在
  Rust 里的移植；每加一种横切关注点就是再加一个默认 no-op 方法。
  `realize_domain_with_bindings` 460 行、`monitor::run` 350 行等大函数
  是直接后果。
- **广度优先，深度不均**。11 个参考平台（k230/riscv-virt/visionfive2/
  c908/x86-kvm/gpgpu/dc2/dc3/chiplet…）vs 核心抽象仅 8.9K 行。主路径
  （k230、riscv-virt、x86-kvm）有真实深度，其余平台大量设备落在
  `rhetsim-misc-k230-regs` 这类"读 0 写忽略"的显式桩上（桩有文档
  标注，但"支持 N 平台"的说法水分不小）。
- **关键模型重复实现**。KPU 功能解释器与 perf 回放器是两个独立实现
  （`accel-kpu/src/vm.rs` vs `perf-kpu/src/analyze.rs`），交叉校验 API
  存在但生产路径不接——已出现行为分歧（`end_pc < start_pc` 功能模型
  当成功、perf 拒绝）。`rhetsim-bus-pci` 里还有一套死的
  `PcieRootComplex` 副本。
- **死代码与文档漂移**：`SimClock`（runtime/clock.rs）无调用者、
  `vm_exit.rs`/`unit_thread.rs` 空壳、`overlap_policy` 是
  `#[allow(dead_code)]`、`MemSpace` 的 translator 存了从不用、
  `cpu.md` 声称 RISC-V 支持 KVM（代码里没有）、KPU `vm.rs` 头注释说
  "compute 未实现"（实际已实现）。

## 3. 逻辑闭环（逐条路径）

| 路径 | 状态 |
|---|---|
| UART → PLIC → mip → trap → claim/complete（level） | ✅ 闭环，2 核 Linux 启动实测 |
| PLIC 最高源（`num_sources % 32 == 0` 时源 N） | ❌ ✅已复核：位图分配 `(N+32)/32` 个 word，扫描只用 `div_ceil(N/32)` 个（`plic/src/lib.rs:81` vs `:201,245`）——默认 64 源时源 64 永远不可达，1024 满配同样中招。→ 计划 `PLIC-SPEC` |
| MSI/MSI-X（非 x86） | ❌ ✅已复核：`IrqSinkMsiSender` 只 `raise()` 永不 `lower()`，PLIC pending 永久卡死→中断风暴；addr/data 被忽略。生产上 virtio-pci 拒绝通用 PciHost 掩盖了此问题 |
| GICv3 SPI（ARM Linux 启动） | ✅ 可启动；❌ level SPI 在 ACK/EOI 后不重挂（除非源再翻转）、IROUTER 只取低 8 位（✅已复核 `gicd.rs:275`，SMP 亲和性失效）、跨 GICR/GICD 优先级不比较 |
| CPU 非法指令 → trap | ❌ ✅已复核：保留编码 `_ => 0` 静默执行，且 JIT 与解释器行为不一致（`execute.rs:247/272/295`）——guest 可见行为取决于 JIT 热度 |
| 内存访问错误 → guest 故障 | ❌ ✅已复核：`phys_read_mem` 吞错返回 0、写丢弃（riscv `machine/memory.rs:88-104`，ARM 同构），与 `cpu.md` CPU-MEM-F1 承诺直接矛盾 |
| 设备 DMA → IOMMU → 内存 | ⚠️ 部分：flat-interval 翻译器是真的（默认拒绝、R/W 权限、unmap 分裂），但 `from_mem_bus`/identity 旁路存在，`translate_any` 跨域搜索不查设备归属，fault 不投递 MSI |
| virtio（合作型 guest） | ✅ 可用（blk/net/console/rng）；❌ 恶意/异常 guest：坏描述符链**永久卡死自己的队列**且无错误状态（✅已复核 `virtqueue.rs:82-86`）、描述符索引不校验、feature 协商是摆设（✅已复核 `pci.rs:265-285`，`FEATURES_OK` 从不校验，ACCESS_PLATFORM 不协商也强制翻译） |
| 热插拔 H1/E1 | ⚠️ 骨架+fixture 可测；生产 virtio-pci 拒绝通用 PciHost（E1 只在 fixture CLI 可达）；H2/ready gate 未实现 |
| 确定性 → digest → replay | ⚠️ 一半：SHA-256 digest 是真的；但 session 模式**跳过 boot 收尾**（✅已复核 `cli/src/lib.rs:615-647`，`preparation.finish` 不执行，guest PowerOff 永不 surface）、批处理运行**不产 evidence bundle**（与 evidence.md EV1 矛盾）、replay 在 CLI 上不存在（只在 rhetsim-test）且命令参数不记录 |
| Manifest 错误 → 诊断 | ⚠️ 一半：重复/引用/边界检查强；但未知 kind、漏接 IRQ、map 失败**降级为 warning**（✅已复核 `realizer.rs:458`）——拼错一个 kind 得到一台缺硬件的"能跑"机器 |

## 4. 功能合理性

### 合理的设计

- KPU 功能模型是真材实料：GNNE 指令解释器、fp16 舍入、分组卷积
  per-row shift、ACT0 重量化，输出写回 DDR；不支持的操作显式
  `Fault::Unsupported` 而不是假输出。perf 模型诚实声明"默认参数是
  架构假设，未标定"。
- k230 媒体链路（CSI/ISP/VSE 合成帧）是**文档明示**的合成数据 +
  FNV 校验和，不是暗地伪造。
- 测试基建思路对：JIT vs 解释器随机对拍、Spike difftest、跨页/原子
  集成测试。

### 不合理/有问题的

- **difftest 的"171 个测试"名不副实**（✅已复核）：实际 baseline 是
  167 跑 + 4 跳（含 `rv64mi-p-illegal`、`ma_fetch`——正是非法指令和
  misa 这两个合规洞）；**只测解释器**（`set_jit_enabled(false)`）；
  给 Spike 开的 ISA 旗标（`smrnmi`/`zicclsm`）是**把参考模型调到实现
  的行为**而非按规范测实现；CSR 比较只覆盖 fcsr/fflags/frm，tval 不
  比较。ARM/x86 没有外部参考模型。
- **guest 可控算术是系统性软肋**，宿主 crash/OOM 面不小：DMA 引擎
  `src + off` 裸加（`io-dma/src/lib.rs:123-127`）、GPGPU VRAM
  `off + nbytes` 溢出检查（`vram_ctrl.rs:50,83`）、NPU
  `Vec::with_capacity(m*n)` 只受 guest u64 `output_len` 约束（✅已复核
  `accel-npu/src/lib.rs:558`，m=n≈33M 时通过输入上限检查后触发数 PiB
  分配 abort）、KPU 卷积 `c_out*h_out*w_out` u32 溢出索引（✅已复核
  `vm.rs:738,845`）、virtqueue 地址 `desc + index*16` 裸加（debug 构建
  panic）、SDHCI 缓冲区无视访问宽度固定推进 4 字节（✅已复核）。
  （注：评审代理最初举的 KPU 除零例子——`vm.rs:524` 的
  `i / plane`——经主会话复核**不可达**：`shape.h==0` 时 `len==0` 提前
  返回，`plane==0` 与 `len>0` 不同真；溢出索引才是真问题。）
- **JIT fast-TLB 裸指针**（✅已复核）：`unsafe impl Send/Sync` 的理由
  "同一时刻一个 hart 线程"与 MTTCG 双线程 JIT+raw 测试矛盾——Rust
  层面 UB；且绕过 MemBus 的一切（权限、安全世界、时序）。
- 报告措辞自相矛盾：perf 报告说"at a calibrated utilization"，证据
  元数据说"defaults are architectural assumptions, not calibrated"。
- `--trace exec` 会禁用 JIT——trace 模式和生产模式跑的是两个引擎。

## 5. 分系统问题清单

### 5.1 CPU（rhetsim-cpu-riscv / arm / x86、rhetsim-riscv-isa、rhetsim-tcg）

**Critical**
- C1 非法指令编码静默执行 + JIT/解释器分歧（✅已复核）：
  `isa/execute.rs:247/272/295` OP/OpImm32/Op32 保留编码落 `_ => 0`，
  把 rd 写 0 并推进 PC；JIT 对同一编码 rd 不变。AMO/CSR/FENCE 同样
  接受非法 funct3/funct5。
- C2 总线错误被吞成 0/丢弃（✅已复核）：
  `machine/memory.rs:88-104`（riscv）、`machine/ops.rs:67-77`（arm）。
- C3 JIT fast-TLB 裸指针 + `unsafe Send/Sync` 与 MTTCG 矛盾（✅已复核）：
  `engine/runner.rs:62-73`、`machine/state.rs:82-87`。
- C4 CSR 合规门控缺失（🔍代理验证）：未映射 CSR 读 0/写忽略
  （`csr.rs:366,456`）、MISA 写忽略、FP/XThead/CBO 不按 profile 门控、
  RVV 子集却对外宣称 V、`mcounteren/scounteren` 不生效。

**Major**
- M1 确定性多核模式 LR/SC 弱语义（仅按地址匹配，无值检查/失效）；
- M2 ARM WFI 是 NOP、MTTCG 睡眠钩子是桩、JIT 开 MMU 后失效
  （Linux 启动后纯解释器）;
- M3 ARM 特权范围明确偏窄（EL0/EL1、仅 4 KiB granule、无 EL2/EL3）；
- M4 规范细节偏差：trap 不清 MPRV、`mtvec` 保留模式当 direct、无
  硬件 A/D；
- M5 确定模式时间语义 = 指令计数伪时间（1 insn = 1 ns），与
  `ExecutionBackend` 契约"返回纳秒"不符；后端名恒报 `*-interp`
  即使跑 JIT；
- M6 difftest 范围与逃生口（见 §4）；
- M7 x86 KVM：`VcpuExit::Intr` 静默忽略、snapshot `NotSupported`、
  每次 exec 都 spawn helper 线程、宿主 CPUID 未过滤透传；
- M8 `cpu.md` 文档漂移（RISC-V KVM 不存在、aarch64 独立 crate 不存在、
  TCG IR 描述与实现不符——实际是 Cranelift IR + 关闭优化）。

### 5.2 中断（core irq、plic、clint、gicv3）

**Critical**
- C1 PLIC 最高源不可达（✅已复核，word 计数差一，
  `plic/src/lib.rs:81` vs `:201,245`）——→ 计划 `PLIC-SPEC`；
- C2 MSI/边沿进 PLIC 永久卡死（`IrqSinkMsiSender` 只 raise；
  `pulse` 默认 raise+lower 丢边沿）——→ 计划 `PLIC-SPEC`。

**Major**
- M1 manifest IrqDomain/MSI 路由是惰性的（`route.line` 被忽略、
  `RemapMsiSender` 丢弃 INTID）；
- M2 GICv3 level SPI ACK/EOI 后不重挂；
- M3 GICv3 `IROUTER` 解码错（✅已复核 `gicd.rs:275`，affinity 应在
  bits[63:32]，现取低 8 位——SMP 下所有 SPI 钉在 CPU 0）；
- M4 PLIC claim 不清 pending（实现注释明示为 level 重挂而保留；
  与规范 claim 清 pending + gateway 重挂模型不同，PENDING MMIO 可
  观察）——→ 计划 `PLIC-SPEC`；
- M5 RISC-V `mip.SEIP` 软件注入被 PLIC S-line 同步抹掉；
- M6 GICv3 跨 GICR/GICD 优先级不比较；`GICD_CTLR` 只建 bit 0
  （EDK2 写 ARE 后读回为 0）；
- M7 ARM WFI 从不 park、`MttcgHart` 恒报不空闲。

**Minor**：priority/threshold 未掩 3 位、`complete` 接受 irq 0、
context 数不校验（越界静默 None）、配置未校验直接 assert、
CLINT msip 忽略字节偏移/宽度。

### 5.3 内存 / DMA / IOMMU（core mem/bus/dma/iommu、dram/sram/gddr、io-dma、sdhci）

**Critical**
- C1 未对齐访问提前 `return Ok(())`，绕过越界与读写权限检查
  （✅已复核 `mem_bus.rs:137-152`；注释承认"对齐是 CPU 层契约"，
  但 DMA 等设备路径可直达）；
- C2 `atomic_rmw/atomic_cas` 只查写权限（✅已复核
  `mem_bus.rs:406,422`）——只写映射可借 RMW 读旧值；
- C3 DMA 引擎 `src + off` 裸加（✅已复核 `io-dma/src/lib.rs:123-127`），
  debug panic / release 回绕，且 initiator=0 旁路 IOMMU。

**Major**
- M1 `map()` 不执行文档声称的 strict overlap（✅已复核
  `overlap_policy` 死代码），后注册映射静默遮蔽；动态映射 TOCTOU；
- M2 `MemAccessSize::U128` 全链路静默截断为 64 位（dram/sram/gddr）；
- M3 内存后端偏移用 wrapping 加法 + 截断 cast；
- M4 CPU 侧吞总线错误（与 §5.1 C2 同源）；
- M5 DmaPort 事务不快照 stream/translation 状态，并发重绑定可混用；
- M6 `DmaPortGuestMem` 部分路径硬编码 initiator 0 / 跳过 IOMMU；
- M7 SDHCI PIO-only + 具体 guest 可见 bug（✅已复核：缓冲区读写无视
  访问宽度固定按 4 字节推进、`INT_DATA_END` 在 guest 供数前置位、磁盘
  写错误 `let _ =` 丢弃、写不落盘——`MemoryDisk` 显式易失）；
- M8 IOMMU 是 flat-interval 翻译器（符合文档范围），但
  `translate_any` 不查设备归属、IRQ remap 只查表不投递 fault MSI。

**Minor**：`MemSpace` 残留且 translator 从不被调用、`MemoryTiming`
除法静默把非法配置当 0、GDDR/SRAM 差异仅名义、`SyncBus` 饱和加法
钳时间、`data_bus` consumers 存了不用、coherence.rs 纯接口占位、
`MemBus::fence` 空实现。

### 5.4 virtio / disk-image

**Major**
- M1 feature 协商是摆设（✅已复核 `pci.rs:265-285`：
  `FEATURES_OK` 从不校验，后端不接收协商结果，ACCESS_PLATFORM 不
  协商也强制翻译）；
- M2 used-ring 发布顺序错 + 写错误被吞（✅已复核
  `virtqueue.rs:95-97`：release fence 应在 entry 写与 idx 更新之间，
  现在是两次写之后一个 fence；两次写失败仍推进 `last_avail`）；
- M3 描述符索引/队列地址不校验（✅已复核 `read_chain` 无
  `head < size` 检查；`desc + index*16` 裸加，debug 可 panic）；
- M4 backend `Err` 永久 wedge 队列（✅已复核 `virtqueue.rs:82-86`：
  `break` 不推进、不写完成、guest 无错误状态）；
- M5 virtio-net socket/TAP 宿主 RX 队列无界（远端洪泛 = 宿主内存
  无界增长）；loopback/slirp 有界，不一致；
- M6 net TX / console TX / virtio-iommu 缺 per-descriptor 长度上限；
- M7 virtio-iommu 状态字节写入 `write_addr + write_len - 4` 下溢
  （guest 控 len<4，debug panic）；
- M8 MSI-X function mask 回落 INTx 而非 hold-pending；PBA 字节索引错；
- M9 队列大小不校验（>max、0、非 2 的幂）。

**Minor**：blk 未支持类型返回 IOERR 而非 UNSUPP（Linux GET_ID 报错）、
blk 特性面窄（无 DISCARD/BLK_SIZE/MQ/indirect）、net 配置暴露未声明
字段、console 空闲轮询每链分配 1 MiB、rng 同步阻塞读、disk-image COW
overlay 只按大小绑定不按内容身份（换 base 同大小静默混旧扇区）、
qcow2 魔数误判风险。

### 5.5 PCI / hotplug / FDT / ACPI

**Critical**
- C1 通用 PciHost 的 MSI-X 永久拉高 PLIC line + 忽略 addr/data
  （✅已复核 `rhetsim-pci/src/lib.rs:824-830`；与 §5.2 C2 同源）——
  → 计划 `PLIC-SPEC`（pulse 自清除一端）。

**Major**
- M1 生产 virtio-pci 拒绝通用 PciHost——H1 E1 热插拔只在 fixture CLI
  可达；
- M2 H2 / ready gate / `HotplugContainer` / Detaching 步骤未实现；
- M3 slot 未显式声明 `domain` 时静默无 PCI host、无 slot 注册
  （`SlotSpec::domain` 文档说"默认 root"）；
- M4 SR-IOV VF config/MMIO 不受 slot presence/power 门控；
- M5 root-port secondary bus 是 guest 可写且是宿主路由键——guest
  重编号可静默移动/孤立端点；
- M6 热插拔子设备拿到空 `IrqRouter`/`UnitRegistry`；guest 电源/注意
  请求被拒静默丢弃；
- M7 PCI DT 假设 PLIC 单 cell 中断、只发 32 位 non-prefetch range、
  `interrupt-map-mask` 掩错位；
- M8 ACPI fw_cfg 路径 XSDT 校验和缺失（✅已复核
  `rhetsim-acpi/src/lib.rs:279-284`：`xsdt[9] = 0` 且 loader 只为
  tables 发 ADD_CHECKSUM）、FACS 丢失、`X_FIRMWARE_CTRL` 不补；
- M9 MSI-X mask-all 回落 INTx、unmask 不重放 pending、表写逐字节
  重放（半写条目可触发）；
- M10 PCI command 寄存器被忽略（清 MEMORY_ENABLE 不停 BAR 路由）、
  BAR0-only 且仅 dword 写、64 位探测高半返回 0（非标准）。

**Minor**：DSDT 静态 363 字节 AML（无 encoder/SSDT）、bus-pci 里死
副本 `PcieRootComplex`、FDT 解析器 `from_utf8_lossy` 长度推进、
DtbWriter phandle 只认 CellRefs 声明、热插拔 rollback 不完整
（attach 失败不 detach）、`timeout_steps` 硬编码 4。

### 5.6 manifest / realizer / runtime / control / CLI / plugin

**Critical**
- C1 session 模式跳过 boot 收尾（✅已复核 `cli/src/lib.rs:615-647`）：
  `preparation.finish`（boot.exit、dump、profile 报告、verdict）不执行；
  guest PowerOff/Failure 在交互会话永不 surface，可能空转；
- C2 session 生命周期吞运行时错误（`let _ = runtime.stop()/start()`），
  失败启动仍报 Running；shutdown 无 guest poweroff/timeout/force 序列；
- C3 realizer fail-open（✅已复核 `realizer.rs:458` 未知 kind →
  warning；map 失败/漏 IRQ 同样降级）。

**Major**
- M1 replay 不在主 CLI，命令参数不记录（重放提交 `Null`），artifact
  hash 不校验；
- M2 evidence bundle 只在 monitor/session 路径产出，批处理/CI 运行
  没有（与 evidence.md EV1 矛盾）；run-dir 全文件进 canonical digest
  边界疏松；
- M3 `ip load/unload` 仅记账不改 catalog——会话里 load 的类不可用；
  `ip install` conformance 无行为用例（坏寄存器行为的插件能过装）；
- M4 插件宿主调 entry/vtable 无 `catch_unwind`（插件 panic = 宿主崩），
  `host_log/host_dma_read/write` 无长度/指针校验，semver 只比
  major/minor；
- M5 时间模型碎片化：`SimClock` 无调用者、scheduler 私有 `now_ns`、
  MTTCG 各自推进、component `Clock` 手册化——没有单一时间权威；
  `vm_exit.rs`/`unit_thread.rs` 是空壳；
- M6 CLI 无 SIGINT 处理、monitor 分离线程不 join（库/测试场景泄漏
  线程与 fd）、session 模式无 raw 终端模式、QMP `system_reset` 是假的；
- M7 manifest 校验：flat manifest/bus 结构体无 `deny_unknown_fields`
  （拼错字段静默忽略）、语义错误无 file/line、`cpu_profile` 文档与
  实现矛盾。

**Minor**：HashMap 迭代序进诊断（power-grant 环报错不确定）、
`apply_boot_overrides` 无 SDHCI 时静默 no-op、stdio monitor 只取首
token（多词命令不可键入）、`--cross-model` 不产 evidence bundle、
大函数集中（`execute.rs` 1300 行、`session.rs` 895 行）。

### 5.7 K230 / 加速器模型

**Critical（guest 可控 → 宿主 crash/OOM）**
- C1 NPU 输出分配 `Vec::with_capacity(m*n)` 只受 guest u64
  `output_len` 约束（✅已复核 `accel-npu/src/lib.rs:558`）——数 PiB
  分配 abort；
- C2 GPGPU VRAM `off + nbytes` 溢出绕过边界检查（
  `vram_ctrl.rs:50,83`）+ `block_dim` 无界分配；
- C3 KPU 卷积 u32 溢出索引（✅已复核 `vm.rs:738,845`）、
  `l2_load_weights` 无界长度、`vec![0u8; len*element]` 无上限分配。
  （代理最初举的 MFU 除零例子经复核不可达，见 §4。）

**Major**
- M1 KPU 功能/perf 双实现分歧：功能模型 `failed_jobs` 硬编码 0、
  `end_pc < start_pc` 当成功（perf 拒绝）；perf 静默吞功能模型会
  fault 的程序；交叉校验 API 未接入生产；
- M2 AI2D 功能模型忽略 `intr_mask`（perf 遵守）——批处理 tile 的
  IRQ 序列两模型不同；无 bus 路径空配置当成功；
- M3 media/misc 类不声明 model/fidelity/metrics 元数据；
- M4 perf 模型 `TimingKind::Loose` 与 Analytical fidelity 契约不符；
- M5 NPU `clock` 死字段、GPGPU 声明 `TimingModel` 角色却不实现
  `timing_model()`、perf 报告"calibrated"措辞与证据元数据矛盾。

**说明**：KPU 功能模型本身经代理逐行验证为**真指令级解释器**
（GNNE 指令解码执行、卷积乘加、输出写回 DDR），不是 trace/perf 假象；
k230 媒体合成帧、misc 桩均有文档明示。

## 6. 值得肯定（不吹不黑中的"不黑"）

- 分层门禁 + 依赖倒置是真落地而非口号；IrqProvider/TimerSource 等
  契约把 CPU 与具体控制器解耦。
- KPU/AI2D perf 模型接到真实时序协调器，guest 感知延迟——原型
  模拟器里的少数派做法。
- 大量细节有真思考：PLIC pending 位保留实现 level 重挂、Svnapot
  64K、T-Head PTE 掩码、跨页访存切段、virtio MSI-X pending 重放、
  qcow2 压缩簇严格校验、FDT 字符串表去重。
- 测试量大（7.3 万行），且承认自己的合规缺口（canonical NaN 归一化、
  RMM 近似）——诚实。
- 合成帧/桩都有文档标注，没有把面子工程伪装成功能。

## 7. 改进优先级建议

1. **guest 输入硬化**（一处收口）：checked 算术 + 分配上限 + 非法
   编码严格 trap——覆盖 §5.3 C3、§5.7 C1-C3、§5.4 M3/M7。
2. **CPU 合规收口**：严格 decode 校验表（JIT 同 trap 路径）、总线
   错误转 guest 故障、CSR 未实现即 trap、profile 门控 FP/XThead/RVV
   宣称。
3. **difftest 反哺**：从"调到实现"改回"按规范测实现"，覆盖 JIT、
   比较全 CSR/tval/内存。
4. **控制面三半成品收尾**：session boot 收尾与 graceful shutdown、
   replay 上 CLI + 参数记录、批处理 evidence bundle。
5. **Realizer fail-closed**：未知 kind/漏 IRQ/map 失败升为错误。
6. **PLIC-SPEC**（已入计划，见 `docs/status/status.json`）。
7. **死代码清理**：SimClock、vm_exit、unit_thread、bus-pci 旧模型、
   MemSpace、overlap_policy。
8. **KPU 单一语义 oracle**：共享解释器或生产接入 job trace。

## 8. 后续计划关联

2026-12-20 全部纳入计划（`docs/status/status.json`，均为 Planned，
收敛与深入优先，铺面后置）。本报告发现 → 计划条目对账：

- 问题 1/2/3/12 → `CPU-COMPLIANCE`（非法编码 trap、总线错误转故障、
  fast-TLB 去 unsafe、CSR/misa/profile 门控）
- 问题 4 → `GUEST-HARDEN`（guest 算术与分配硬化 + fuzz）
- 问题 5 → `PLIC-SPEC`（1024 源可达、claim/pending/gateway、
  配置校验、pulse 自清除；平台特例仅经实例化配置）
- 问题 6 → `PLIC-SPEC`（pulse 端）+ `MSI-ROUTE`（IrqDomain 接线、
  生产 virtio-pci 接 PciHost）
- 问题 7 → `VIRTIO-ROBUST`
- 问题 8 → `CONTROL-CLOSE`（session 收尾、evidence bundle、replay、
  时间单一权威）
- 问题 9 → `FAIL-CLOSED`
- 问题 10 → `MEMBUS-SPEC`
- 问题 11 → `GIC-CLOSE`（GICv3/CLINT/SEIP + 工厂校验）
- 问题 13 → `KPU-ORACLE`
- 问题 14 → `HOTPLUG-H2`
- 问题 15 → `ACPI-DT-FIX`
- 问题 16 → `PLUGIN-HARDEN`
- §2 god-trait → `UNIT-CAP`（并入死代码清理）
- §4/§5.1 difftest 逃生口 → `DIFFTEST-SPEC`（依赖 CPU-COMPLIANCE）

**明确不纳入**：ITS/IMSIC/addr-data 解码、IOMMU 升 SMMUv3、
coherence/DRAM timing 真模型；ARM-M6G/DPU-SAPPHIRE 铺面后置
（仍 Planned，排在收口线之后）。
