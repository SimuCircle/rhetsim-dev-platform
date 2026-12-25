> 本文件是历史知识库索引（收口、证据、调试经验），不是文档/计划/状态入口。
> 文档入口见 [`docs/README.md`](../README.md)，现行计划索引见
> [`docs/plans/README.md`](../plans/README.md)，live 状态见
> [`docs/status/status.json`](../status/status.json)。

## 项目、流程与总览

- [User language: Chinese](user-language-chinese.md) — 默认中文回复
- [Current plan](current-plan.md) — 当前 active queue（历史流水已归档；状态见 docs/status/status.json）
- [Release roadmap](../plans/roadmap.md) — 顶层规划 PLAN-REL（6 场景/版本列车/REL-M0–REL-M23）；顶层计划 [master-plan](../plans/master-plan.md)（PLAN-MASTER）、决策台账 [decisions](../plans/decisions.md)（DEC-001–DEC-011 decided） [proposed]
- [Plans index](../plans/README.md) — 计划体系（层级/模板/编号规范 v1.0 frozen/计划注册表）与子项目计划（DPU/ARM/GPGPU/RISC-V/RDMA）
- [Architecture work plan](architecture-work-plan.md) — 统一阶段计划/归档入口；状态只读 docs/status/status.json 生成块 [active]
- [Docs status single source](docs-status-single-source.md) — status.json 渲染 3 个状态块；status check 校验块/索引/链接/memory 状态/plan_id/跨仓引用
- [Platform model](platform-model.md) — 平台模型入口（正文在 rhetsim docs/architecture）
- [IP model](ip-model.md) — 组件/IP 模型入口（正文在 rhetsim docs/architecture；A1 ModelEvidence 证据义务见 ip-model §3.1）
- [Model cross-validation](model-cross-validation.md) — A2 canonical 事件/guarantee 消费/ModelTolerance 偏差包络与 control checker
- [Timing / QoS](timing-qos.md) — A3 QosModel/DeterministicQos 契约、ClockDomain/TimingCoordinator 关系与 FabricQosDesc 落点
- [Component platform vision](component-platform-vision.md) — 初心/原则入口（正文在 docs/reference/vision.md） [active]
- [Component Kit naming](component-kit-naming.md) — 正式名 RhetSim Component Kit (RCK)，不要叫 Component SDK
- [Manifest authoring model](manifest-authoring-model.md) — 作者面 units/buses → 展开为 domains/boundaries/scopes
- [IP protection](ip-protection.md) — IP 保护策略入口（正文在 docs/reference）
- [Licensing and attribution](licensing.md) — Apache-2.0；OpenFunTech/SimuCircle 归属与发布要求
- [Dev-platform architecture](dev-platform-architecture.md) — 两仓模型：模拟器开发仓 vs SDK 场景分发仓
- [Dev-platform layout](dev-platform-layout.md) — 仓库目录、instance 模型与 patch 层
- [Machine profiles](machine-profile.md) — 所有 machine 差异都是声明式配置，通用 runtime 解释，无 per-machine handler
- [Test layout](test-layout.md) — 集成测试在根 tests/（rhetsim-tests），target 与平台脚本映射
- [CLI options table](cli-options-table.md) — options.toml 是选项/help/校验单一事实源
- [Pull latest means platform repo too](pull-latest-platform-repo.md) — fetch 前先拉 dev-platform
- [Simulator review](simulator-review.md) — 2026-12-07 评估：真实启动强，但自注册/独立性/静默 skip 有缺口
- [RhetSim framework review](rhetsim-framework-review.md) — 2026-12-14 框架评审：双路径/双拓扑源/foundation 边界/组件链接
- [Declarative convergence](declarative-convergence.md) — 审计修复 11 步序列：11 步全部完成，已定决策与起点
- [Component dependencies](component-dependencies.md) — step 5 契约 crate/model-provider/门禁；DPU 过渡例外已在 step 6 删除
- [DPU child domain](dpu-child-domain.md) — step 6 real child units、composite factory、SharedServices、Scheduler lifecycle 电源语义
- [DMA/IOMMU boundary security](dma-iommu-security.md) — step 7 DmaPortGuestMem、TranslationDomain programming API、HostMemory target、iommu sugar
- [Architecture plan review](architecture-plan-review.md) — 2026-12-16 规划评审+源码核查：核心契约冻结正确；fidelity 证据义务/交叉校验/QoS/时钟粒度 A 组；依赖方向/双注册表/em1 adapter 源码对照
- [Code/architecture review 2026-12-17](code-architecture-review-2026-12-17.md) — 当前代码 e7ea136 对照：主干已收敛；CLI RISC-V boot 双路径、simulator→tests 泄漏、确定性元数据、A1–A3/A4 遗留
- [Source review 2026-12-17](source-review-2026-12-17.md) — 模拟器源码与源码架构评审：CLI boot 双路径、simulator→tests 泄漏、确定性元数据、遗留占位、巨型文件与门禁/测试盲区
- [Post-review work plan 2026-12-17](post-review-work-plan-2026-12-17.md) — 阶段 0 架构决策（boot/EM-1）+ 10 步修复/契约/源码卫生工作计划 [completed]
- [Simulator review 2026-12-18](simulator-review-2026-12-18.md) — 10 步完成后评审（rhetsim e16b6b6）：simulator 层 kind 特判、boot 双路径、A1–A3 运行时门禁未闭合、锁漏网与门禁盲区
- [Simulator architecture/code review 2026-12-18](simulator-architecture-code-review-2026-12-18.md) — 5ad37f3 全仓架构+代码评审：CLI 合并断裂、MemBus/DMA 安全未闭合、AI2D/NPU/SDHCI guest panic/OOM、MTTCG fence_epoch/冷 FENCE.I、A2/A3 语义缺口与元数据残余
- [Post-review work plan 2026-12-18](post-review-work-plan-2026-12-18.md) [completed]
- [Post-review work plan 2026-12-18b](post-review-work-plan-2026-12-18b.md) — 两份评审 + CPU-as-unit 合并总计划（方案 A：正确性 → CPU P0 契约 → 契约闭合 → 架构归位），阶段 A–D — 阶段 0 三项决策已定（A2/A3 先 B 后 A；kind 元数据按三条推荐锁定）+ 11 步：A1 门禁、A2/A3 文档诚实化→运行时接线、分层/双路径收敛、门禁盲区与源码卫生 [completed]
- [CPU as unit refactor plan](cpu-as-unit-refactor-plan.md) — CPU=复杂 Unit 的平台契约与 P0–P3 设计：P0 平台去架构特化契约、P1 cpu-riscv 归位、P2 cpu-arm 补齐、P3 门禁与验收 [completed]
- [x86 builtin device units](x86-builtin-units.md) — step 8 PIO 契约、显式 x86 设备 ComponentClass Unit、KVM service unit、无 builtin_devices 旁路
- [KVM pause/resume](kvm-pause-resume.md) — step 9 ExecutionScope 单一权威、backend pause 契约、flat bounded host slice、10s 默认
- [Entry/control layering](entry-control-layering.md) — step 10 slot schema 归 manifest+foundation、CLI 生产依赖收敛、fixture 移出生产 catalog
- [Layer gate and docs](layer-gate-docs.md) — step 11 layer 依赖门禁、CI/sim 接线、layering/quick-mode/x86-kvm/覆盖矩阵口径收敛
- [RhetSim code review](rhetsim-code-review-2026-12.md) — 2026-12-17 全仓代码评审（pin a9d1f09）：7 critical/55 major；分层纪律已收敛；DMA 安全、MTTCG 并发、virtio MSI-X、hotplug/IP 契约、boot 回归为高发区
- [Product & business strategy](plans/strategy.md) — 定位/开源边界/商业策略 [parked]
- [AI chip platform vision](plans/ai-chip-platform-vision.md) — 芯片开发/验证平台愿景 [parked]
- [New computing platform vision](plans/riscv-8s-dpu-vision.md) — GPGPU+DPU 新计算平台 [parked]
- [Platform support plan](plans/platform-support-plan.md) — 平台/场景矩阵与 P1 锚点 [superseded by status/coverage]

## 收口与 A7

- [A2 closeout](a2-closeout.md) — A2 v1 验收 digest c6a8de0d；四项遗留转 A5/A6
- [A3 closeout](a3-closeout.md) — Component API/配置/RegisterBank/conformance digest 1a24a370
- [A4 closeout](a4-closeout.md) — ModelDesc/模型族/metrics digest 8e4e865f
- [A5 closeout](a5-closeout.md) — boundary/DmaPort/FLR/Composite/BootSequencer/DC-2/EM-2
- [A6 closeout](a6-closeout.md) — evidence/replay/checker/observability 与 5 个 gate
- [CLI-UX P1 closeout](cli-ux-p1-closeout.md) — run/scenario、--run-time、rhetsim-test、P1 gate
- [CLI-UX P2.A](cli-ux-p2a.md) — 测试 flag 迁到 rhetsim-test，CLI 拒绝测试 flag
- [CLI-UX P2.B](cli-ux-p2b.md) — inspect/validate/evidence show、--error-json
- [CLI-UX P2.C](cli-ux-p2c.md) — JSON monitor 事件流、completion、QMP、component 子命令
- [A7.1 plugin ABI](a7-plugin-abi.md) — C ABI v1/dlopen loader/Plugin API/模板/--plugin
- [A7.2 IP packages](a7-ip-package.md) — ip.toml/本地库/conformance 门禁/ip CLI/证据
- [A7.3a dynamic topology](a7-dynamic-topology.md) — hotplug slot 框架、生命周期 hooks、slot 命令与 evidence
- [A7.3b interop boundaries](a7-external-boundaries.md) — ExternalDomain/Cxl/Chiplet 声明/校验/loopback test double
- [External adapters closeout](external-adapters.md) — EXT-1–EXT-3：rhetsim-external RHEX 协议/传输/握手、窗口/IRQ 数据面、时间同步/evidence、conformance 套件、CLI boot 同步钩子与 external-adapters 门禁
- [A7.4a slot resources](a7-slot-resources.md) — slot 域绑定、PciHost slot 模型、hotplug virtio-pci endpoint
- [A7.4b guest hotplug](a7-guest-hotplug.md) — RISC-V 启动路径接线与 guest pciehp/virtio-pci 端到端

## 启动、CPU 与 JIT

- [Linux boot to /init](linux-boot-initramfs.md) — initramfs、PLIC UART IRQ、SSTC timer
- [2-hart SMP boot](linux-boot-smp.md) — SMP kernel、per-hart PLIC/CLINT
- [D2 cpu-arm closeout](d2-cpu-arm-closeout.md) — cpu-arm 契约等价与通用 boot 收口（D2-1..D2-6、ARM64 Linux 1/2-hart、CPU-MOD closeout digest）
- [D3 closeout](d3-closeout.md) — P3 门禁/夹具/回归收口（静态门禁无豁免、Fixture A/B/C、closeout/CI 矩阵与 D3 digest）
- [D4 closeout](d4-closeout.md) — 评审 D4 收口（锁策略/skip/CLI、文档与依赖门禁、模型语义、日志/工具与源码卫生）
- [Guest harden](guest-harden.md) — GUEST-HARDEN closeout（NPU/GPGPU/KPU/io-dma/virtqueue/virtio-iommu checked 算术与有界分配、对抗性 fuzz）
- [Plugin harden](plugin-harden.md) — PLUGIN-HARDEN closeout（宿主侧 entry/vtable catch_unwind、host 回调与 RhErrorV1 有界校验、严格 SemVer/ABI 策略）
- [MemBus spec](membus-spec.md) — MEMBUS-SPEC closeout（未对齐不绕过越界/权限、atomic 双权限、strict overlap/Shadow、U128 显式拒绝）
- [CPU compliance](cpu-compliance.md) — CPU-COMPLIANCE closeout（严格 decode trap、总线错误转故障、CSR/misa WARL、FP/XThead/CBO/RVV 门控、MTTCG fast-TLB 去 unsafe）
- [PLIC spec](plic-spec.md) — PLIC-SPEC closeout（源 1..=1023 满配、claim 清 pending/level 重挂/边沿 pulse、3-bit priority/threshold、配置校验无 assert）
- [GIC close](gic-close.md) — GIC-CLOSE closeout（IROUTER affinity/CTLR、level SPI 重挂、跨 GICR/GICD 优先级、CLINT 访问宽度、SEIP 软件注入归属、配置校验无 assert）
- [MSI route](msi-route.md) — MSI-ROUTE closeout（manifest IrqDomain route 接线、通用 PciHost virtio-pci、addr/data 语义、MSI-X mask/PBA/原子表写）
- [Virtio robust](virtio-robust.md) — VIRTIO-ROBUST closeout（坏链/后端错误完成、used-ring 顺序与写失败、队列几何/大小校验、FEATURE/ACCESS_PLATFORM 协商、EVENT_IDX、长度上限与宿主 RX 有界队列）
- [Control close](control-close.md) — CONTROL-CLOSE closeout（session boot 收尾与 graceful shutdown、批处理 evidence bundle 与 canonical 边界、主 CLI replay/命令参数/产物校验、SimClock 单一时间权威）
- [Fail closed](fail-closed.md) — FAIL-CLOSED closeout（realizer 未知 kind/漏 IRQ/map 失败硬错误、manifest deny_unknown_fields 全覆盖、语义 diagnostics file:line、cpu_profile 元数据对齐与 PLIC footprint 修正）
- [ACPI-DT-FIX](acpi-dt-fix.md) — ACPI-DT-FIX closeout（fw_cfg XSDT 校验和、FACS 保留/FADT 指针、PCI DT interrupt-map 按控制器泛化、mask 0xf800/7、64 位 prefetchable 窗口）
- [KPU-ORACLE](kpu-oracle.md) — KPU-ORACLE closeout（job trace 生产接入与 function 报告 oracle、end<start/failed_jobs 对齐、AI2D intr_mask/无 bus 对齐、报告措辞与证据元数据一致）
- [UNIT-CAP](unit-cap.md) — UNIT-CAP closeout（Unit trait 身份+生命周期、unit::unit_capabilities! schema 与 UnitCapsSchema/declared_caps、class .unit_caps 派生、UnitCaps::of 单一入口、conformance role/caps 校验、UNIT-001/002 棘轮、死代码清理）
- [error rename](error-rename.md) — OmniError/OmniResult → RhetError/RhetResult 独立机械重命名（保留别名，插件 ABI 不变）
- [HOTPLUG-H2 plan](hotplug-h2-plan.md) — HOTPLUG-H2 实施方案：slot 不变式/VF 门控/真实 IRQ 接线、生产 E1、HotplugContainer、ready gate 与 H2 child-domain 热插拔 [completed]
- [HOTPLUG-H2 closeout](hotplug-h2.md) — HOTPLUG-H2 收口（slot 不变式、生产 E1、HotplugContainer/ReadyGate、domain templates/H2 child-domain 热插拔与门禁）
- [Review 2026-12-21 follow-up plan](review-2026-12-21-plan.md) — 2026-12-21 评审后续 6 批次计划：GUEST-HARDEN-2、CPU-COMPLIANCE-2、CONTROL-REGRESS、SKIP-AS-PASS、DEVICE/IRQ、时间/MTTCG [completed]
- [Review 2026-12-22 follow-up plan](review-2026-12-22-plan.md) — 2026-12-22 评审后续 5 批次计划：critical 数据竞争与 guest 崩溃/卡死、调度/预算/PMP、插件 ABI、生命周期/资源、架构 Low 收口 [completed]
- [Review 2026-12-25 fix plan](review-2026-12-25-plan.md) — 2026-12-25 双评审统一修复计划（定稿，REV-20261225）：D1–D6 先行决策 + B1–B10 批次（DMA/MMIO 死锁、插件 FFI/EXT 传输、EXT 资源与同步、架构契约、CPU/JIT、证据/replay、组件生命周期、治理收敛）[completed]
- [Review 2026-12-25 batch 1 closeout](review-2026-12-25-b1.md) — 批次 B1 收口（C1/C2/CORE-H1）：fail-closed 非 DMA 映射、UnitMemTarget 重入守卫、VirtioMmio 锁外化、NPU GEMM MAC 预算（d4f9453c）
- [Review 2026-12-25 batch 2 closeout](review-2026-12-25-b2.md) — 批次 B2 收口（插件错误缓冲/EXT 传输/SAFE-M2）：host error context 校验、EXT 非阻塞写与进程组清理、virtio-blk 描述符/预算硬化（62737350）
- [Review 2026-12-25 batch 3 closeout](review-2026-12-25-b3.md) — 批次 B3 收口（EXT 资源与传输加固）：event_results 384 KiB 预算与编码前帧检查、next_event_ns 状态门控与清理、重复 JSON 键/协议字段上限与 timeout_ms 60s、conformance 16 项负向覆盖（0356d64c）
- [Review 2026-12-25 batch 4 closeout](review-2026-12-25-b4.md) — 批次 B4 收口（EXT 同步、事件身份与 Low）：跨边界窗口别名、SimClock 单一同步权威与 stale no-op、hello/reset/shutdown 回执、事件 id/seq 校验、detail 脱敏/零长 bulk/原子掩码/尾随帧/quiesce epoch（340e8c02）
- [Review 2026-12-25 batch 5 closeout](review-2026-12-25-b5.md) — 批次 B5 收口（Domain/Boundary 与错误模型契约）：嵌套 DomainPath、确定性路径逐 quantum 同步、同步故障 fail-closed、shared-device declared Local、显式 viewless 边界、composite external owner 拒绝、跨块写事务、NoWakeSource/InFlight、I9 生命周期 ADR（76f7fed0）
- [Review 2026-12-25 batch 6 closeout](review-2026-12-25-b6.md) — 批次 B6 收口（JIT/执行后端正确性与资源）：JIT 模块释放与编译失败回退、SFENCE.VMA 本地 TB 失效、ARM JIT 预算/内存错误/SVC 取指 fault、LSE 总线原子与内存序对齐、D2-A 移除 ARM mttcg_hart、fast-TLB PMP/UnsafeCell、x86 GuestMemory/SIGUSR1 与 Dram 稳定指针（e80a5e3b）
- [Review 2026-12-25 batch 7 closeout](review-2026-12-25-b7.md) — 批次 B7 收口（RISC-V ISA/DMA 语义与 Low）：SIE/SIP mideleg 门控、PTE 读 PMP、Sv39 完整 PPN、IOMMU 映射边界切块、visible_to/initiator id、AMO aq/rl fence、Sstc menvcfg.STCE、CSR 快照 110 字段与旧布局清理、部分存储失败 epoch、MemBus 动态映射同步、MSI-X function mask 回归与 FENCE.I raw_insn（8424d0bd）
- [Review 2026-12-25 batch 8 closeout](review-2026-12-25-b8.md) — 批次 B8 收口（证据、replay 与调度控制面）：有效 manifest/overrides digest、replay timeline 路径边界、ExternalDomain 边界 replayability、canonical JSON 单一实现、event-driven untimed stop 按 quantum 分片（b759c5a4）
- [Review 2026-12-25 batch 9 closeout](review-2026-12-25-b9.md) — 批次 B9 收口（组件生命周期、模型声明与设备健壮性）：I9 reset/unrealize 级联、内存 Unit 生命周期与 64 GiB 上限、SDHCI kind/IRQ fail-closed 与 conformance、KPU/AI2D TIMING_ONLY、IOMMU 上限/查找索引、UART/slirp/virtio-net/MSI-X 健壮性（73e81557）
- [Review 2026-12-25 batch 10a closeout](review-2026-12-25-b10a.md) — 批次 B10a 收口（低风险治理卫生）：门禁补洞、严格根 tests/ 布局与 ARM/CI、skip 策略、Timeline/Session/有序映射/u128 时间/base quick presets、D6 文档与 DTB/FNV 去重、ds-pro §5 Low 清理（2d659444）
- [Review 2026-12-25 batch 10b closeout](review-2026-12-25-b10b.md) — 批次 B10b 收口（结构重构与治理契约）：Realizer 管线与 boundary 拆分、Session/双执行引擎共享核心、Boundary capability 与类型化 PCI slot host、架构策略下移与 override 去硬编码、OrchestrationError 分阶段错误模型、D6 审计与 SIZE 预算下调；follow-up 对齐 D2-A 下 ARM CLI boot 测试、修复 CI skip-report 续行并修复 ARM GICv3 测试地址/5A 门禁（7bddd951）
- [Review 2026-12-22 batch 4 plan](review-2026-12-22-b4-plan.md) — 批次 4 实施计划：DPU/PCI/virtio/热插拔生命周期、控制面/CPU 状态、JIT/DMA 资源上限 [completed]
- [Review 2026-12-22 batch 5 plan](review-2026-12-22-b5-plan.md) — 批次 5 实施计划：manifest/ACPI/conformance 边界、boot 规划与 entry 收敛、Low 清理与回归补齐 [completed]
- [Review 2026-12-22 batch 1 closeout](review-2026-12-22-b1.md) — 批次 1 紧急小修：单 hart direct-DRAM 数据竞争、DPU blk 畸形链、inner virtio 非阻塞状态机、热插拔 detach INTx
- [Review 2026-12-22 batch 2 closeout](review-2026-12-22-b2.md) — 批次 2 调度/预算/PMP：event-driven stop 时间、混合 scope 排空、JIT exec 预算与 SliceBudget overrun、PMP 区间相交
- [Review 2026-12-22 batch 3 closeout](review-2026-12-22-b3.md) — 批次 3 插件 ABI 边界：class 表 stride/总范围上限、ops 原始字节校验与 Option 空指针安全、C 头/Rust/宿主角色集合对齐
- [Review 2026-12-22 batch 4 closeout](review-2026-12-22-b4.md) — 批次 4 生命周期/控制面/资源上限：PCI/DPU/virtio FLR 与 BAR/掩码、热插拔 PW1/H2 清理、控制面/CPU 状态、JIT/DMA 上限
- [Review 2026-12-22 batch 5 closeout](review-2026-12-22-b5.md) — 批次 5 架构与 Low 收口：嵌套 composite/模板顺序、ACPI/conformance 边界、boot 规划归属、PC/PCI/DPU Low 项、线程/插件边界清理
- [GUEST-HARDEN-2 closeout](guest-harden-2.md) — 批次 1 guest 可控 OOM/卡死收口（DPU blk、KPU replay、AI2D pending、virtio-net、io-dma、console、MemChecker）
- [CPU-COMPLIANCE-2 closeout](cpu-compliance-2.md) — 批次 2 RISC-V 特权/原子/Sv39/解码/snapshot/c908v 与 ARM WFI/halt/JIT 分歧收口
- [CONTROL-REGRESS closeout](control-regress.md) — 批次 3 控制面回归收口（hotplug 单步进、SlotEndpoint 校验、graceful poweroff、IP replay/batch evidence、RunDir/observed、batch run-time/steps/slots、SIGINT、QMP reset、seed/ip.toml）
- [SKIP-AS-PASS closeout](skip-as-pass.md) — 批次 4 skip 白名单/CI 断言、ISA/Spike 无 skip job、component/arch/layer 门禁盲区、文档漂移与 KPU/virtio/PCI/disk/PciHost+IOMMU 测试补齐
- [DEVICE/IOMMU and IRQ/FDT/ACPI closeout](device-iommu-irq.md) — 批次 5 virtio-iommu 权限/DPU 强制翻译、INTx/COMMAND.MEMORY_ENABLE/内存 checked、generic PciHost+IOMMU stream 绑定、GICv3 group/EOI/并发/typed config、ARM active-child、DT/FDT 与 x86 ACPI 对齐
- [Accelerator and time/MTTCG closeout](accel-timing-mttcg.md) — 批次 6 KPU PDP 通道、TimingKind、AI2D DMA 失败语义、NPU dma_port、typed config、外设小项、MTTCG fast 移除、exec/backend_name、统一 SimClock 与精确 slice 预算
- [M6g.metal ARM64 OVMF/ACPI plan](../plans/projects/arm-m6g.md) — M6g.metal 实例、Graviton2/Neoverse N1、统一 QEMU_EFI.fd、fw_cfg MMIO/ACPI、PSCI、AlmaLinux 10 aarch64 qcow2 需求/方案/开发计划 [planned]
- [AIA false detection](aia-false-detect.md) — MTOPI/STOPI 误判导致 OpenSBI MSIP 路径坏
- [PLIC/SSTC wiring details](plic-sstc-timer.md) — context 映射、level 语义、stimecmp
- [JIT performance tuning](jit-perf-tuning.md) — tiering/fast TLB/负链优化/page-level 停止决策与 2026-12-23 基线
- [JIT experiment branches](jit-branches.md) — page-level 分支归档决策与已合并/丢失分支
- [MTTCG](mttcg.md) — 空闲 hart 线程、work clock、4/8-hart 扩展；MttcgHart/MttcgPlatform
- [CPU topology sockets](cpu-topology.md) — cpu-map socket 分组、Linux package/cluster
- [Spike difftest](spike-difftest.md) — DIFFTEST-SPEC closeout（profile ISA、全 CSR/tval/内存比较、解释器锁步 + JIT 终态对拍、3 项 profile 排除）

## K230

- [K230 reference](k230-reference.md) — 双 C908、KPU/AI2D/DPU、内存映射与启动链
- [K230 modeling plan](plans/k230-modeling-plan.md) — K0–K4 模型清单与验收 [completed; 原文归档]
- [K230 K0 spike](k230-kpu-spike.md) — GNNE/AI2D 寄存器与 K0 可行路径 [completed]
- [K230 IPCM](k230-ipcm.md) — IPCM 区/descriptor、双核命名空间与 mailbox
- [K230 official RT-Smart](k230-official-rt.md) — UART3、STIMECMP 死循环、官方镜像启动
- [K230 media chain](k230-media.md) — I2C/CSI/ISP/DSI/VSE 与 k230-media 检查
- [K230 RVV subset](k230-rvv.md) — RVV 1.0 状态/CSR/指令覆盖与 trap 约束
- [K4 closeout gate](k230-k4-closeout.md) — k230-k4 门禁、baseline 与环境
- [K230 media accelerators](k230-media-accelerators.md) — DPU/GPU/VPU 未被工作负载使用，无模型
- [K230 userspace ISA gaps](k230-userspace-isa.md) — th.srriw/向量指令缺口与 SIGILL 检查
- [K230 power/PLL/hardlock](k230-power.md) — SYSCTL 电源/PLL lock 与 mailbox 0xA0 语义
- [K230 register map](k230-register-map.md) — VO/PDMA/WDT 等窗口映射与 read-zero
- [K230 K3 KPU/AI2D](k230-k3-kpu.md) — 寄存器握手、IRQ 189/191、/dev/mem 编程
- [K230 KPU ISA](k230-kpu-isa.md) — 指令编码闭环、97 classes、反汇编与 C-model
- [K230 KPU performance device](k230-perf.md) — functional/perf 切换、延迟完成与跨模型计数
- [K230 AI2D performance device](k230-ai2d-perf.md) — AI2D perf 模型与 TilePlan 计数
- [K230 dual console](k230-dual-console.md) — RT-Smart big-core firmware、tmux 双控制台与 finisher 地址
- [K230 pipeline performance](archive/k230-pipeline-perf.md) — K7 schema-1 pipeline 报告 [archived; superseded by K8]
- [K230 pipeline steady state](k230-pipeline-steady-state.md) — schema-2 多帧 pipeline 报告与 checker

## 参考拓扑、边界与历史工作

- [Sapphire DPU plan](../plans/projects/dpu-requirements.md) — 先建模 Corundum NIC，再构建 Sapphire DPU（RISC-V 控制面、SR-IOV VF、ACL/流表、隧道、加解密/压缩、QoS、遥测、virtio-net/blk）[planned]
- [DPU roadmap](../plans/projects/dpu.md) — Sapphire DPU 代际路线：BlueField-2 基线建模 → BlueField-3/4 演进，VIRTIO-RDMA/virtio-nvme 独立项目后集成 [active]
- [Heterogeneous RISC-V SoC](hetero-riscv-soc.md) — PCIe 4-hart RISC-V SoC、DMA/IOMMU/vDPA 全栈
- [Hetero SoC instance](hetero-soc-instance.md) — x86-kvm-dpu instance 与内外 Linux 场景
- [x86 KVM](x86-kvm.md) — bzImage/ACPI/SMP、OVMF/fw_cfg、virtio-iommu/PCI、qcow2/slirp
- [DC-1 x86+DPU](dc-1-x86-dpu.md) — composite PCIe endpoint 组件、展开 child domain/boundary、RunGate
- [EM-1 K230 domains](em-1-k230-domains.md) — 共享设备域（shared_devices）little/big 独立执行、per-domain clock、IPCM Channel 与限制
- [Boundary Channel ABI](boundary-channel-abi.md) — guest Channel DTB/寄存器/PowerControl
- [Active child boot](active-child-boot.md) — 每域 boot 资产、child DTB、guest PowerControl
- [E2 unified time](e2-unified-time.md) — clock domain、timeline、SyncBus/Scheduler 确定性
- [E3 IOMMU and IR remap](e3-iommu-irq.md) — per-device domain、权限、MSI-X remap、FLR
- [D1 SR-IOV](d1-sriov.md) — PF/VF config、VF 路由、FLR、mailbox
- [D2 per-VF IOMMU](d2-vf-iommu.md) — per-VF domain、DMA 隔离、MSI-X remap
- [D3 virtio-net VF](d3-virtio-net.md) — VirtioPci VF BAR、virtio-net 数据面
- [D4 DPU benchmark](d4-dpu-benchmark.md) — VF 计数、NetTiming、矩阵与 JSON/Markdown
- [P1 checker v1 + benchmark v0](p1-checker-benchmark.md) — DMA/timing 规则与统一 evidence gate
- [P1 closeout](p1-closeout.md) — 13 步全绿与 NPU initramfs 修复
- [Boundary DMA ports](dma-port.md) — DmaPort/registry/client、DmaPortGuestMem、MemBus/HostMemory 目标与 NPU dma_port 路由
- [Composite expansion](composite-expansion.md) — child domain template、composite-owned boundary
- [Boot sequencer](boot-sequencer.md) — typed steps、SCP-first wait-ready、release AP

## 构建、发布与归档计划

- [Initramfs setup](initramfs-setup.md) — BusyBox init.sh 路径与内核配置状态
- [Soft-float BusyBox toolchain](softfloat-busybox-toolchain.md) — rv64ima lp64 musl sysroot 构建
- [Dev container image](dev-container-image.md) — P4 OCI/devcontainer 镜像与 smoke
- [SDK release chain](sdk-release-chain.md) — 两仓 SDK 0.0.3 发布链与 tag 校验
- [Scenario SDK publish follow-up](scenario-sdk-publish-followup.md) — 状态：SDK v0.0.1（env 0.0.7）与 v0.0.2（env 0.0.8）已发布，v0.0.8 与 `release.yml` `publish=true` 复验完成；待凭据收尾
- [P7 closeout](p7-closeout.md) — P7 JIT/SMP 性能与基准收口（TB cache/MemBus/解释器取指恢复、stdin 修复、验证与 pin）
- [P4 closeout](p4-closeout.md) — P4 发布自动化与运行隔离收口（release workflow/validation-only、端口分配、cgroup 限制、bwrap/OCI sandbox）
- [P3 closeout](p3-closeout.md) — P3 发布资产与 consumer CI 收口（v0.0.7 CLI/env Release、validation/consumer CI 证据）
- [M5-E plan archive](plans/m5e-vdpa-iommu.md) — IOMMU/vDPA 原计划与修正 [archived]
- [New-host bootstrap](plans/new-host-bootstrap.md) — 换机 bootstrap 清单 [archived]
- [Simulator platform roadmap](plans/simulator-platform-roadmap.md) — P0/P1/P2 早期路线图 [archived]
- [P0 development plan](plans/p0-dev-plan.md) — B1→B2→B3→GPGPU/DRAM 步骤 [completed]
- [P1 development plan](plans/p1-dev-plan.md) — RISC-V+NPU/DPU SR-IOV/NPU 垂直切片 [completed]
- [NPU ABI](plans/npu-abi.md) — NPU MMIO/descriptor/IRQ/驱动 ABI（v0.1 已实现初版） [active]
- [RVV + Xgpu ISA draft](plans/rvv-gpgpu-isa-draft.md) — VLEN=256 与私有 MMA 编码草案 [proposed]


## 归档快照（不参与链接检查）

- [Architecture work plan archive](archive/architecture-work-plan-2026-12.md) — 2026-12 旧架构计划快照
- [Roadmap archive](archive/roadmap-2026-12.md) — 2026-12 旧 roadmap 快照
- [Current plan archive](archive/current-plan-2026-12.md) — 2026-12 旧执行流水
- [K230 modeling plan archive](archive/k230-modeling-plan-2026-12.md) — K230 K0–K8 计划与进展原文快照
- [Simulator legacy roadmap](archive/sim-legacy/05-roadmap.md) — 模拟器仓库旧 roadmap
- [Simulator legacy roadmap (zh)](archive/sim-legacy/05-roadmap.zh-CN.md) — 旧 roadmap 中文版
- [CPU modularization plan](archive/sim-legacy/cpu-mod-2026-12.md) — CPU-MOD 收口计划快照（移出模拟器设计文档）
- [Layering migration record](archive/sim-legacy/layering-migration-2026-12.md) — 分层迁移阶段与重命名记录
- [Control-flow 5A history](archive/sim-legacy/simulator-control-flow-5a-2026-12.md) — 控制流现状与 5A 迁移批次
- [CLI-UX plan snapshot](archive/sim-legacy/cli-ux-plan-2026-12.md) — CLI-UX 评审/分期/收口记录
- [Platform-model plan snapshot](archive/sim-legacy/platform-model-plan-2026-12.md) — 平台模型阶段映射与分期
- [IP model draft snapshot](archive/sim-legacy/ip-model-ip-toml-draft-2026-12.md) — 早期 ip.toml 交付包草案
