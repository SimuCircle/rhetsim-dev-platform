---
name: master-plan
plan_id: PLAN-MASTER
description: "功能模拟器顶层计划：基于 PLAN-REL 的工作流拆分、REL-M0–REL-M8 执行细节、交付物与验收门、依赖/关键路径、资源/风险与子项目映射"
status: proposed
metadata:
  type: project
---

# 功能模拟器顶层计划（Master Plan）

> 状态：**提案（proposed）· 2026-12-22**。依据 [`roadmap.md`](roadmap.md)
> （`PLAN-REL`）派生，回答“如何达成”；规划级范围/版本/时间窗以 roadmap 为准。
> 决策见 [`decisions.md`](decisions.md)（`DEC-001`–`DEC-006` 待冻结；`DEC-007` 已决策）。
>
> 基线：dev-platform `v0.4.1`，模拟器 pin `72cc7fb0`。范围：**功能模拟器**
> （functional）口径；估算基准：**1 名主程 + AI 协作**，复用现有底座，每阶段
> 含测试/证据/文档；若 2–3 人并行可明显压缩。
>
> 相关：[`plans/README.md`](README.md)、
> [`../status/roadmap.md`](../status/roadmap.md)、
> [`../status/coverage.md`](../status/coverage.md)、
> [`../memory/MEMORY.md`](../memory/MEMORY.md)。

## 1. 基线：源码现状盘点（2026-12-22，pin `72cc7fb0`）

| 场景 | 当前源码状态 | 主要缺口 |
|---|---|---|
| **1. x86-kvm** | ✅ `x86-kvm` 实例完整：OVMF+ACPI、virtio-pci、virtio-iommu、SR-IOV/vDPA、热插拔；`x86-kvm-dpu` 已有 baremetal/inner/shell/vdpa/sriov/virtio 场景 | 发布工程：OVMF/镜像目前是宿主本地资产；P3 consumer CI 未完成（P4 发布自动化/运行隔离已收口） |
| **2. K230 嵌入式 AI** | ✅ K1–K8 能力 + K4 门禁：C908 双核、Linux+RT-Smart、KPU/AI2D 功能/性能模型、媒体链 | 公开可复现资产：vendor K230 SDK v2.0 / 官方 SD 镜像 / kmodel 不在 `./run.sh fetch` 里，需要获取脚本+hash 或公开替代 |
| **3. RISC-V server（Spinel）** | ✗ 只有 `riscv-virt` 2-hart；PLIC/CLINT/Sstc 有，AIA 明确未实现（CSR trap），无 H 扩展/SMMU/NUMA server 拓扑 | 需要新建 `spinel` 平台/实例、多域参考拓扑、多核 SMP 启动、server 基线定义；`riscv-virt` 的 virtio-pci 路径未接通（文档要求用 virtio-mmio） |
| **4. ARM server** | ◐ `rhetsim-cpu-arm` 有 AArch64 执行 + cortex-a53/57/72 profile，ARM64 Linux DTB boot 测试存在 | 无 Neoverse N1、无 ARM ACPI describer、无 OVMF/fw_cfg MMIO/PSCI、无 GICv3 ITS/LPI、无 SMMU、无 M6g 平台/实例；`projects/arm-m6g.md` 的 `ARM-S0`–`ARM-S6` 已写好但未执行 |
| **5. x86-kvm + Sapphire DPU** | ◐ `rhetsim-dpu-sapphire` 是 composite endpoint：func0=`RiscvSocDevice`（内部 4-hart RISC-V 控制域 + DRAM/CLINT/PLIC/UART/virtio SRAM/service/doorbell），可选 func1=`virtio-blk`（SRAM 或 inner Linux），已有 SR-IOV VF virtio-net；有自研 `hetero_pci.ko` + UAPI | **缺 Corundum NIC 组件**（无寄存器/队列/descriptor/DMA/MSI-X/包数据面）；host-visible virtio-net 只有 VF，没有 PF；Gen1 的 func0 应是 Corundum PF 而非 RiscvSocDevice；无 RDMA/RoCE、VIRTIO-RDMA、virtio-nvme、GPUDirect、e-switch |
| **6（6.1/6.2）. x86-kvm + Sagora GPGPU** | ✗ `rhetsim-gpgpu-hetero` 约 1.4k 行：host 侧功能/解析模型，MMIO 寄存器 + VRAM，SIMT warp（4 线程，2 SM，RV64I 整数子集，无 FP/向量/共享内存/barrier/原子），上限 65536 线程/1M steps；`x86-kvm-gpgpu` 实例 README 明确“无 PCIe function、无 guest driver” | 需要：PCIe EP 化、真 SIMT/向量/矩阵 ISA 与共享内存/同步、FP16/BF16/INT8、队列/doorbell/MSI-X/DMA/FLR/IOMMU、guest 驱动、编译器/运行时/算子库、模型加载与开源小模型端到端；当前模型无法承担 LLM |
| **6（6.3）. 多卡 GPGPU over DPU RDMA** | ✗ 仓库无任何 RDMA/RoCE/virtio-rdma/virtio-nvme 代码；仅有 virtio-net 的 null/loopback/user/tap/socket 后端、DmaPort/TranslationDomain、SR-IOV/FLR 可复用 | VIRTIO-RDMA 规范+设备+RDMA 引擎、Linux 驱动+rdma-core provider、GPGPU VRAM peer memory/GPUDirect、多卡虚拟链路 |
| **共性底座（内置组件与机制）** | ✅ Component Kit（内置 `ComponentClass` 全能力）、启动期动态插件 ABI v1 简单设备、Domain/ExecutionScope/Boundary、`PciHost`/`PciFunction`/multifunction/SR-IOV/FLR、virtio 现代 PCI+virtqueue、ACPI/FDT、DMA/IOMMU、evidence/replay/checker、CLI/QMP；Session IP 注册/live 计数与 `<unit-id>.dma` `DmaPort`/`TranslationDomain` 绑定已闭合；2026-12-22 评审 5 批次已收口 | 非 x86 PCIe：`rhetsim-bus-pci` 通用 ECAM/MMIO/DT 和 generic virtio-pci attach 有，但 `VirtioPciHost::attach_pcie_endpoint` 只有 x86 KVM 实现，ARM/RISC-V 挂 DPU/GPGPU 需要补；外部 IP 的 DT/ACPI、ModelDesc/evidence、复合/PCIe/CPU ABI 属 ABI v2（`DEC-007`，不阻塞 v1.0） |
| **外部 IP（ABI v1，DEC-007）** | ✅ 外部动态 IP 简单设备：显式 `ip.toml`、MMIO/IRQ/DMA/简单 memory、Functional fidelity、Session `ip load/unload` 与 live instance 计数、`<unit-id>.dma` `DmaPort`/`TranslationDomain` 绑定（平台有边界无匹配时 fail-closed）；DPU/GPGPU/Corundum/CPU 首版按内置参考模型交付 | ✗ `ComponentBehavior`/`SystemDescriber`（DT/ACPI）、`ModelDesc`/evidence/metrics、timer/async/生命周期与 PCIe endpoint/composite/executable、CPU/exec ABI 属 ABI v2（post-v1.0，`DEC-007` 触发）；非 Functional fidelity 在 v1 load 阶段拒绝 |

源码落点（便于开工时直接定位）：

- DPU：`repos/rhetsim/components/accel/rhetsim-dpu-sapphire/`（`endpoint.rs`、
  `class.rs`、`device.rs`、`blk.rs`）、`foundation/rhetsim-pci/`、
  `components/virtio/rhetsim-virtio/`、`software/hetero/guest/hetero_pci.c` +
  `software/hetero/firmware/`、`env/instances/x86-kvm-dpu/`。
- GPGPU：`repos/rhetsim/components/accel/rhetsim-gpgpu-hetero/`（`lib.rs`、
  `cmd_proc.rs`、`sm.rs`、`vram_ctrl.rs`、`class.rs`）、
  `env/instances/x86-kvm-gpgpu/`、`platforms/device/gpgpu/hetero/`。
- Servers：`components/cpu/rhetsim-cpu-arm/`（`isa/profile.rs`）、
  `components/cpu/rhetsim-cpu-riscv/`、`components/intc/rhetsim-intc-gicv3/`、
  `foundation/rhetsim-acpi/`、`platforms/cpu/server/`、
  `env/instances/canmv-k230/`、`env/instances/riscv-virt/`。
- 发布：`scripts/package-rhetsim-release.sh`、`scripts/package-sdk-env.sh`、
  `docs/ops/release.md`、`env/instances/*/instance.toml`。

## 2. 发布验收门（Definition of Done）

最低发布口径（功能模拟器，不含时序签核）：

- 场景 1–6（场景 6 含 6.1 / 6.2 / 6.3）全部**端到端功能闭环**，并明确分级
  `Supported / Preview / Planned`；
- 主流开源软件栈直接跑：OpenSBI/U-Boot/OVMF/ACPI/DT、Linux 发行版、
  `virtio-net`/`virtio-blk`、`rdma-core`/`perftest`、开源小模型推理；个别
  必要驱动以“手动支持驱动”清单化，源码/ABI/构建脚本公开；
- DPU 路径是真实 PCIe 语义（无绕过 PCIe/MMIO/DMA/中断的模型后门）；
  LLM 计算确实在建模 GPGPU 上执行（非 host fallback），固定模型/量化/
  上下文/输出与 CPU 参考对齐；
- 每个支持场景有：公开资产或获取方式+hash、一条命令可复现脚本、CI
  （无 skip-as-pass）、证据包/日志、已知限制；
- 对外定位：功能模拟器；性能/cycle-accurate/FPGA 是后续阶段（Non-goals
  见 [`roadmap.md`](roadmap.md) §4）。

## 3. 工作流与里程碑分解（REL-M0–REL-M8）

工作流总览：

| 工作流 | 对应里程碑 |
|---|---|
| **WS-FOUND** 公共底座与契约（PCIe/virtio/IOMMU/DMA/证据/平台） | `REL-M0` 及全程支撑 |
| **WS-REL** 发布工程与公开资产（CI、OVMF/镜像/rootfs 资产、容器） | `REL-M0`、`REL-M1`、`REL-M8` |
| **WS-DPU** Corundum NIC + Sapphire DPU（含 2a 集成） | `REL-M2`、`REL-M3`、`REL-M5` |
| **WS-GPG** Sagora GPGPU（6.1/6.2） | `REL-M4`、`REL-M5`（6.3 对接） |
| **WS-RDMA** VIRTIO-RDMA / virtio-nvme / GPUDirect / 多卡 | `REL-M5` |
| **WS-ARM** ARM server（M6g.metal） | `REL-M6` |
| **WS-RVSRV** RISC-V server（Spinel） | `REL-M7` |
| **WS-COMPLIANCE** 合规、许可与品牌 | `REL-M0`、`REL-M8` |

### REL-M0 — 收口、契约冻结与发布地基（约 3–4 周，2027-01）

- 把 2026-12-22 评审已收口项固化为回归基线；处理 P3（consumer CI）、
  P7 做决策（P4 发布自动化/运行隔离已收口）。
- 冻结 6 组契约/决策（见 [`decisions.md`](decisions.md)）：DPU Gen1 布局与
  Corundum 版本/驱动（`DEC-002`）；GPGPU ISA/执行/ABI 与 LLM 目标
  （`DEC-001`）；VIRTIO-RDMA/GPUDirect（`DEC-003`）；ARM M6g 与 RISC-V
  Spinel 的 server 基线（`DEC-004`）；发布节奏（`DEC-005`）与合规/命名
  （`DEC-006`）；外部 IP ABI v1 边界与 ABI v2 工作流（`DEC-007`，已决策，
  落档并固化为回归）。
- 发布资产可重复化：x86 OVMF 构建脚本（目前是缓存文件）、AlmaLinux/
  kernel/rootfs 获取脚本+hash、K230 vendor 资产方案、容器/Quick Start
  骨架、公开 CI。
- **出口**：契约文档评审通过；`DEC-001`–`DEC-007` 落档（`DEC-007` 已 decided）；干净环境 CI 基线绿。

### REL-M1 — 开发者预览 v0.1（2–3 周，与 REL-M0 尾部并行）

- 轨道 A（早发布换反馈）：`riscv-virt` Linux（1/2/4/8-hart、
  virtio-blk/net/console）、K230（Linux+RT-Smart+KPU/AI2D 最小 AI 负载）、
  `x86-kvm`（OVMF/ACPI+virtio-pci/virtio-iommu）三条黄金路径。
- 发布 CLI+env 资产、容器/Quick Start、公开文档、good-first-issue、
  公开 CI/证据。
- **出口**：外部用户按文档一条命令跑通；CI 真执行不靠 skip；打 `v0.1`
  dev preview。**不把首发押在 DPU/GPGPU 上。**

### REL-M2 — Corundum NIC 独立组件（4–6 周）

- 新增 `rhetsim-net-corundum-pci`（名称可按组件命名规范定）：PCIe function
  config/BAR/64-bit BAR、Corundum CSR 寄存器表（reset/RO/RW/W1C）、TX/RX
  队列/descriptor/doorbell、DMA 走 `DmaPort`/IOMMU、MSI-X/mask/PBA/INTx、
  link/MAC/统计、loopback/socket 网络后端；单元 + 集成测试。
- x86-kvm 宿主接真实 Corundum Linux 驱动 probe + 收发闭环（若驱动配合有
  风险，REL-M0 先用最小测试模块验证，最终以真实驱动为验收；备选驱动明确
  标为手动支持）。
- **出口**：`lspci`/probe/队列建立/收发/统计/错误路径/IOMMU 测试通过，
  可复现脚本+evidence；对应 [`projects/dpu.md`](projects/dpu.md)
  的 `DPU-M0`→`DPU-M2` 独立部分。

### REL-M3 — DPU Gen1（4–6 周，依赖 REL-M2）

- 重构 `rhetsim-dpu-sapphire` 的 function/backend 注册：**Gen1 profile =
  单 PCIe EP 多 function**：
  - `func0` Corundum NIC host PF；
  - `func1` virtio-net PF（modern virtio-pci，复用 `rhetsim-virtio-net`）；
  - `func2` virtio-blk PF（复用 `rhetsim-virtio-blk`，SRAM 或 inner 存储
    后端）；
  - 内部 4-hart RISC-V 控制域保留为内部域（管理 function/队列/复位/
    配置）+ 最小内部 e-switch/转发（virtio-net ↔ Corundum uplink 或
    loopback）。
- 多 function 公共语义：Header Type multifunction、独立 BAR/MSI-X/FLR/
  IOMMU/DMA stream、slot power/reset；保留现有 SR-IOV VF 能力作为 Gen2
  素材。
- `x86-kvm-dpu` Gen1 场景：`lspci -nn` 三 function、Corundum/virtio_net/
  virtio_blk 驱动 probe、`dmesg` 干净、Corundum 收发、virtio-net ping/TCP、
  virtio-blk `fio`/文件系统/rootfs、FLR 隔离；证据+CI。
- **出口**：[`projects/dpu.md`](projects/dpu.md) Gen1 exit
  criteria 全过；可作 **Hero Release v0.5**。
- 拆出并后置：DPU Gen2 拆为 **2a**（VIRTIO-RDMA/virtio-nvme + GPUDirect +
  最小 RoCE，发布必需）和 **2b**（VF/多 PF、PCIe switch/热插拔、
  e-switch/representor、RShim/管理面，Preview/后续），避免阻塞。

### REL-M4 — Sagora GPGPU 6.1/6.2（16–24 周，最长路径；REL-M0 先做 ISA/驱动 spike）

- **6.1（约 8–12 周）**：
  - 冻结 GPGPU ISA/执行模型/kernel ABI；升级 `rhetsim-gpgpu-hetero`：
    多 SM、SIMT + 向量/矩阵原语（FP16/BF16/INT8 及 FP32）、共享内存/
    barrier/原子、异步命令队列/doorbell/completion/MSI-X、确定性执行；
    功能执行器用 Rust 在设备模型内实现（不能是 host 旁路）。
  - PCIe EP 化：config/BAR/VRAM 窗口、DMA、IOMMU、FLR；`x86-kvm-gpgpu`
    从 root-domain 设备改为真实 PCIe function。
  - Leo-Linux guest 驱动 + 用户态运行时；最小 kernel 提交/结果校验，
    `lspci`/probe/`dmesg`/证据。
  - **出口**：6.1 单卡 EP 功能闭环。
- **6.2（约 8–12 周，接续/部分并行）**：
  - 编译器/运行时/算子/模型加载：优先复用开源推理栈的后端适配（例如
    ggml/llama.cpp 或等价路径）并补齐 transformer 必需算子（GEMM、
    Attention、RoPE、RMSNorm、Softmax、采样、tokenizer/模型加载），或最小
    自有编译器/算子集——REL-M0 定（`DEC-001`）；
  - 固定一个开源小模型（建议 0.5B–1.5B，如 Qwen2.5-0.5B /
    TinyLlama-1.1B，int8/int4，短上下文+16–64 token 生成），在建模 GPGPU
    上端到端推理，输出与 CPU 参考对齐，声明仿真耗时预算，证明无 host
    fallback；VRAM 导出/peer memory 接口为 6.3 准备；
  - **出口**：**Hero Release v0.8**，GPGPU LLM 端到端证据+CI。

### REL-M5 — RDMA / VIRTIO-RDMA + GPUDirect + 多卡（10–16 周，依赖 REL-M3 + REL-M4；REL-M1 起可先并行做 spec）

- **REL-M5a**：vFabricHub 出 `VIRTIO-RDMA v0.1` 规范 + 设备模型（modern
  virtio-pci，virtqueue/控制队列；RDMA 引擎支持 RoCEv2 风格 RC QP、MR/
  MKEY、RDMA READ/WRITE、CQ/事件、错误/复位语义）；虚拟链路/switch（复用
  virtio-net 的 loopback/socket 后端思路，先单实例内多 DPU）。
- **REL-M5b**：Leo-Linux 提供手动支持的 GPL 内核模块 + `rdma-core` provider
  （libibverbs）；标准 `rdma-core`/`perftest`（`ibv_devices`、
  `ibv_rc_pingpong`、读写测试）可枚举并跑通；源码/构建脚本公开，矩阵中
  标为手动支持驱动。
- **REL-M5c**：GPUDirect RDMA——Sagora GPGPU VRAM 经 TranslationDomain/DmaPort
  暴露为 peer memory，MR 注册后 DPU RDMA 直读/直写 VRAM；先 1:1
  `x86-kvm + GPGPU + DPU`，再多卡：单实例内 2 对（2 GPGPU + 2 DPU）经
  虚拟 RoCE 链路做多卡通信 workload（send/recv/allreduce 的功能正确性），
  确定性可复现；跨实例 socket 可选后补。
- **出口**：场景 6.3 验收通过，**v0.9**。
- 独立轨道（不阻塞 6.3）：`virtio-nvme` spec/设备/驱动约 4–8 周；可作为
  Gen2 2a 的扩展或后续版本。

### REL-M6 — ARM server（M6g.metal）（6–10 周，可与 REL-M4/REL-M5 并行）

- 按 [`projects/arm-m6g.md`](projects/arm-m6g.md)
  的 `ARM-S0`–`ARM-S6` 执行：ARM64 OVMF `QEMU_EFI.fd` 构建+缓存清单、
  `M6g.metal` 实例、`neoverse-n1` profile + MIDR/ID 寄存器、ARM ACPI
  describer + fw_cfg MMIO、PSCI、`m6g-metal`/`graviton2` 平台、cpus/memory
  可配置、AlmaLinux 10 aarch64 经 OVMF+ACPI 到 userspace、2-hart SMP、
  PSCI 关机、自动化测试/文档。
- **REL-M0 需定（`DEC-004`）**：基线用 `virtio-mmio` 还是 `virtio-pci`；
  若 server 要挂 PCIe 设备，需补 **GICv3 ITS/LPI + 非 x86
  `attach_pcie_endpoint`**（建议先交 virtio-mmio 基线，PCIe 作为明确
  Preview/后续）。
- **出口**：`./run.sh test m6g-metal` 通过+证据。

### REL-M7 — RISC-V server（Spinel）（6–10 周，REL-M6 后或并行）

- REL-M0 冻结最小多域基线（`DEC-004`）：参考平台 `spinel`+实例、域定义
  （如 2 domain/socket × 4 hart）、每域 CLINT/PLIC/时钟、域间内存窗口/互联
  边界、多域 boot sequencing；Linux SMP（≥4–8 hart）+ OpenSBI/U-Boot + DT
  到 userspace + workload；复用 Domain/ExecutionScope/Boundary。
- 若基线需要 PCIe：补通用非 x86 PCIe host/endpoint attach
  （`rhetsim-bus-pci` + `VirtioPciHost` 实现 + MSI 路由），可与 ARM 共享；
  明确后置项（AIA、H 扩展/EL2、SMMU、ACPI、NUMA 深化、虚拟化）。
- **出口**：Spinel 启动 Linux SMP+证据。

### REL-M8 — Release hardening / v1.0（4–6 周）

- 全场景 Supported/Preview/Planned 矩阵；公开资产/构建脚本（x86+ARM
  OVMF、kernel/rootfs/initramfs、K230 资产获取、LLM 模型 hash、手动驱动
  源码）；一命令容器示例；公开 CI 从干净环境跑通且无 skip-as-pass；
  P3 consumer CI；文档/Quick Start/已知限制；合规审计
  （QEMU TCG 洁净室口径、LICENSE/NOTICE、CLA/DCO、BlueField 仅架构参考
  声明、旧品牌映射）；证据包/digest；外部设计伙伴按文档复现；打 `v1.0`。

### Post-v1.0 — 外部 IP ABI v2（触发式，`DEC-007`）

- **定位**：post-v1.0 独立工作流，不阻塞 `REL-M8` / v1.0；默认 2028-Q2
  之后按触发条件评估启动。
- **范围**：`ComponentBehavior`/`SystemDescriber` 描述符与外部设备
  DT/ACPI 描述；`ModelDesc`/`ModelEvidence`/metrics/trace 跨 ABI；
  显式 `DmaPort`/IOMMU 绑定与 TranslationDomain 交互；timer/async/tick
  与 quiesce/shutdown/reset/FLR/power/snapshot 生命周期；必要的 PCIe
  endpoint/composite/executable/CPU 扩展及更广 conformance。
- **触发条件**（任一满足即评估启动）：外部闭源/商业 IP 需要以动态插件
  交付且超出 ABI v1 简单设备；外部设计伙伴/合同要求完整外部 IP 接口；
  `REL-M8` 复盘确认 v1 ABI 稳定、无阻塞缺陷且资源允许。
- **入口/出口**：启动时新增决策冻结 ABI v2 兼容策略与里程碑；出口为
  外部参考 IP 通过 ABI v2 conformance、`DEC-007` 范围全部验收且不回归
  v1 ABI 边界。

## 4. 时间线与关键路径（示意）

| 时间（基准：1 主程+AI） | 里程碑 |
|---|---|
| 2027-01 | `REL-M0` 契约/收口/发布地基 |
| 2027-02 | **v0.1 开发者预览**（`REL-M1`：RISC-V virt + K230 + x86-kvm 基线） |
| 2027-Q1/Q2 | `REL-M2` Corundum NIC 独立组件 |
| 2027-05 | **v0.5 DPU Gen1 Hero**（`REL-M3`：Corundum + virtio-net + virtio-blk 三 function） |
| 2027-09/10 | **v0.8 GPGPU Hero**（`REL-M4`：PCIe EP + 驱动/运行时/编译器 + 开源小模型） |
| 2027-12/2028-01 | v0.9 GPUDirect RDMA + 多卡（`REL-M5`，场景 6.3） |
| 2028-03 | `REL-M6` ARM server（M6g.metal）+ `REL-M7` RISC-V server（Spinel） |
| 2028-Q2 | **v1.0 全场景发布**（`REL-M8`） |
| 2028-Q2 后（触发式） | 外部 IP ABI v2（`DEC-007`；不阻塞 v1.0） |

- **关键路径**：`REL-M0 → REL-M4（GPGPU EP/驱动 → LLM）→ REL-M5c
  （GPUDirect/多卡）→ REL-M8`；第二条是 `REL-M0 → REL-M2 Corundum →
  REL-M3 DPU Gen1 → REL-M5a/b → REL-M5c`。两条在 `REL-M5c` 汇合，所以
  **`REL-M5a` 的 VIRTIO-RDMA spec/设备最好在 `REL-M1`–`REL-M3` 期间先并行
  起步**。
- 若目标压缩为“只发 DPU Gen1 + GPGPU 开源大模型”的 hero 版：可跳过
  `REL-M5`/`REL-M6`/`REL-M7`，约 **8–10 个月**（2027-Q3/Q4）。
- 若只有 1 人串行：全场景约 **14–18 个月**；有 2–3 人并行（一人
  DPU/RDMA、一人 GPGPU、server 后续）可压缩到约 **10–12 个月**。工期
  最大不确定性在 `REL-M4` 的 6.2（编译器/运行时/模型适配）和 `REL-M2`
  的 Corundum 真实驱动兼容性。

## 5. 范围与依赖约束

- **DPU Gen2 拆分**：2a（发布必需）= VIRTIO-RDMA/virtio-nvme + GPUDirect
  + 最小 RoCE 数据面；2b（Preview/后续）= VF/多 PF、PCIe switch/热插拔、
  e-switch/representor、RShim/管理面。2b 不阻塞 v1.0。
- **GPGPU 分阶段（都属于场景 6）**：6.1 单卡 EP 功能闭环（PCIe/驱动/队列/
  DMA/MSI-X/FLR/最小 kernel）；6.2 完整软件栈 + LLM + GPUDirect 显存导出；
  6.3 GPUDirect RDMA + 多卡（GPGPU + DPU）；6.3 不另立为场景 7。
- **Server 顺序**：ARM（M6g）先做模板，再带 RISC-V server（Spinel）；
  两者共用的非 x86 PCIe host/ITS/端点 attach 单列工作包。
- **先独立后集成**：VIRTIO-RDMA、virtio-nvme 作为 vFabricHub 独立
  spec/组件先行验收，再作为 DPU function 集成。
- **每个里程碑的出口都必须有**：公开资产或获取方式、脚本化验收命令、
  CI/evidence、文档与已知限制；未达到的场景只能标 Preview/Planned。

## 6. 主要风险与缓解

| 风险 | 缓解 |
|---|---|
| GPGPU 全栈范围膨胀（ISA→编译器→算子→模型） | `REL-M0` 先冻结最小 ISA/ABI/模型口径（`DEC-001`）；优先复用开源编译器/推理后端；固定模型/量化/token 数；分 6.1/6.2 验收 |
| Corundum 真实驱动兼容性 | `REL-M0` 先做驱动 probe spike+契约抽取（RTL/头文件/驱动）；失败则最小手动驱动兜底并在矩阵中如实标注 |
| VIRTIO-RDMA 无主线内核驱动 | 接受“手动内核模块 + rdma-core provider”路径，先保证标准用户态/工具可跑 |
| 非 x86 PCIe/ITS 缺口 | 基线先用 virtio-mmio；明确 PCIe Preview，或单列 4–6 周 PCIe host/ITS 工作包 |
| 仿真速度/公开资产 | 固定小模型/量化/上下文；公布仿真耗时预算；K230 vendor 资产给获取脚本+hash；容器化黄金路径 |
| 注意力被多条线摊薄 | 严格按关键路径排；DPU Gen2 拆 2a/2b；Gen3/融合 CPU/CXL 明确出范围 |
| 外部 IP/ABI 范围膨胀 | `DEC-007` 冻结 ABI v1 简单设备边界；DPU/GPGPU/Corundum/CPU 首版走内置参考模型；ABI v2 仅在触发条件满足后单独立项 |

## 7. 子项目计划映射

| 子计划 | 层级/状态 | 当前文档 | 对应里程碑与分工 |
|---|---|---|---|
| `PLAN-DPU` | 子项目计划 / active | [`projects/dpu.md`](projects/dpu.md) | 维护 DPU Gen1/Gen2 功能范围与 exit criteria（本地里程碑 `DPU-M0`–`DPU-M5`）；Gen1=`REL-M2–REL-M3`，2a=`REL-M5`，2b 后置 Preview，Gen3 仅内部长期路线 |
| `PLAN-DPU-REQ` | 需求背景 / planned | [`projects/dpu-requirements.md`](projects/dpu-requirements.md) | Corundum NIC 寄存器/队列/驱动契约抽取与两阶段需求/方案素材；`REL-M2` 背景 |
| `PLAN-ARM-M6G` | 子项目计划 / planned | [`projects/arm-m6g.md`](projects/arm-m6g.md) | ARM server 阶段 `ARM-S0`–`ARM-S6` 实现与验收标准；对应 `REL-M6` |
| `PLAN-GPGPU-ISA` | 设计输入 / proposed | [`../memory/plans/rvv-gpgpu-isa-draft.md`](../memory/plans/rvv-gpgpu-isa-draft.md) | GPGPU ISA 草案，作为 `REL-M4` 的输入；与 Sagora GPGPU ISA 的关系由 `DEC-001` 决定 |
| `PLAN-GPGPU` | 子项目计划 / planned | [`projects/gpgpu.md`](projects/gpgpu.md) | Sagora GPGPU 6.1/6.2/6.3（本地里程碑 `GPGPU-M0`–`GPGPU-M4`）；`REL-M4`（6.1/6.2）、`REL-M5`（6.3 VRAM 导出）；依赖 `DEC-001` |
| `PLAN-RVSRV` | 子项目计划 / planned | [`projects/riscv-server.md`](projects/riscv-server.md) | RISC-V server（Spinel）最小多域基线（本地阶段 `RVSRV-S0`–`RVSRV-S5`）；对应 `REL-M7`；依赖 `DEC-004` |
| `PLAN-RDMA` | 子项目计划 / planned | [`projects/rdma.md`](projects/rdma.md) | VIRTIO-RDMA / GPUDirect / 多卡（本地里程碑 `RDMA-M0`–`RDMA-M5`）；对应 `REL-M5`；依赖 `DEC-003` |
| `PLAN-ARCH` / live | 常设工作流 | [`../status/roadmap.md`](../status/roadmap.md)、[`../memory/current-plan.md`](../memory/current-plan.md) | 仍由 `status.json` 驱动；本计划确认前为 proposed，REL-M0 决策确认后由 `status.json` 跟踪里程碑与 active queue |

## 8. 变更控制

- 规划级变更（场景/版本/时间窗）→ 修改 [`roadmap.md`](roadmap.md)，必要时在
  [`decisions.md`](decisions.md) 新增/替代 `DEC`。
- 本计划在规划边界内滚动调整 → 更新 §3–§7 的依赖、验收门、风险与子计划
  映射；不改变 `roadmap.md` 的范围。
- 子项目计划在顶层计划边界内迭代 → 不反向修改本计划；影响里程碑时先改
  本计划再改子计划。
- 执行状态只更新 [`../status/status.json`](../status/status.json) 并
  `./run.sh status render`；验收证据写 `reviews/`、`memory/` 或证据包。
