---
name: master-plan
plan_id: PLAN-MASTER
description: "功能模拟器顶层计划：基于 PLAN-REL 的工作流拆分、REL-M0–REL-M23 执行细节、交付物与验收门、依赖/关键路径、资源/风险与子项目映射"
status: proposed
metadata:
  type: project
---

# 功能模拟器顶层计划（Master Plan）

> 状态：**提案（proposed）· 2026-12-22**。依据 [`roadmap.md`](roadmap.md)
> （`PLAN-REL`）派生，回答“如何达成”；规划级范围/版本/时间窗以 roadmap 为准。
> 决策见 [`decisions.md`](decisions.md)（`DEC-001`–`DEC-010` 已 decided；`DEC-011` 待冻结）。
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
| **1. x86-kvm** | ✅ `x86-kvm` 实例完整：OVMF+ACPI、virtio-pci、virtio-iommu、SR-IOV/vDPA、热插拔；`x86-kvm-dpu` 已有 baremetal/inner/shell/vdpa/sriov/virtio 场景 | 发布工程：OVMF/镜像目前是宿主本地资产；P3 consumer CI 与 P4 发布自动化/运行隔离已收口；**v1.1.x 新增 VFIO（REL-M13 / v1.1.0）+ vfio-user GPGPU（REL-M14 / v1.1.1，`DEC-009`，Supported）；v1.0.0 含 cmodel 外部组件接入（REL-M10 / v0.9.0）与 SystemC（REL-M11 / v0.9.1）前置项** |
| **2. K230 嵌入式 AI** | ✅ K1–K8 能力 + K4 门禁：C908 双核、Linux+RT-Smart、KPU/AI2D 功能/性能模型、媒体链 | 公开可复现资产：vendor K230 SDK v2.0 / 官方 SD 镜像 / kmodel 不在 `./run.sh fetch` 里，需要获取脚本+hash 或公开替代 |
| **3. RISC-V server（riscv-virt → Spinel）** | ✗ 只有 `riscv-virt` 2-hart；PLIC/CLINT/Sstc 有，AIA 明确未实现（CSR trap），无 H 扩展/SMMU/NUMA server 拓扑 | **Step 1 `riscv-virt`（REL-M9 / v0.8.0）**：完整 QEMU RISC-V virt 功能规格（`rv64`/`rv32`/`max`、512 CPU/4 sockets、CLINT/ACLINT、PLIC/AIA APLIC/IMSIC、8 virtio-mmio、PCIe/ECAM/MMIO、fw_cfg/flash/UART/RTC、ACPI/DT、OpenSBI/Linux SMP、SYS IOMMU）；**Step 2 Spinel（REL-M16 / v1.3.0）**：多域/多 socket 拓扑、域间互联/内存窗口、Spinel 平台/实例、专属设备（复用 Step 1；`PLAN-RVSRV` / `DEC-008`） |
| **4. ARM server（aarch64-virt → M6g.metal）** | ◐ `rhetsim-cpu-arm` 有 AArch64 执行 + cortex-a53/57/72 profile，ARM64 Linux DTB boot 测试存在 | **Step 1 `aarch64-virt`（REL-M8 / v0.7.0）**：无完整 QEMU ARM virt 平台（`cortex-a72`/`neoverse-n1`/`neoverse-n2`/`max`、OVMF/ACPI/fw_cfg/PSCI/GICv2/v3/v4/ITS/LPI、32 virtio-mmio、PCIe/ECAM/MMIO/highmem、SMMUv3、CXL/DIMM、512 CPU/highmem、ACPI/DT）；**Step 2 M6g.metal（REL-M15 / v1.2.0）**：Graviton2/M6g 平台、64 核/256 GiB 规格、NVMe/EBS、ENA、M6g 实例/拓扑（复用 Step 1 N1/PCIe/ITS；`PLAN-ARM-M6G` / `DEC-006`） |
| **5. x86-kvm + Sapphire DPU** | ◐ `rhetsim-dpu-sapphire` 是 composite endpoint：func0=`RiscvSocDevice`（内部 4-hart RISC-V 控制域 + DRAM/CLINT/PLIC/UART/virtio SRAM/service/doorbell），可选 func1=`virtio-blk`（SRAM 或 inner Linux），已有 SR-IOV VF virtio-net；有自研 `hetero_pci.ko` + UAPI | **缺 Corundum NIC 组件**（无寄存器/队列/descriptor/DMA/MSI-X/包数据面）；host-visible virtio-net 只有 VF，没有 PF；Gen1 的 func0 应是 Corundum PF 而非 RiscvSocDevice；无 Gen2 的 PCIe switch/管理 function/NVMe emulation/virtio-net PF/原生 PCIe RDMA/GPUDirect，无 Gen3 multi-host/virtio-fs/e-switch |
| **6（6.1/6.2）. x86-kvm + Sagora GPGPU** | ✗ `rhetsim-gpgpu-sagora` 约 1.4k 行：host 侧功能/解析模型，MMIO 寄存器 + VRAM，SIMT warp（4 线程，2 SM，RV64I 整数子集，无 FP/向量/共享内存/barrier/原子），上限 65536 线程/1M steps；`x86-kvm-gpgpu` 实例 README 明确“无 PCIe function、无 guest driver” | 需要：PCIe EP 化、真 SIMT/向量/矩阵 ISA 与共享内存/同步、FP16/BF16/INT8、队列/doorbell/MSI-X/DMA/FLR/IOMMU、guest 驱动、编译器/运行时/算子库、模型加载与 70B 级开源大模型推理（多卡、短上下文短输出、仅推理）；当前模型无法承担 LLM |
| **6（6.3）. 多卡 GPGPU over DPU RDMA** | ✗ 仓库无任何 RDMA/RoCE/原生 PCIe RDMA 网络 PF/RDMA 引擎代码；仅有 virtio-net 的 null/loopback/user/tap/socket 后端、DmaPort/TranslationDomain、SR-IOV/FLR 可复用 | 原生 PCIe RDMA 网络 PF + RDMA 引擎、Linux 手动驱动+rdma-core provider、GPGPU VRAM peer memory/GPUDirect、多卡虚拟链路 |
| **共性底座（内置组件与机制）** | ✅ Component Kit（内置 `ComponentClass` 全能力）、启动期动态插件 ABI v1 简单设备、Domain/ExecutionScope/Boundary、`PciHost`/`PciFunction`/multifunction/SR-IOV/FLR、virtio 现代 PCI+virtqueue、ACPI/FDT、DMA/IOMMU、evidence/replay/checker、CLI/QMP；Session IP 注册/live 计数与 `<unit-id>.dma` `DmaPort`/`TranslationDomain` 绑定已闭合；2026-12-22 评审 5 批次已收口 | 非 x86 PCIe：`rhetsim-bus-pci` 通用 ECAM/MMIO/DT 和 generic virtio-pci attach 有，但 `VirtioPciHost::attach_pcie_endpoint` 只有 x86 KVM 实现，ARM/RISC-V 挂 DPU/GPGPU 需要补；外部 IP 的 DT/ACPI、ModelDesc/evidence、复合/PCIe/CPU ABI 属 ABI v2（`DEC-001`，不阻塞 v1.0） |
| **外部 IP（ABI v1，DEC-001）** | ✅ 外部动态 IP 简单设备：显式 `ip.toml`、MMIO/IRQ/DMA/简单 memory、Functional fidelity、Session `ip load/unload` 与 live instance 计数、`<unit-id>.dma` `DmaPort`/`TranslationDomain` 绑定（平台有边界无匹配时 fail-closed）；DPU/GPGPU/Corundum/CPU 首版按内置参考模型交付 | ✗ `ComponentBehavior`/`SystemDescriber`（DT/ACPI）、`ModelDesc`/evidence/metrics、timer/async/生命周期与 PCIe endpoint/composite/executable、CPU/exec ABI 属 ABI v2（post-v1.0，`DEC-001` 触发）；非 Functional fidelity 在 v1 load 阶段拒绝 |

源码落点（便于开工时直接定位）：

- DPU：`repos/rhetsim/components/accel/rhetsim-dpu-sapphire/`（`endpoint.rs`、
  `class.rs`、`device.rs`、`blk.rs`）、`foundation/rhetsim-pci/`、
  `components/virtio/rhetsim-virtio/`、`software/hetero/guest/hetero_pci.c` +
  `software/hetero/firmware/`、`env/instances/x86-kvm-dpu/`。
- GPGPU：`repos/rhetsim/components/accel/rhetsim-gpgpu-sagora/`（`lib.rs`、
  `cmd_proc.rs`、`sm.rs`、`vram_ctrl.rs`、`class.rs`）、
  `env/instances/x86-kvm-gpgpu/`、`platforms/device/gpgpu/sagora/`。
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
  `virtio-net`/`virtio-blk`/NVMe、`rdma-core`/`perftest`、70B 级开源大模型
  推理（多卡、短上下文短输出、仅推理）；个别必要驱动以“手动支持驱动”
  清单化，源码/ABI/构建脚本公开；
- DPU 路径是真实 PCIe 语义（无绕过 PCIe/MMIO/DMA/中断的模型后门）；
  LLM 计算确实在建模 GPGPU 上执行（非 host fallback），固定 70B 级模型/量化/
  短上下文/短输出与 CPU/参考实现对 align；
- 每个支持场景有：公开资产或获取方式+hash、一条命令可复现脚本、CI
  （无 skip-as-pass）、证据包/日志、已知限制；
- **VFIO / vfio-user（`DEC-009`）**：仅 x86-kvm 宿主/guest；VFIO（REL-M13 /
  v1.1.0）真实 PCI/PCIe 设备直通；vfio-user（REL-M14 / v1.1.1）先实现
  一版 GPGPU；两项均要求 `Supported`（post-v1.0）；
- **外部组件接入**：REL-M10 / v0.9.0 cmodel、REL-M11 / v0.9.1 SystemC、
  REL-M22 / v1.9.0 QEMU 案例；基于 EXT 适配器协议 + ABI v1；
- 对外定位：功能模拟器；性能/cycle-accurate/FPGA 是后续阶段（Non-goals
  见 [`roadmap.md`](roadmap.md) §4）。

## 3. 工作流与里程碑分解（REL-M0–REL-M23）

工作流总览：

| 工作流 | 对应里程碑 |
|---|---|
| **WS-FOUND** 公共底座与契约（PCIe/virtio/IOMMU/DMA/证据/平台） | `REL-M0` 及全程支撑 |
| **WS-REL** 发布工程与公开资产（CI、OVMF/镜像/rootfs 资产、容器） | `REL-M0`、`REL-M1`、`REL-M12`、`REL-M23` |
| **WS-DPU** Corundum NIC + Sapphire DPU（Gen1 → Gen2 → Gen3） | `REL-M2`、`REL-M3`、`REL-M5`、`REL-M19` |
| **WS-GPG** Sagora GPGPU（6.1/6.2、多卡、v2） | `REL-M6`、`REL-M7`、`REL-M20` |
| **WS-RDMA** 原生 PCIe RDMA 网络 PF / GPUDirect | `REL-M4`、`REL-M7` |
| **WS-VFIO** x86-kvm VFIO 真实设备直通 + vfio-user GPGPU 设备 | `REL-M13`、`REL-M14` |
| **WS-EXT** cmodel / SystemC / QEMU 外部组件接入案例 | `REL-M10`、`REL-M11`、`REL-M22` |
| **WS-SNAP** 快照 / 恢复 / 确定性回放 | `REL-M21` |
| **WS-ARM** ARM server：Step 1 `aarch64-virt` + Step 2 M6g.metal | `REL-M8`、`REL-M15` |
| **WS-RVSRV** RISC-V server：Step 1 `riscv-virt` + Step 2 Spinel | `REL-M9`、`REL-M16` |
| **WS-COMPLIANCE** 合规、许可与品牌 | `REL-M0`、`REL-M12`、`REL-M23` |

### REL-M0 — 收口、契约冻结与发布地基（约 3–4 周，2027-01）

- 把 2026-12-22 评审已收口项固化为回归基线；P7 做决策（P3 consumer CI 与
  P4 发布自动化/运行隔离已收口）。
- 冻结/确认契约/决策（见 [`decisions.md`](decisions.md)）：DPU 代际布局与
  Corundum 版本/驱动（`DEC-002`，已 decided）；GPGPU ISA/执行/ABI 与 LLM
  目标（`DEC-003`，已 decided）；原生 PCIe RDMA 网络 PF/GPUDirect
  （`DEC-004`，已 decided）；ARM `aarch64-virt`（`DEC-005`，已 decided）；
  ARM M6g.metal（`DEC-006`，已 decided）；RISC-V `riscv-virt`（`DEC-007`，
  已 decided）；RISC-V Spinel（`DEC-008`，已 decided）；VFIO/vfio-user
  （`DEC-009`，已 decided）；发布节奏与支持等级（`DEC-010`，已 decided）；
  外部 IP ABI v1 边界与 ABI v2 工作流（`DEC-001`，已 decided）；合规与品牌
  （`DEC-011`，待定）。
- 发布资产可重复化：x86 OVMF 构建脚本（目前是缓存文件）、AlmaLinux/
  kernel/rootfs 获取脚本+hash、K230 vendor 资产方案、容器/Quick Start
  骨架、公开 CI。
- **出口**：契约文档评审通过；`DEC-001`–`DEC-011` 落档（`DEC-001`–`DEC-010`
  已 decided；`DEC-011` 待定）；干净环境 CI 基线绿。

### REL-M1 — 开发者预览 v0.1.0（2–3 周，与 REL-M0 尾部并行）

- 轨道 A（早发布换反馈）：`riscv-virt` Linux（1/2/4/8-hart、
  virtio-blk/net/console）、K230（Linux+RT-Smart+KPU/AI2D 最小 AI 负载）、
  `x86-kvm`（OVMF/ACPI+virtio-pci/virtio-iommu）三条黄金路径。
- 发布 CLI+env 资产、容器/Quick Start、公开文档、good-first-issue、
  公开 CI/证据。
- **出口**：外部用户按文档一条命令跑通；CI 真执行不靠 skip；打 `v0.1.0`
  dev preview。**不把首发押在 DPU/GPGPU 上。**

### REL-M2 — Corundum NIC 独立组件 v0.2.0（4–6 周）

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

### REL-M3 — DPU Gen1 Hero v0.2.1（4–6 周，依赖 REL-M2）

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
- **出口**：[`projects/dpu.md`](projects/dpu.md) Gen1 exit criteria 全过；
  **v0.2.1 Hero Release**。

### REL-M4 — RDMA：原生 PCIe RDMA 网络 PF / GPUDirect v0.4.0（10–16 周）

- 原生 PCIe RDMA 网络 PF + RDMA 引擎契约/设备模型（自有 Vendor/Device ID、
  PCIe config/BAR/MSI-X/队列/doorbell/UAPI；RoCEv2 风格 RC QP、MR/MKEY、
  RDMA READ/WRITE、CQ/事件、错误/复位语义）；虚拟链路/switch
  （loopback/socket 后端）。
- Leo-Linux 手动支持的 GPL 内核模块 + `rdma-core` provider；标准
  `rdma-core`/`perftest` 可枚举并跑通；源码/构建脚本公开，矩阵中列手动支持
  驱动。
- **GPUDirect 1:1**：Sagora GPGPU VRAM 经 TranslationDomain/DmaPort 暴露为
  peer memory；MR 注册后 RDMA 直读/直写 VRAM；先 `x86-kvm + GPGPU + DPU`
  1:1。
- **出口**：RDMA 设备/驱动/工具/GPUDirect 1:1 验收通过，可复现脚本+evidence；
  **v0.4.0**。

### REL-M5 — DPU Gen2 BlueField-2 strict（集成 RDMA）v0.5.0

- 在 DPU Gen1 基础上实现严格 BlueField-2 host-visible baseline：
  PCIe switch（upstream/downstream）、RShim-like 管理 function、
  virtio-net/blk/NVMe emulation PF/VF（static/hotplug PF + SR-IOV VF +
  SF representor）、原生 PCIe RDMA 网络 PF + GPUDirect RDMA 集成；
- **multi-host 不纳入 Gen2**，放 Gen3（REL-M19）；
- 复用 REL-M4 的 RDMA 引擎/驱动/provider 与 REL-M3 的 Gen1 基线；
- **出口**：Gen2 exit criteria 全过，**v0.5.0**。

### REL-M6 — GPGPU Sagora v0.6.0（16–24 周，最长路径）

- **6.1**：冻结 GPGPU ISA/执行模型/kernel ABI；升级
  `rhetsim-gpgpu-sagora`：多 SM、SIMT + 向量/矩阵原语、共享内存/barrier/
  原子、异步命令队列/doorbell/completion/MSI-X、确定性执行；PCIe EP 化；
  guest 驱动 + 用户态运行时。
- **6.2**：编译器/运行时/算子/模型加载；固定 **70B 级开源大模型推理**
  （多卡、短上下文短输出、仅推理）；输出与 CPU/参考实现对齐，证明无 host
  fallback；VRAM 导出/peer memory 接口为 GPUDirect 准备。
- **出口**：Sagora GPGPU 6.1/6.2 端到端证据+CI，**v0.6.0**。

### REL-M7 — 多卡 GPUDirect（2 GPGPU + 2 DPU）v0.6.1

- 在 REL-M4（RDMA/GPUDirect）与 REL-M5（DPU Gen2）基础上，单实例内
  **2 对（2 GPGPU + 2 DPU）** 经虚拟 RoCE 链路进行多卡通信 workload
  （send/recv/allreduce 的功能正确性），确定性可复现；跨实例 socket 可选；
- 复用 REL-M6 GPGPU 的 VRAM peer memory 接口；
- **出口**：多卡功能正确性、可复现、evidence+CI；**v0.6.1**。

### REL-M8 — ARM server Step 1：aarch64-virt 完整 QEMU virt v0.7.0

- 按 [`projects/arm-virt.md`](projects/arm-virt.md) 的 `ARM-VIRT-S0`–
  `ARM-VIRT-S6` 执行：完整 QEMU ARM `virt` 功能规格——完整地址布局/
  machine options、GICv2/v3/v4 + ITS/LPI/GICv2M、32 virtio-mmio、PCIe
  root complex/ECAM/MMIO/PIO/highmem、SMMUv3、CXL fixed windows/root
  bridges、DIMM/NVDIFF 热插拔、512 CPU/highmem、Generic Timer/PMU、
  PL011/PL031/GPIO/flash、ACPI/DT、PSCI、EDK2 ArmVirtQemu
  `QEMU_EFI.fd` + ACPI、AlmaLinux 10 aarch64 到 userspace；CPU 仅 AArch64
  `cortex-a72`（默认）/`neoverse-n1`/`neoverse-n2`/`max`，不提供 32-bit
  `cortex-a15` 默认。
- **出口**：`./run.sh test aarch64-virt` 通过+证据；规格对照逐项验收，
  **v0.7.0**。

### REL-M9 — RISC-V server Step 1：riscv-virt 完整 QEMU virt v0.8.0

- 按 [`projects/riscv-virt.md`](projects/riscv-virt.md) 的 `RV-VIRT-S0`–
  `RV-VIRT-S6` 执行：完整 QEMU RISC-V `virt` 功能规格——最多 512 CPU/
  4 sockets、CPU `rv64`（默认）/`rv32`/`max`、CLINT/ACLINT、PLIC、AIA
  `aia=none|aplic|aplic-imsic` + `aia-guests`、8 virtio-mmio、PCIe host
  bridge/ECAM/PIO/MMIO/high MMIO、fw_cfg、flash 2 banks、NS16550 UART、
  Goldfish RTC、SiFive Test、platform bus、可选 `riscv-iommu-sys`、ACPI
  （默认 on）/DT、OpenSBI + Linux SMP 到 userspace；默认 CPU H 扩展。
- **出口**：`./run.sh test riscv-virt` 通过+证据；规格对照逐项验收，
  **v0.8.0**。

### REL-M10 — cmodel 外部组件接入案例 v0.9.0

- 基于 `ExternalDomainBoundary` + EXT/RHEX v1 外部适配器协议 + ABI v1；
- 外部 C/C++ cmodel 作为独立进程经 `unix`/`stdio` transport 接入，实现
  hello 握手、窗口窗口读写/原子操作、IRQ、时间同步、生命周期、evidence；
- 公开可复现示例、CI/evidence、已知限制；
- **出口**：cmodel 案例按 `Supported` 验收，**v0.9.0**。

### REL-M11 — SystemC 外部组件接入案例 v0.9.1

- 基于同一 EXT/RHEX v1 协议；外部 SystemC 模型（TLM/端口桥）作为独立进程
  接入，保持进程边界；
- 覆盖窗口、IRQ、时间同步、生命周期、evidence；
- **出口**：SystemC 案例按 `Supported` 验收，**v0.9.1**。

### REL-M12 — Release hardening / v1.0.0

- 严格 v1.0：6 个发布场景（场景 1–6，其中场景 6 含 6.1/6.2/6.3）全部达到
  `Supported`，且全部 exit criteria 达成；任一场景未达 `Supported`，不得
  发布 `v1.0.0`；
- 全场景 Supported/Preview/Planned 矩阵；公开资产/构建脚本（x86+ARM
  OVMF、kernel/rootfs/initramfs、K230 资产获取、LLM 模型 hash、手动驱动
  源码）；一命令容器示例；公开 CI 从干净环境跑通且无 skip-as-pass；
  文档/Quick Start/已知限制；合规审计（QEMU TCG 洁净室口径、
  LICENSE/NOTICE、CLA/DCO、BlueField 仅架构参考声明、旧品牌映射）；
  证据包/digest；外部设计伙伴按文档复现；
- 前置：REL-M10/REL-M11 外部组件接入案例已完成；
- **出口**：发布 **v1.0.0**。

### REL-M13 — VFIO v1.1.0

- x86-kvm 宿主/guest 真实 PCI/PCIe 设备直通（`DEC-009`）；
- 覆盖 IOMMU/DMA 映射、MSI-X/INTx、FLR/reset、设备生命周期、与模拟设备
  共存；
- **出口**：VFIO 达 `Supported`，exit criteria/公开资产/CI/evidence 完整，
  **v1.1.0**。

### REL-M14 — vfio-user（GPGPU）v1.1.1

- x86-kvm 下先实现一版 GPGPU vfio-user 设备（Sagora GPGPU 作为 vfio-user
  设备接入 guest，`DEC-009`）；
- 不扩展其他 vfio-user 设备类型；
- **出口**：vfio-user GPGPU 案例达 `Supported`，**v1.1.1**。

### REL-M15 — ARM M6g.metal Step 2 v1.2.0

- 在 REL-M8 `aarch64-virt` 基础上交付：Neoverse N1/Graviton2 profile、
  `m6g-metal`/`graviton2` 平台与 `M6g.metal` 实例、64 核/256 GiB 规格
  配置/ACPI/GICR/内存布局验证、NVMe/EBS、ENA、M6g 设备/UEFI/ACPI 拓扑；
  复用 Step 1 PCIe/ITS/LPI/highmem/SMMUv3 等；
- 明确不复制 AWS Nitro 固件/专有行为/性能/周期模型；列偏差与合规清单；
- **出口**：M6g 完整对标按 exit criteria 验收，**v1.2.0**。

### REL-M16 — RISC-V Spinel 自定义 Server Step 2 v1.3.0

- 在 REL-M9 `riscv-virt` 基础上交付：Spinel 多 domain/socket 拓扑
  （建议 2 domain/socket × 4 hart，S0 冻结）、每域 CLINT/PLIC/AIA/时钟、
  域间内存窗口/互联边界、多域 BootSequencer/OpenSBI/Linux SMP、
  Spinel 平台/实例、专属设备、Deterministic/FreeRunning 与 evidence；
- 对照 RISC-V Server Platform Specification 1.0 输出 gap 矩阵并审计/补齐；
- 明确后置/按需：SMMU 深化、NUMA 深化、server 级虚拟化；
- **出口**：Spinel 按 exit criteria 验收，**v1.3.0**。

### REL-M17 — virtio-nvme v1.4.0

- v2.0 扩展项：`virtio-nvme` 前端/设备能力（不改变 DPU Gen2 BlueField-2
  baseline；DPU Gen2 仍以 NVMe emulation 为标准存储路径）；
- **出口**：功能/回归/公开证据通过，**v1.4.0**。

### REL-M18 — virtio-rdma v1.5.0

- v2.0 扩展项：`virtio-rdma` 内部引擎/后续演进能力（不改变 DPU Gen2
  host-visible 原生 PCIe RDMA 网络 PF 前端）；
- **出口**：功能/回归/公开证据通过，**v1.5.0**。

### REL-M19 — Sapphire DPU Gen3（BlueField-3 strict）v1.6.0

- BlueField-3 严格 host-visible baseline：**multi-host**、更大规模 PF/VF、
  virtio-fs、完整 e-switch/representor、管理与可观测性增强、RDMA/GPUDirect
  扩展；multi-host 明确放 Gen3；
- 复用 Gen1/Gen2 的 Corundum NIC、virtio-net/blk/NVMe emulation、原生 PCIe
  RDMA/GPUDirect 组件与测试基线；不复制 NVIDIA 专有固件/DOCA；
- **出口**：DPU Gen3 exit criteria 全过，**v1.6.0**。

### REL-M20 — Sagora GPGPU v2 v1.7.0

- 自有完整 GPGPU 架构：Sagora PTX-like + Sagora SASS-like 双层 ISA，
  架构/语义对标 NVIDIA，名称/编码/实现独立；CUDA API/运行时语义 + 源码
  重编译兼容；
- 复用 Sagora v1 的驱动/运行时/算子/模型适配与测试基线；
- **出口**：GPGPU v2 功能/兼容性/公开证据通过，**v1.7.0**。

### REL-M21 — 快照 / 恢复 / 确定性回放 v1.8.0

- snapshot / restore（CPU/内存/设备状态一致性）；
- deterministic replay / fork（回归、调试、多卡确定性复现）；
- 与 evidence/checker 联动；
- **出口**：跨组件快照/恢复与确定性回放回归通过，**v1.8.0**。

### REL-M22 — QEMU 外部组件接入案例 v1.9.0

- 基于 `ExternalDomainBoundary` + EXT/RHEX v1 + ABI v1；QEMU 作为外部
  模拟器/模型进程，通过独立 bridge 使用 Unix socket/stdio 接入；
- 保持 QEMU 进程边界与 GPL/品牌合规边界（`DEC-011`）；
- 覆盖窗口、IRQ、时间同步、生命周期、evidence；
- **出口**：QEMU 案例按 `Supported` 验收，**v1.9.0**。

### REL-M23 — v2.0.0 发布（v2.0 规划收口）

- 收口 v2.0 规划范围（REL-M13–REL-M22 已交付），完成 v2.0 支持矩阵、
  公开资产、CI/evidence、已知限制与发布说明；
- **出口**：发布 **v2.0.0**。

### 外部 IP ABI v2（触发式条件项，`DEC-001`，不占 REL 编号）

- **定位**：触发式工作流；不阻塞 v1.0.0 / v2.0.0 常规里程碑，触发后另行
  立项/排期。
- **范围**：`ComponentBehavior`/`SystemDescriber` 描述符与外部设备
  DT/ACPI 描述；`ModelDesc`/`ModelEvidence`/metrics/trace 跨 ABI；
  显式 `DmaPort`/IOMMU 绑定与 TranslationDomain 交互；timer/async/tick
  与 quiesce/shutdown/reset/FLR/power/snapshot 生命周期；必要的 PCIe
  endpoint/composite/executable/CPU 扩展及更广 conformance。
- **触发条件**（任一满足即评估启动）：外部闭源/商业 IP 需要以动态插件
  交付且超出 ABI v1 简单设备；外部设计伙伴/合同要求完整外部 IP 接口；
  `REL-M12` 复盘确认 v1 ABI 稳定、无阻塞缺陷且资源允许。

## 4. 时间线与关键路径（示意）

| 时间（基准：1 主程+AI） | 里程碑 |
|---|---|
| 2027-01 | `REL-M0` 契约/收口/发布地基 |
| 2027-02 | **v0.1.0 开发者预览**（`REL-M1`：RISC-V virt + K230 + x86-kvm 基线） |
| 2027-Q1/Q2 | `REL-M2` v0.2.0 Corundum NIC 独立组件 |
| 2027-05 | **v0.2.1 DPU Gen1 Hero**（`REL-M3`：Corundum + virtio-net + virtio-blk 三 function） |
| 待重新基线化 | `REL-M4` v0.4.0 RDMA / `REL-M5` v0.5.0 DPU Gen2 / `REL-M6` v0.6.0 GPGPU Sagora / `REL-M7` v0.6.1 多卡 GPUDirect |
| 待重新基线化 | `REL-M8` v0.7.0 ARM Step 1 / `REL-M9` v0.8.0 RISC-V Step 1 / `REL-M10` v0.9.0 cmodel / `REL-M11` v0.9.1 SystemC |
| 待重新基线化 | **`REL-M12` v1.0.0 全场景发布** |
| 待重新基线化 | `REL-M13` v1.1.0 VFIO / `REL-M14` v1.1.1 vfio-user / `REL-M15` v1.2.0 ARM M6g Step 2 / `REL-M16` v1.3.0 RISC-V Spinel Step 2 |
| 待重新基线化 | `REL-M17` v1.4.0 virtio-nvme / `REL-M18` v1.5.0 virtio-rdma / `REL-M19` v1.6.0 DPU Gen3 / `REL-M20` v1.7.0 Sagora GPGPU v2 / `REL-M21` v1.8.0 快照·回放 / `REL-M22` v1.9.0 QEMU 外部组件 |
| 待重新基线化 | **`REL-M23` v2.0.0 v2.0 发布** |
| 触发式 | 外部 IP ABI v2（`DEC-001`，不占 REL 编号） |

- **关键路径**：`REL-M0 → REL-M4（RDMA）→ REL-M5（DPU Gen2）→ REL-M6
  （GPGPU EP/驱动 → LLM）→ REL-M7（多卡 GPUDirect）→ REL-M12（v1.0.0）`；
  第二条是 `REL-M0 → REL-M2 Corundum → REL-M3 DPU Gen1 → REL-M5`。两条在
  `REL-M5`/`REL-M7` 汇合，所以**原生 PCIe RDMA 网络 PF/RDMA 引擎契约与
  `REL-M4` 设备模型最好在 `REL-M1`–`REL-M3` 期间先并行起步**。

- 若目标压缩为“只发 DPU Gen1 + GPGPU 70B 级开源大模型”的 hero 版：可跳过
  RDMA/DPU Gen2/多卡及后续 v1.x/v2.0 里程碑，约 **8–10 个月**。
- 若只有 1 人串行：全场景工期最大不确定性在 `REL-M6` 的 6.2（编译器/运行时/
  模型适配）和 `REL-M2` 的 Corundum 真实驱动兼容性。

## 5. 范围与依赖约束

- **DPU 代际边界**：Gen1（`REL-M2–REL-M3`）= 初始最小基线（Corundum +
  virtio-net + virtio-blk，static PF，不含 switch/NVMe/管理/VF/RDMA/GPUDirect/
  multi-host）；Gen2（对齐 `REL-M5`）= BlueField-2 严格 host-visible
  baseline（PCIe switch、RShim-like 管理 function、virtio-net/blk/NVMe
  emulation PF/VF、原生 PCIe RDMA 网络 PF + GPUDirect RDMA）；Gen3
  （`REL-M19` / v1.6.0）= BlueField-3 严格 host-visible baseline
  （**multi-host**、规模 PF/VF、virtio-fs、完整 e-switch/representor、
  管理增强）；Gen4/后续 = BlueField-4 长期路线。
- **GPGPU 分阶段（都属于场景 6）**：6.1/6.2 单卡 EP 与软件栈 + 70B 级
  开源大模型推理（`REL-M6` v0.6.0）；6.3 GPUDirect RDMA + 多卡
  （`REL-M7` v0.6.1）；Sagora GPGPU v2（`REL-M20` v1.7.0）；6.3 不另立为
  场景 7。
- **Server 顺序**：ARM Step 1 `aarch64-virt`（`REL-M8` / v0.7.0）；RISC-V
  Step 1 `riscv-virt`（`REL-M9` / v0.8.0）；Step 2：ARM M6g.metal
  （`REL-M15` / v1.2.0；`PLAN-ARM-M6G` / `DEC-006`）与 RISC-V Spinel 自定义
  server（`REL-M16` / v1.3.0；`PLAN-RVSRV` / `DEC-008`）。非 x86 PCIe
  host/ITS/端点 attach 作为共享工作包与 Step 2 协同。
- **VFIO / vfio-user 边界（`DEC-009`）**：仅 x86-kvm 宿主/guest；VFIO
  （`REL-M13` / v1.1.0）真实设备直通；vfio-user（`REL-M14` / v1.1.1）先实现
  一版 GPGPU（Sagora GPGPU）设备，不扩展其他设备类型；两项均要求
  `Supported`。
- **v2.0 扩展（`REL-M17`–`REL-M22`）**：virtio-nvme、virtio-rdma、
  DPU Gen3、Sagora GPGPU v2、快照/恢复/确定性回放、QEMU 外部组件案例；
  外部 IP ABI v2 仍为 `DEC-001` 触发式条件项，不占 REL 编号。
- **先独立后集成**：Corundum NIC、NVMe/virtio emulation、原生 PCIe RDMA
  网络 PF / RDMA 引擎与 GPUDirect peer memory 契约作为组件/契约先行验收，
  再集成到 DPU Gen1/Gen2；`VIRTIO-RDMA`（`REL-M18`）作为 v2.0 扩展项。
- **每个里程碑的出口都必须有**：公开资产或获取方式、脚本化验收命令、
  CI/evidence、文档与已知限制；未达到的场景只能标 Preview/Planned。

## 6. 主要风险与缓解

| 风险 | 缓解 |
|---|---|
| GPGPU 全栈范围膨胀（ISA→编译器→算子→模型） | `REL-M0` 先冻结最小 ISA/ABI/模型口径（`DEC-003`）；优先复用开源编译器/推理后端；固定模型/量化/token 数；分 6.1/6.2 验收 |
| Corundum 真实驱动兼容性 | `REL-M0` 先做驱动 probe spike+契约抽取（RTL/头文件/驱动）；失败则最小手动驱动兜底并在矩阵中如实标注 |
| 原生 PCIe RDMA 网络 PF 无主线内核驱动 | 接受“手动内核模块 + rdma-core provider”路径，先保证标准用户态/工具可跑；`VIRTIO-RDMA` 不作为 BF2 host-visible 前端 |
| 非 x86 PCIe/ITS 缺口 | 基线先用 virtio-mmio；明确 PCIe Preview，或单列 4–6 周 PCIe host/ITS 工作包 |
| 仿真速度/公开资产 | 固定 70B 级模型/量化/短上下文/短输出；公布仿真耗时预算；K230 vendor 资产给获取脚本+hash；容器化黄金路径 |
| 注意力被多条线摊薄 | 严格按关键路径排；DPU Gen1（REL-M3）→ Gen2（REL-M5）→ Gen3（REL-M19）；融合 CPU/CXL 明确出范围 |
| 外部 IP/ABI 范围膨胀 | `DEC-001` 冻结 ABI v1 简单设备边界；DPU/GPGPU/Corundum/CPU 首版走内置参考模型；ABI v2 仅在触发条件满足后单独立项 |

## 7. 子项目计划映射

| 子计划 | 层级/状态 | 当前文档 | 对应里程碑与分工 |
|---|---|---|---|
| `PLAN-DPU` | 子项目计划 / active | [`projects/dpu.md`](projects/dpu.md) | 维护 DPU Gen1/Gen2/Gen3 功能范围与 exit criteria（本地里程碑 `DPU-M0`–`DPU-M5`）；Gen1=`REL-M2–REL-M3`，Gen2=`REL-M5`，Gen3=`REL-M19`；multi-host 放 Gen3 |
| `PLAN-DPU-REQ` | 需求背景 / planned | [`projects/dpu-requirements.md`](projects/dpu-requirements.md) | Corundum NIC 寄存器/队列/驱动契约抽取与两阶段需求/方案素材；`REL-M2` 背景 |
| `PLAN-ARM-VIRT` | 子项目计划 / planned | [`projects/arm-virt.md`](projects/arm-virt.md) | ARM server Step 1 `aarch64-virt`（完整 QEMU ARM virt 功能规格；CPU `cortex-a72`/`neoverse-n1`/`neoverse-n2`/`max`）；阶段 `ARM-VIRT-S0`–`ARM-VIRT-S6`；对应 `REL-M8` / v0.7.0；`DEC-005` 已 decided |
| `PLAN-ARM-M6G` | 子项目计划 / planned | [`projects/arm-m6g.md`](projects/arm-m6g.md) | ARM server Step 2 M6g.metal 完整对标（`REL-M15` / v1.2.0）；阶段 `ARM-S0`–`ARM-S6`；依赖 `PLAN-ARM-VIRT`；`DEC-006` 已 decided |
| `PLAN-GPGPU-ISA` | 设计输入 / proposed | [`../memory/plans/rvv-gpgpu-isa-draft.md`](../memory/plans/rvv-gpgpu-isa-draft.md) | GPGPU ISA 草案，作为 Sagora v1 的 ISA 起点；`DEC-003` 已决定采用方案 B 并在 `GPGPU-M0` 冻结最小子集 |
| `PLAN-GPGPU` | 子项目计划 / planned | [`projects/gpgpu.md`](projects/gpgpu.md) | Sagora GPGPU 6.1/6.2/6.3（本地里程碑 `GPGPU-M0`–`GPGPU-M4`）；`REL-M6`（6.1/6.2）、`REL-M7`（6.3 多卡）、`REL-M20`（v2）；`DEC-003` 已决定；vfio-user GPGPU 设备见 `REL-M14` / `DEC-009` |
| `PLAN-RV-VIRT` | 子项目计划 / planned | [`projects/riscv-virt.md`](projects/riscv-virt.md) | RISC-V server Step 1 `riscv-virt`（完整 QEMU RISC-V virt 功能规格；CPU `rv64`/`rv32`/`max`）；阶段 `RV-VIRT-S0`–`RV-VIRT-S6`；对应 `REL-M9` / v0.8.0；`DEC-007` 已 decided |
| `PLAN-RVSRV` | 子项目计划 / planned | [`projects/riscv-server.md`](projects/riscv-server.md) | RISC-V server Step 2 Spinel 自定义 server + Server Platform 1.0 开放合规基线（`REL-M16` / v1.3.0）；阶段 `RVSRV-S0`–`RVSRV-S5`；依赖 `PLAN-RV-VIRT`；`DEC-008` 已 decided |
| `PLAN-RDMA` | 子项目计划 / planned | [`projects/rdma.md`](projects/rdma.md) | 原生 PCIe RDMA 网络 PF / GPUDirect / 多卡（本地里程碑 `RDMA-M0`–`RDMA-M5`）；RDMA=`REL-M4` / v0.4.0，多卡=`REL-M7` / v0.6.1；`DEC-004` 已决定 |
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
