# 异构 SoC 建模覆盖矩阵

> 状态：live 覆盖矩阵 · 2026-12-25（由 `./run.sh test a6-coverage` 校验）
>
> 把 RhetSim 作为异构 SoC 建模平台的能力拆成可验证矩阵：每个参考拓扑一列，
> 每个能力一行。`✗` 表示抽象缺口，`◐` 表示实现/扩展缺口，`✅` 表示当前抽象
> 与实现覆盖。新增拓扑先加一列，再判断是否需要改核心抽象。
>
> 设计/规范细节在模拟器仓库：
> `rhetsim:docs/architecture/domain-execution-boundary-contract.md`、
> `rhetsim:docs/design/`；实现收口与限制在 `docs/memory/`。

## 1. 参考拓扑

### DC-1：x86-KVM host + PCIe DPU（内部 RISC-V SoC）

Domain(host) 运行 x86 KVM（HostDriven），Domain(dpu.soc) 运行 4-hart RISC-V
SoC（Local scope）；跨域经 composite-owned `pcie_function` boundary。参考实例
`env/instances/x86-kvm-dpu/`，结构限制见
[`../memory/dc-1-x86-dpu.md`](../memory/dc-1-x86-dpu.md)。

- x86 machine core 只拥有 VM/vCPU、guest RAM 与 firmware flash slot/domain
  启动资源及 host 服务；COM1/CMOS/RTC/PM timer/SMI/S5/reset/fw_cfg/KVM
  service/PCI host 是经 foundation PIO 契约挂接的显式 ComponentClass 单元，
  guest RAM/firmware flash 不是 Unit，无 `builtin_devices` 旁路；guest RAM
  经 `HostMemory` target + `DmaPortGuestMem` 暴露，flat payload 走有界
  host slice 并由 ExecutionScope 单一权威管理 pause/resume。
- `rhetsim-dpu-sapphire` 是 composite PCIe endpoint ComponentClass（展开 `dpu`
  子域与 `dpu.pf` `pcie_function` boundary）；child domain 含真实 units
  （cpu0..3、DRAM、CLINT、PLIC、UART、virtio SRAM、service、doorbell/
  hostwin 等），由通用 FreeRunning scope/lifecycle 驱动（无 `DpuRunGate`）；
  root endpoint `RiscvSocDevice` 承载 PCIe config/BAR/MSI-X/SR-IOV/DMA/FLR
  与 virtio functions，boundary 提供 function-level reset 路由。

### DC-2：ARM server + SCP + PCIe 加速器

Domain(ap) 为 Arm AP，Domain(scp) 为可执行 RISC-V 子域；`mhu0` Channel 承载
`power_on scp → wait_ready → release root`；SMMU/ITS/Composite NPU 见
`tests/fixtures/manifests/dc2-ap-scp/manifest.toml`。

- 限制：无 SCP firmware/SCMI/MHU 硬件模型；SMMU 无命令队列/ATS/PRI，ITS 无
  LPI/vGIC；DC-2 不做整机启动。`smmu0`/`its0` 是 manifest 级 test double。

### DC-3：Host + CXL 内存/加速器

Host、CXL memory/device 与 ExternalDomain 的结构声明见
`tests/fixtures/manifests/dc3-cxl/manifest.toml`；chiplet die-to-die 参考见
`tests/fixtures/manifests/chiplet-d2d/manifest.toml`（CXL/chiplet 为声明与
接口；ExternalDomain 已完成 EXT-1–EXT-3：协议/传输/握手、窗口/IRQ 数据面、
时间同步、evidence、conformance 套件与 CLI boot 同步钩子）。

- 限制：CXL.io/mem/cache 数据面、HDM 实际 decode、CoherencyDomain/CXL.cache
  一致性协议、IDE/TSP 与 die-to-die 协议未实现；真实 QEMU/SystemC/RTL
  bridge 实现按规格留在外部仓/后续（仓内提供统一协议、mock 进程与
  conformance 套件）。ExternalDomain 已完成 EXT-1/EXT-2/EXT-3（rhetsim dev
  `1b8b7c53`，`./run.sh test external-adapters`）。设计规格见
  `rhetsim:docs/design/cxl-coherency.md`（2026-12-24，仅规格，实现不做）与
  `rhetsim:docs/design/external-adapters.md`（2026-12-24，EXT-1–EXT-3 已实现）。

### EM-1：K230（Linux 小核 + RT-Smart 大核 + KPU/AI2D）

Root=soc，含 little/big 执行域、IPCM Channel、媒体链与 KPU/AI2D；参考
`platforms/cpu/embedded/canmv-k230/`，实现与限制见
[`../memory/k230-k4-closeout.md`](../memory/k230-k4-closeout.md) 和
[`../memory/em-1-k230-domains.md`](../memory/em-1-k230-domains.md)。

- 限制：little/big 按声明的共享设备执行域运行（Local scope、CPU 与 boot
  资产在各自域，root=soc 设备 provider；无 adapter 折叠）；IPCM 仍是声明式
  边界，数据面由 vendor 设备承载；big 域电源门控未接；共享设备 boot 仅支持
  root provider 与显式 DTB。

### EM-2：MCU + NPU（嵌入式异构；VisionFive2 是其单 ISA 子集）

Root=SoC（应用核 + NPU + SRAM + DRAM），mcu 为 `initial_power = "off"` 的
RISC-V 子域，经 `mbox0` Channel 完成 `power_on mcu → wait_ready`；`noc0`
FabricPort 与 `mpu0` TranslationDomain 见
`tests/fixtures/manifests/em2-mcu-soc/manifest.toml`。

- 限制：NoC 无仲裁/QoS 执行，MPU 无页表，MCU 固件不在当前交付范围；
  EM-2 不做整机启动。

## 2. 能力覆盖矩阵

图例：

- `R` = 该拓扑需要；`O` = 可选/未来；`–` = 不适用
- `✅` = 当前抽象 + 实现覆盖；`◐` = 部分/需扩展；`✗` = 缺失

| 能力 | 核心抽象 | DC-1 x86+DPU | DC-2 ARM+SCP | DC-3 CXL | EM-1 K230 | EM-2 MCU+NPU |
|---|---|---|---|---|---|---|
| 多 ISA / 多执行域 | Domain + ExecutionScope | R ✅ | R ◐ | R ◐ | R ◐ | R ◐ |
| 多 OS / 裸机 / RTOS | CPU backend + BootSequencer | R ✅ | R ◐ | R ◐ | R ✅ | R ◐ |
| 管理 / 常驻域 | PowerControl + always-on | O ◐ | R ◐ | O – | R ◐ | R ◐ |
| 加速器 + 本地 SoC | Component + Container | R ✅ | R ◐ | R ◐ | R ✅ | R ◐ |
| 宿主可见设备边界 | PcieFunction / CxlBoundary | R ◐ | R ✅ | R ◐ | – | – |
| Fabric / Interconnect / NoC | FabricBoundary | R ◐ | R ◐ | R ◐ | R ◐ | R ◐ |
| 地址翻译 | TranslationDomain | R ✅ | R ◐ | R ◐ | R ◐ | R ◐ |
| 一致性 | CoherencyDomain | R ◐ | R ◐ | R ◐ | R ◐ | R ◐ |
| 中断域 | IrqDomain | R ✅ | R ◐ | R ◐ | R ✅ | R ◐ |
| 跨域通道 | ChannelBoundary | R ◐ | R ✅ | R ◐ | R ✅ | R ✅ |
| DMA | DmaPort | R ✅ | R ✅ | R ◐ | R ✅ | R ✅ |
| 电源 / 时钟 / 复位 | PowerControl + Clock/Reset 域 | R ◐ | R ◐ | R ◐ | R ◐ | R ◐ |
| 安全 / 信任域 | SecurityDomain | R ◐ | R ◐ | R ◐ | R ◐ | R ◐ |
| 启动时序 | BootSequencer | R ✅ | R ✅ | R ◐ | R ✅ | R ✅ |
| 时序 / QoS / 保真 | Boundary QoS + ModelDesc/ModelEvidence/Tolerance | R ◐ | R ◐ | R ◐ | R ✅ | R ◐ |
| 确定性 / replay | Timeline + Coordinator | R ◐ | R ◐ | R ◐ | R ◐ | R ◐ |
| 可观测性 / checker / evidence | Checker + trace + metrics | R ✅ | R ◐ | R ◐ | R ✅ | R ◐ |
| PMU / RAS / 错误注入 | observability interfaces + test doubles | O ◐ | O ◐ | O ◐ | O ◐ | O ◐ |
| 多实例 / 参数化 | Domain-scoped registry | R ✅ | R ✅ | R ✅ | R ✅ | R ✅ |

说明：

- DC-2/EM-2 的 P1 行与 P0 通用 Fabric 行当前无 `✗`（FabricPort 提供结构性
  窗口/路由，QoS/NoC 执行与 CXL 数据面仍为计划项）。
- DC-3 的 CXL/chiplet 专项为 `◐`：声明/接口已完成，ExternalDomain 已完成
  EXT-1–EXT-3：协议/传输/握手、窗口/IRQ 数据面、时间同步、evidence、
  conformance 套件与 CLI boot 同步钩子（rhetsim dev `1b8b7c53`，
  `./run.sh test external-adapters`）；真实 CXL.io/mem/cache 数据面、HDM
  decode、一致性协议、IDE/TSP、真实 QEMU/SystemC/RTL bridge 与 die-to-die
  协议仍未实现。CXL/coherency 与外部适配器规格见
  `rhetsim:docs/design/cxl-coherency.md`、`rhetsim:docs/design/external-adapters.md`
  （CXL 仅规格不实现；外部适配器桥实现按规格留在外部仓/后续）。
- PMU/RAS/error injection 仅提供接口、声明和确定性 test double（`◐`），
  不是完整硬件模型；接口见 core `observability`，CLI 可用
  `--list-observability` 查看声明。
- EM-1 的 little/big 现在是独立执行域，共享 root 的 DRAM/CLINT/PLIC/外设视图
  （`shared_devices`），并携带 per-domain `clock`；boot 使用 control 的
  `FreeRunningPlatformGroup`。见 `docs/memory/em-1-k230-domains.md`。
- A1 模型证据义务已接入 conformance/IP install：非 Functional 或带 timing
  guarantee 的 `ModelDesc` 必须声明 `ModelEvidence`（method/reference/显式
  confidence），`analytical` 只允许 low confidence，`cycle_accurate` 必须
  为 `rtl_cosim`/`silicon` + 误差界；非 Functional fidelity 无 model 声明
  直接拒绝（v1 动态插件只能声明 Functional）。内置解析/accounting 模型如实
  标为 `analytical + low`，不代表已校准或 RTL/silicon 验证。见
  `rhetsim:docs/architecture/ip-model.md` §3.1、
  `rhetsim:docs/design/evidence.md` §5.1（`A1-ME1`）。
- A2 functional/perf 交叉校验已接入 conformance 与 control checker：同一 class
  跨 fidelity 比对 canonical MMIO/IRQ/DMA 事件序列（按 `io_contract`）、
  invariant metrics（按 `preserves_invariant_metrics`），并校验
  `latency_modeled`/`deferred_completion`；非 invariant metric 用
  `ModelDesc.tolerances`（`ModelTolerance`）声明式偏差包络，KPU/AI2D/NPU
  的 loose/approximate 模型已声明精确/100% envelope。`rhetsim-control`
  提供可复用的 `CrossModelChecker` 库（finding → `Violation` →
  `CheckerBundle`）。运行时接线已落地：`--cross-model` 多趟入口对
  manifest 中多 fidelity 组件逐档重跑同一 workload，每趟收集
  `CrossModelObservation`（canonical 事件来自组件 trace 的 dma/mmio/irq
  类别、invariant metric 来自 `invariant=true` 采样、tolerance 来自
  `ModelDesc.tolerances`），全部结束后统一比较并汇入 `CheckerBundle`；
  `checker.json` 出现 `cross_model_*` 规则与 `cross_model` 摘要段（digest
  稳定），`Fail` 门禁非零退出。
  见 `rhetsim:docs/design/cross-validation.md`（`A2-CV1`）。
- A3 timing/QoS 契约已落地：foundation `rhetsim-core::qos` 定义
  `QosProfile`/`QosRequest`/`QosCompletion`/`QosModel` 与确定性
  `DeterministicQos` test double（固定延迟、带宽串行化、队列深度、FIFO/
  严格优先级仲裁，不拥有时钟）；`TimingCoordinator`/`ClockDomain` 仍是唯一
  时间推进与域时钟契约。`FabricQosDesc` 新增 `queue_depth`/`arbitration`
  并映射为 `QosProfile`，realizer 的 `FabricPortBoundary` 通过
  `Boundary::qos_profile`/`qos_plan` 提供查询接口 + 确定性 test double；
  运行时已接 timed adapter（`TimedQosAdapter` 实现 `SharedTimingModel`）：
  边界 DMA 事务自动经过（`DmaPort::with_qos`），boot 路径由
  `TimingCoordinator` 统一推进，确定性 `ready_ns` 分解经 timeline
  observed 事件（`qos.completion`）进入 evidence；队列溢出映射进 DMA
  fault 模型；跨域 MMIO 窗未接数据路径。chiplet QoS 仍为声明。
  见 `rhetsim:docs/design/timing-qos.md`（`A3-TQ1`/`A3-TQ2`）。
- B1–B4 文档/schema 收敛：`scenario.toml` schema v1 新增 `[scenario].ips`
  （`name@version`，启动 `--ip` 加载校验，证据 `ips.loaded` 记录实际版本/
  digest），冻结 `markers` 整行精确匹配/CRLF/flush/首次 `boot.marker`
  语义并补校验与测试；`docs/architecture/manifest-composition.md`（`B2-MC1`）
  冻结 document form/layered/embedded/scenario/CLI 优先级与 bus 合并规则，
  `tests/manifest/topology.rs` 增补顺序/冲突回归；契约 §3.7 写明 Passive
  Domain 限制与 Local scope + `[domains.boot]` 升级路径；`overview.md` 等
  “确定性”措辞限定到 Deterministic scope（HostDriven/FreeRunning 为
  observed + `replayable=false`）。
- 第 9 步源码 legacy/命名清理：移除 20 个组件与 fixture 的空 `register()`
  占位，统一 `rhetsim-builtin` 的 `pub use` link anchor 规则；移除未使用的
  `ComponentSource::Legacy`；`rhetsim-cache` 归档到
  `docs/archive/legacy/rhetsim-cache/`；`rhetsim-io-dma` 迁移为
  `rhetsim-io-dma` ComponentClass（Class 工厂 + realize 时注入 MemBus）并接入
  builtin 与 conformance；`kpu-vm-run` 迁到 `tools/rhetsim-kpu-vm-run/`；
  `rhetsim-manifest/src/realize/` 重命名为 `pipeline/`；架构文档旧术语与
  Boundary 归属同步清理。
- 第 10 步门禁/CI 与热点拆分：`scripts/lib/check_5a_invariants.py` 扩展为
  全 machine provider 机器名检查、quick/manifest/scenario 来源等价与单一
  `run_document -> execute`、backend 经 `unit.execution_backend()` 声明选择
  检查、组件注册 exactly-once 链接检查（依赖 + `pub use` anchor + 唯一注册
  符号，配 `rhetsim-builtin` 运行时复查）和锁 poisoning 策略检查；接入
  `test sim`、`a6-closeout` 与 `build.yml` 的 `source-gates` job。skip 统一
  经 `tests/support::skip` 记入 `RHETSIM_SKIP_REPORT`，`RHETSIM_SKIP_ALLOW`
  只放行显式白名单；`check-skip-report.py` 断言 CI 报告，rhetsim CI 的
  `cpu-compliance` job 与 `isa`/`difftest` 脚本以空白名单强制规范/Spike
  测试真实运行。KVM 测试在无 `/dev/kvm` 的主机仍可显式跳过；本地需要强制
  校验时设置 `RHETSIM_REQUIRE_KVM=1`（缺 `/dev/kvm` 直接失败）。GitHub 托管
  runner 没有 `/dev/kvm`，其白名单显式列出 KVM skip；x86 KVM smoke 与 KVM
  CLI/monitor/组件集成测试在具备 `/dev/kvm` 的本地/受管主机运行。
  热点文件按职责
  拆分（CLI boot platform、RISC-V CPU 执行/向量/FP/THead、manifest validator、
  x86 KVM memory/regs/services/SMP、control session commands/evidence）；
  生产锁统一改用 `rhetsim-core::sync` 的 poison-recovery helpers；插件 ABI
  增加结构/指针/长度上限校验与 malformed descriptor/host callback 安全测试。
  见 `rhetsim:docs/design/runtime-safety.md`。
- DC-1 已走统一的 `Manifest -> Realizer -> Scheduler/execute` 路径（quick
  provider 与 reference manifest 同构）；x86 内建设备与 DPU 子域均为显式
  units，`pcie_function` 数据面仍由 endpoint 的 `RiscvSocDevice` 承载，
  function-level reset 路由与 composite-owned 边界由契约提供。EM-1 的 IPCM
  Channel 数据面仍是 vendor 设备。见 `docs/memory/a5-closeout.md`、
  `docs/memory/x86-builtin-units.md`、`docs/memory/dpu-child-domain.md`。
- `./run.sh test a6-coverage` 解析本矩阵并强制 P0 无 `✗`、P1 有明确计划及
  PMU/RAS/error injection 的 `◐` 标注；分层依赖方向由 rhetsim
  `scripts/check-layer-deps.sh` 与 `scripts/check-component-deps.sh` 门禁
  校验。
- CPU-as-unit P0–P3 收口（静态架构门禁无豁免、虚拟 CPU / manifest-only SoC /
  同 ISA 新 profile 夹具、RISC-V/x86/K230/hetero/A2/A3/CLI 回归与 CI 接线）
  证据见 [`../memory/d3-closeout.md`](../memory/d3-closeout.md)。评审 D4
  收口（锁策略/CLI/test、文档与依赖门禁、模型语义/源码卫生）证据见
  [`../memory/d4-closeout.md`](../memory/d4-closeout.md)。
- 2026-12-25 评审 B9（组件生命周期、模型声明与设备健壮性）：I9
  `reset_domain`/`unrealize_domain`/`resolve_wake_source` 与 top-down 级联、
  Sram/Dram/Gddr 转为 Unit 生命周期并加 64 GiB 内存上限、SDHCI 契约修复并
  移出 conformance waiver（24 covered / 27 baseline waived）、KPU/AI2D perf
  模型 TIMING_ONLY 声明、IOMMU/UART/slirp/virtio-net/MSI-X 边界；证据见
  [`../memory/review-2026-12-25-b9.md`](../memory/review-2026-12-25-b9.md)。
- 2026-12-25 评审 B10a（低风险治理卫生）：ARCH-001 quick presets/SIZE ratchet/
  LAYOUT-001/002、layer/doc/skip 门禁与 CI policy、严格根 `tests/` 单布局与
  external 测试迁移、ARM 随机 difftest 与 MTTCG capability 回归、统一
  `diag::env`/tracing/evidence、Timeline 65,536 上限与截断、Session VecDeque、
  有序总线/IRQ 映射、u128 timebase、quick presets 去 panic、D6 experimental/
  unwired 口径、MSRV 1.88、DTB/FNV 去重与 ds-pro §5 Low 清理；证据见
  [`../memory/review-2026-12-25-b10a.md`](../memory/review-2026-12-25-b10a.md)。
- 2026-12-25 评审 B10b（结构重构与治理契约）：Realizer `PreparedDocument`/
  `RealizePipeline` 统一入口与 `boundary_ext` 按 kind 拆分、Session 子模块化
  与批处理/Session 共享 `SchedulerCore`、Boundary capability sub-trait 与
  类型化 `PciSlotHost`/`PciFunction`（删除 `dyn Any`/`downcast_mut`）、
  `X86Overrides`/quick presets 数据下沉 manifest 与 `manifest_overrides`
  fail-closed IRQ provider、`OrchestrationError` 分阶段错误模型（删除 `Omni*`）、
  D6 公共导出审计表（保留标注 + defer 删除/接线）、monitor/replay 装配去重
  与 SIZE 预算下调（13059/3766/567）；证据见
  [`../memory/review-2026-12-25-b10b.md`](../memory/review-2026-12-25-b10b.md)。
  后续 `e2017dfe` 对齐 B6 D2-A（ARM `mttcg_hart` 禁用）：ARM CLI boot 测试
  改为 manifest/DTB validate+dry-run 集成检查，执行语义由 ARM CPU 确定性
  组件测试覆盖，不引入 skip；`bdc3b69a` 修复 CI skip-report 步骤 YAML 续行；
  `7bddd951` 修复 CI 暴露的 ARM GICv3 timer 测试地址与 `rhetsim-external`
  stderr lock 策略，并同步平台 5A 门禁对 `x86_quick` 数据层的受保护豁免。

## 3. 缺口与优先级

| 优先级 | 缺口 | 影响拓扑 | 需要的抽象 |
|---|---|---|---|
| P0 | 通用 Fabric / Interconnect | DC-1/2/3、EM-1/2 | FabricBoundary：窗口、协议、QoS、firewall |
| P1 | TranslationDomain（SMMU/MPU/ATS/PRI） | DC-2/3、EM-1/2 | 结构性完成 Iommu-backed TranslationDomain + DMA port；真实 SMMU 命令队列/ATS/PRI 仍缺 |
| P1 | SCP/BMC 的 Channel + PowerControl 扩展 | DC-2、EM-1/2 | 结构性完成 Channel + 初始电源 + release 时序；MHU/SCMI 硬件与 PowerDomain 层次仍缺 |
| P1 | BootSequencer 多域 | 全部 | 结构性完成 typed steps、SCP-first、wait-ready、release；wake 执行与 reboot 持久化留后续 |
| P1 | IRQ domain（ITS/vGIC） | DC-2/3 | 结构性完成 IrqRemapTable-backed IrqDomain；ITS/LPI/vGIC 仅声明，仍缺硬件模型 |
| P1 | SecurityDomain | DC-2/3、EM-1/2 | 结构性完成 world/attribute 检查 test double；TrustZone/secure boot/firewall 仍缺 |
| P2 | CoherencyDomain | DC-2/3、EM-1/2 | ACE/CHI/CXL.cache 一致性协议 |
| P2 | QoS / 时序 Boundary | 全部 | 带宽/延迟/队列/仲裁 |
| P2 | CxlBoundary / Chiplet | DC-3 | 声明/接口/test double 完成；CXL/coherency 数据面规格已完成（仅规格，不实现）；IDE/TSP 与 die-to-die 协议后续 |
| P2 | ExternalDomain 进程适配器 | DC-3 | EXT-1–EXT-3 全部完成：协议/传输/握手、窗口/IRQ 数据面、时间同步、evidence、`run_conformance` 套件（test_double + stdio/Unix mock 进程）与 CLI boot 同步钩子（rhetsim-external，rhetsim dev 1b8b7c53，`./run.sh test external-adapters`）；真实 QEMU/SystemC/RTL bridge 实现按规格留在外部仓/后续 |
| P2 | Always-on / retention / wake 细化 | DC-2、EM-1/2 | PowerDomain 层次 |
| P3 | Automotive（lockstep、safety island、deadline） | 未来 | SafetyDomain + 实时 ExecutionScope |

- ARM virt 服务器任务（`PLAN-ARM-VIRT`）已进入前期工作（`ARM-VIRT-S0`
  QEMU virt 规格冻结/探针），ARM 完整 MTTCG / 跨核内存序纳入 S2/S4 工作包；
  当前仍按 D2-A 口径不暴露 ARM `mttcg_hart`、CLI ARM boot 执行测试 defer，
  待该工作包完成并验证后解除。

## 4. 维护规则

1. 新增参考拓扑：在 §1 加一段定位/限制，在 §2 加一列，并补齐 §3 的影响范围。
2. 修改能力覆盖：同步更新 §2 的 `✅/◐/✗` 标记；`✗` 必须能在 §3 找到缺口和
   计划，PMU/RAS/error injection 行保持全 `◐`。
3. 设计变化先更新模拟器仓库的架构/设计文档，再同步本矩阵与
   [`roadmap.md`](roadmap.md)；实现证据写入 `docs/memory/`。
4. 提交前运行 `./run.sh test a6-coverage`（已包含在 closeout 门禁中）。
