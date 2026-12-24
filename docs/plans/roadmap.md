---
name: release-roadmap
plan_id: PLAN-REL
description: "功能模拟器顶层发布规划：6 个发布场景、版本列车 v0.1.0→v1.0.0→v2.0.0、REL-M0–REL-M23 高层里程碑与边界；详细执行见 master-plan"
status: proposed
metadata:
  type: project
---

# 功能模拟器顶层发布规划（Release Roadmap）

> 状态：**提案（proposed）· 2026-12-22**。REL-M0 决策确认前不改变
> [`../memory/current-plan.md`](../memory/current-plan.md) 的 active queue；
> 确认后转为 active。
>
> 本文是**规划级**文档（回答“做哪些场景、发哪些版本、何时、边界”）；
> 详细执行（工作流拆分、交付物、验收门、依赖、风险、子计划映射）见
> [`master-plan.md`](master-plan.md)；待决事项见
> [`decisions.md`](decisions.md)（`DEC-001`–`DEC-011` decided）。
>
> 基线：dev-platform `v0.4.1`，模拟器 pin `72cc7fb0`。范围：**功能模拟器**
> （functional）口径；cycle-accurate/时序签核、性能建模、FPGA/RTL 协同属于
> 后续阶段，不在本路线验收内。
>
> 相关文档：[`plans/README.md`](README.md)（层级/编号/注册表）、
> [`projects/dpu.md`](projects/dpu.md)、
> [`projects/dpu-requirements.md`](projects/dpu-requirements.md)、
> [`projects/arm-m6g.md`](projects/arm-m6g.md)、
> [`projects/gpgpu.md`](projects/gpgpu.md)、
> [`projects/riscv-server.md`](projects/riscv-server.md)、
> [`projects/rdma.md`](projects/rdma.md)、
> [`2026-12-22 模拟器评审`](../reviews/2026-12-22-simulator-review.md)、
> [`覆盖矩阵`](../status/coverage.md)、[`路线图`](../status/roadmap.md)、
> [`初心与原则`](../reference/vision.md)。

## 1. 定位与成功标准

用同一套 RhetSim 底座，让真实固件、OS、驱动和加速器软件栈在芯片就绪前
端到端运行，并产出公开、可复现、可验证的证据。

发布级成功标准（详细验收门见 [`master-plan.md`](master-plan.md) §2）：

- 6 个发布场景（见 §2）全部端到端功能闭环，并明确分级
  `Supported / Preview / Planned`；
- 主流开源软件栈直接跑（Linux/固件/virtio/NVMe/`rdma-core`/70B 级开源大模型
  推理），个别必要驱动以手动支持清单化；
- 每个支持场景有公开资产（或获取方式+hash）、一条命令可复现脚本、CI
  证据与已知限制。

**场景编号以此为准：6 个发布场景（1–6）；场景 6 含 6.1 / 6.2 / 6.3 三个
阶段，6.3 不是独立场景 7。**

## 2. 发布场景（权威编号）

| 场景 | 名称 | 宏观范围 | 主责计划/项目 | 对应里程碑 |
|---|---|---|---|---|
| 1 | **x86-kvm** | x86 KVM 宿主、OVMF/ACPI、virtio-pci/virtio-iommu、**VFIO 真实设备直通、vfio-user（GPGPU）**、Linux/BusyBox | 公共底座 + 发布工程 | `REL-M12`（v1.0.0）；VFIO/vfio-user `REL-M13`/`REL-M14`（v1.1.0/v1.1.1） |
| 2 | **RISC-V 嵌入式 AI（K230）** | C908 双核、Linux + RT-Smart、KPU/AI2D、最小 AI/媒体负载 | 公共底座 + 发布工程 | 资产公开化 `REL-M1` / `REL-M12` |
| 3 | **RISC-V server（riscv-virt → Spinel）** | **Step 1**：完整 QEMU RISC-V `virt` 功能平台（CPU `rv64`/`rv32`/`max`、最多 512 CPU/4 sockets、PLIC/AIA APLIC/IMSIC、8 virtio-mmio、PCIe/ECAM/MMIO、fw_cfg/flash/UART/RTC、ACPI/DT、OpenSBI/Linux SMP）；**Step 2**：自定义 Spinel server（多域/多 socket 拓扑、域间互联/内存窗口、Spinel 平台/实例、专属设备；复用 Step 1 AIA/PCIe/ACPI） | [`PLAN-RV-VIRT`](projects/riscv-virt.md) + [`PLAN-RVSRV`](projects/riscv-server.md) | Step 1 `REL-M9`（v0.8.0）；Step 2 `REL-M16`（v1.3.0） |
| 4 | **ARM server（aarch64-virt → M6g.metal）** | **Step 1**：完整 QEMU ARM `virt` 功能规格（完整地址布局/machine options、GICv2/v3/v4+ITS/LPI、32 virtio-mmio、PCIe/ECAM/MMIO/highmem、SMMUv3、CXL/DIMM、512 CPU/highmem、ACPI/DT、ArmVirtQemu OVMF+ACPI；CPU 仅 AArch64 `cortex-a72`/`neoverse-n1`/`neoverse-n2`/`max`）；**Step 2**：M6g.metal 完整对标（复用 Step 1 `neoverse-n1`/PCIe/ITS/LPI，增加 Graviton2/M6g 平台、64 核/256 GiB、NVMe/EBS、ENA） | [`PLAN-ARM-VIRT`](projects/arm-virt.md) + [`PLAN-ARM-M6G`](projects/arm-m6g.md) | Step 1 `REL-M8`（v0.7.0）；Step 2 `REL-M15`（v1.2.0） |
| 5 | **x86-kvm + Sapphire DPU** | **Gen1**：初始最小基线（Corundum NIC PF + virtio-net PF + virtio-blk PF + 内部 RISC-V 控制域，static PF）；**Gen2**：BlueField-2 严格 host-visible baseline（PCIe switch、管理 function、virtio-net/blk/NVMe emulation PF/VF、原生 PCIe RDMA 网络 PF + GPUDirect RDMA）；**Gen3**：BlueField-3 严格 host-visible baseline（multi-host、virtio-fs、规模/e-switch/representor 扩展） | [`PLAN-DPU`](projects/dpu.md) + [`PLAN-DPU-REQ`](projects/dpu-requirements.md) | Gen1 `REL-M2–REL-M3`；Gen2 `REL-M5`（v0.5.0）；Gen3 `REL-M19`（v1.6.0） |
| 6 | **x86-kvm + Sagora GPGPU** | **6.1** 单卡 PCIe EP 功能闭环；**6.2** 驱动/运行时/编译器 + 70B 级开源大模型推理（多卡、短上下文短输出、仅推理，功能对齐）；**6.3** GPUDirect RDMA + 多卡（GPGPU + DPU）；Sagora v2 | [`PLAN-GPGPU`](projects/gpgpu.md) + [`PLAN-RDMA`](projects/rdma.md) | 6.1/6.2 `REL-M6`（v0.6.0）；6.3 多卡 `REL-M7`（v0.6.1）；Sagora v2 `REL-M20`（v1.7.0） |

## 3. 版本列车与高层里程碑

| 里程碑 | 版本 | 内容 |
|---|---|---|
| `REL-M0` | — | 收口、契约冻结与发布地基 |
| `REL-M1` | v0.1.0 | 开发者预览：RISC-V virt + K230 + x86-kvm 黄金路径 |
| `REL-M2` | v0.2.0 | Corundum NIC 独立组件 |
| `REL-M3` | v0.2.1 | DPU Gen1 Hero |
| `REL-M4` | v0.4.0 | RDMA：原生 PCIe RDMA 网络 PF / GPUDirect |
| `REL-M5` | v0.5.0 | DPU Gen2 BlueField-2 strict（集成 RDMA） |
| `REL-M6` | v0.6.0 | GPGPU Sagora |
| `REL-M7` | v0.6.1 | 多卡 GPUDirect（2 GPGPU + 2 DPU） |
| `REL-M8` | v0.7.0 | ARM server Step 1：完整 QEMU ARM virt |
| `REL-M9` | v0.8.0 | RISC-V server Step 1：完整 QEMU RISC-V virt |
| `REL-M10` | v0.9.0 | cmodel 外部组件接入案例 |
| `REL-M11` | v0.9.1 | SystemC 外部组件接入案例 |
| `REL-M12` | v1.0.0 | 全场景发布 |
| `REL-M13` | v1.1.0 | VFIO（x86-kvm 真实设备直通） |
| `REL-M14` | v1.1.1 | vfio-user（x86-kvm GPGPU） |
| `REL-M15` | v1.2.0 | ARM M6g.metal Step 2 |
| `REL-M16` | v1.3.0 | RISC-V Spinel 自定义 Server Step 2 |
| `REL-M17` | v1.4.0 | virtio-nvme |
| `REL-M18` | v1.5.0 | virtio-rdma |
| `REL-M19` | v1.6.0 | Sapphire DPU Gen3（BlueField-3 strict） |
| `REL-M20` | v1.7.0 | Sagora GPGPU v2 |
| `REL-M21` | v1.8.0 | 快照 / 恢复 / 确定性回放 |
| `REL-M22` | v1.9.0 | QEMU 外部组件接入案例 |
| `REL-M23` | v2.0.0 | v2.0 发布（v2.0 规划收口） |

> 目标时间窗按新版本序列另行细化；`REL-M` 是顶层里程碑编号，版本号采用
> 三位 SemVer。外部 IP ABI v2 为 `DEC-001` 触发式条件项，不占 REL 编号。
> 详细执行见 [`master-plan.md`](master-plan.md)。

## 4. 范围边界与非目标

- **GPGPU 分阶段（都属于场景 6）**：6.1 单卡 EP 功能闭环；6.2 完整软件栈 +
  LLM + GPUDirect 显存导出；6.3 GPUDirect RDMA + 多卡（GPGPU + DPU）。
- **DPU 代际边界**：Gen1（`REL-M2–REL-M3`）= 初始最小基线（Corundum +
  virtio-net + virtio-blk，static PF，不含 switch/NVMe/管理/VF/RDMA/GPUDirect/
  multi-host）；Gen2（`REL-M5` / 场景 6.3）= BlueField-2 严格 host-visible
  baseline（PCIe switch、RShim-like 管理 function、virtio-net/blk/NVMe
  emulation PF/VF、原生 PCIe RDMA 网络 PF + GPUDirect RDMA）；Gen3
  （`REL-M19`）= BlueField-3 严格 host-visible baseline（**multi-host**、
  更大规模 PF/VF、virtio-fs、完整 e-switch/representor、管理增强）；
  Gen4/后续 = BlueField-4 长期路线。multi-host 明确放 Gen3。
- **Server 顺序**：ARM 分两步：Step 1 `aarch64-virt`（完整 QEMU ARM virt
  功能规格，`REL-M8` / v0.7.0）；Step 2 M6g.metal 完整对标（`REL-M15` /
  v1.2.0；`PLAN-ARM-M6G` / `DEC-006`）。RISC-V 同样分两步：Step 1
  `riscv-virt`（完整 QEMU RISC-V virt 功能规格，`REL-M9` / v0.8.0）；Step 2
  自定义 Spinel server（`REL-M16` / v1.3.0；`PLAN-RVSRV` / `DEC-008`）。
- **先独立后集成**：Corundum NIC、NVMe/virtio emulation、原生 PCIe RDMA
  网络 PF / RDMA 引擎与 GPUDirect peer memory 契约作为组件/契约先行验证，再
  集成到 DPU Gen1/Gen2；`VIRTIO-RDMA` 若保留仅作内部引擎/后续演进，
  `virtio-nvme` 不再作为 BF baseline 主表述。
- **VFIO / vfio-user 边界（`DEC-009`）**：仅 x86-kvm 宿主/guest；
  VFIO（`REL-M13` / v1.1.0）为真实 PCI/PCIe 设备直通；vfio-user
  （`REL-M14` / v1.1.1）先实现一版 GPGPU（Sagora GPGPU 作为 vfio-user
  设备接入 guest），不扩展其他设备类型；两项均要求 `Supported`。
- **外部组件接入**：`REL-M10`（v0.9.0）cmodel、`REL-M11`（v0.9.1）
  SystemC、`REL-M22`（v1.9.0）QEMU 外部组件接入案例；基于 EXT 外部适配器
  协议 + ABI v1，保持 QEMU 进程边界/许可证边界。
- **v2.0 扩展**：`REL-M17`（v1.4.0）virtio-nvme、`REL-M18`（v1.5.0）
  virtio-rdma、`REL-M21`（v1.8.0）快照/恢复/确定性回放。
- **外部动态 IP 边界（`DEC-001`）**：ABI v1 仅支持显式 manifest 的简单
  设备（MMIO/IRQ/DMA/简单 memory、Functional fidelity）；完整外部 IP
  （`ComponentBehavior`/DT/ACPI、模型证据/metrics、生命周期、PCIe
  endpoint/composite/executable）属 ABI v2，触发式条件项，不占 REL 编号，
  不阻塞 v1.0。

**当前发布 Non-goals**：cycle-accurate/性能签核、FPGA/RTL 协同、
CXL/chiplet 数据面、NVIDIA PTX/SASS 二进制兼容/训练/完整 AI 框架、非 RDMA
的 scale-up fabric、RISC-V+GPGPU 融合 CPU（HetArch 长周期项）、
Windows/其他 RTOS。

## 5. 关键决策点（M0）

`DEC-001`–`DEC-010` 已决策（`decided`；其中 `DEC-001` 于 2026-12-22，
其余于 2026-12-25）；`DEC-001`–`DEC-011` 均已决策，详见
[`decisions.md`](decisions.md)：

- `DEC-001`（decided，2026-12-22）外部 IP ABI v1 边界与 ABI v2 工作流
- `DEC-002`（decided，2026-12-25）DPU 代际布局与 Corundum 版本/驱动
  （Gen1 初始基线、Gen2=BlueField-2 strict、Gen3=BlueField-3 strict
  `REL-M19` / v1.6.0；multi-host 放 Gen3）
- `DEC-003`（decided，2026-12-25）GPGPU ISA/执行粒度与 LLM 目标（方案 B；
  Sagora v1/v2、CUDA API/运行时 + 源码重编译兼容、70B 级多卡推理）
- `DEC-004`（decided，2026-12-25）RDMA 前端与软件路径、GPUDirect/多卡拓扑
  （原生 PCIe RDMA 网络 PF、手动 GPL 模块 + `rdma-core` provider、先 2 对）
- `DEC-005`（decided，2026-12-25）ARM `aarch64-virt` Server 范围（Step 1，
  完整 QEMU ARM virt 功能规格 + CPU `cortex-a72`/`neoverse-n1`/`neoverse-n2`/`max`）
- `DEC-006`（decided，2026-12-25）ARM M6g.metal 完整对标（Step 2，`REL-M15` /
  v1.2.0，复用 Step 1 N1/PCIe/ITS/LPI/highmem，增补 Graviton2/M6g 平台、
  64 核/256 GiB、NVMe/EBS、ENA 与 M6g 拓扑）
- `DEC-007`（decided，2026-12-25）RISC-V QEMU virt Server 范围（Step 1，
  完整 QEMU RISC-V virt 功能规格 + CPU `rv64`/`rv32`/`max`）
- `DEC-008`（decided，2026-12-25）RISC-V Spinel 自定义 Server（Step 2，
  `REL-M16` / v1.3.0，Server Platform 1.0 开放合规基线）
- `DEC-009`（decided，2026-12-25）VFIO 与 vfio-user 范围（仅 x86-kvm；
  VFIO `REL-M13`/v1.1.0；vfio-user `REL-M14`/v1.1.1 先做一版 GPGPU；
  均为 `Supported`）
- `DEC-010`（decided，2026-12-25）发布节奏与 Supported/Preview/Planned 边界
  （严格 v1.0；`v1.0.0` 全场景发布；`v2.0.0` 为 v2.0 规划收口）
- `DEC-011`（decided，2026-12-25）合规与品牌（Apache-2.0 + Apache-style CLA；
  LICENSE/NOTICE/SBOM/资产 hash；`NOTICE-AI-DRAFT` 临时纳入；旧品牌映射；
  BlueField 仅架构参考）

## 6. 与下层计划的关系

- **顶层计划**：[`master-plan.md`](master-plan.md)（`PLAN-MASTER`）从本规划
  派生，负责工作流拆分、里程碑执行细节、交付物/验收门、依赖/关键路径、
  资源/风险与子项目映射；本规划不重复其内容。
- **子项目计划**：`PLAN-DPU`（[`projects/dpu.md`](projects/dpu.md)）、
  `PLAN-DPU-REQ`（[`projects/dpu-requirements.md`](projects/dpu-requirements.md)）、
  `PLAN-ARM-M6G`（[`projects/arm-m6g.md`](projects/arm-m6g.md)）、
  `PLAN-GPGPU`（[`projects/gpgpu.md`](projects/gpgpu.md)）、
  `PLAN-RVSRV`（[`projects/riscv-server.md`](projects/riscv-server.md)）、
  `PLAN-RDMA`（[`projects/rdma.md`](projects/rdma.md)）、
  `PLAN-GPGPU-ISA`（[`../memory/plans/rvv-gpgpu-isa-draft.md`](../memory/plans/rvv-gpgpu-isa-draft.md)）；
  登记见 [`plans/README.md`](README.md) §5。
- **Live 状态与证据**：运行状态只由 [`../status/status.json`](../status/status.json)
  表达；评审/收口证据在 [`../reviews/`](../reviews/) 与
  [`../memory/MEMORY.md`](../memory/MEMORY.md)。
