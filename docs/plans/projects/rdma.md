---
name: rdma-plan
plan_id: PLAN-RDMA
description: "原生 PCIe RDMA 网络 PF / GPUDirect / 多卡子项目计划：RDMA 引擎、rdma-core 软件路径与 GPUDirect RDMA（对应 REL-M4 / REL-M5 / REL-M7）"
status: planned
metadata:
  type: project
---

# RDMA / 原生 PCIe RDMA 网络 PF + GPUDirect + 多卡子项目计划（PLAN-RDMA）

> 状态：**planned（草案）· 2026-12-25（按 `DEC-004` 修订）**。依据
> [`../roadmap.md`](../roadmap.md)（`PLAN-REL`）与
> [`../master-plan.md`](../master-plan.md)（`PLAN-MASTER`）派生；对应
> `REL-M4`（RDMA，v0.4.0）、`REL-M5`（DPU Gen2，v0.5.0）、`REL-M7`（多卡，v0.6.1）。
>
> **前置决策：** [`DEC-004`](../decisions.md) 已决定采用**原生 PCIe RDMA 网络
> PF 前端**（不是 `VIRTIO-RDMA` host function）；`DEC-002` 已确定 Sapphire
> DPU **Gen2** = BlueField-2 严格 host-visible baseline，并将 GPUDirect RDMA
> 纳入 Gen2。
>
> 相关：`PLAN-DPU`（[`dpu.md`](dpu.md)）、`PLAN-GPGPU`（[`gpgpu.md`](gpgpu.md)）、
> [`../decisions.md`](../decisions.md)、[`../README.md`](../README.md)。

## 1. 目标与范围

在功能模拟器口径下打通标准 RDMA 软件路径与 GPUDirect：

- **原生 PCIe RDMA 网络 PF 前端 + RDMA 引擎**：在 DPU Gen2 的 host-visible
  network PF（Corundum NIC PF + RDMA 引擎）上提供原生 PCIe RDMA verbs 能力；
  自有 Vendor/Device ID、PCIe config/BAR/MSI-X/队列/doorbell/UAPI 与驱动/
  provider，不兼容 `mlx5`/DOCA/SNAP；支持 RoCEv2 风格 RC QP、MR/MKEY、
  RDMA READ/WRITE、CQ/事件、错误/复位/FLR 语义；虚拟链路/switch（先单实例
  内多 DPU，后续可选跨实例 socket）。
- **Linux 软件路径**：手动支持的 GPL 内核模块 + `rdma-core` provider
  （libibverbs），使标准 `rdma-core`/`perftest` 工具可枚举并完成读写测试；
  源码/构建脚本公开，在支持矩阵中标为手动支持驱动。
- **GPUDirect RDMA**：`PLAN-GPGPU` 的 VRAM 通过 peer memory 暴露并注册为 MR，
  DPU RDMA 引擎直读/直写 GPGPU VRAM（无 host 内存 bounce）；经
  `DmaPort`/`TranslationDomain`/IOMMU 权限边界检查。
- **多卡**：先 1:1（GPGPU + DPU）本地闭环，再单实例内 **2 对（2 GPGPU +
  2 DPU）**经虚拟 RoCE 链路做多卡通信 workload（send/recv/allreduce 的功能
  正确性），确定性可复现；跨实例 socket 可选后补。
- **非目标/独立轨道**：`VIRTIO-RDMA` 若保留仅作内部引擎/后续演进组件，
  不作为 Gen2 的 BF2 host-visible RDMA 前端；`virtio-nvme` 不作为 BF baseline，
  NVMe emulation 归 `PLAN-DPU` Gen2，virtio-fs 归 Gen3。

**当前不做（non-goals）**：线速/延迟/带宽性能签核、cycle-accurate 时序、
非 RDMA 的 scale-up fabric、multi-host（Gen3）、DPU Gen1 最小基线（不含
RDMA/GPUDirect）。

## 2. 现状与源码落点

- 仓库目前**无任何 RDMA/RoCE/原生 PCIe RDMA PF/RDMA 引擎代码**。
- 可复用：`foundation/rhetsim-pci`（PCIe/MSI-X/FLR）、
  `components/virtio/rhetsim-virtio/`（virtqueue/后端思路参考）、
  `virtio-iommu`、`DmaPort`/`DmaPortGuestMem`/`TranslationDomain`、
  SR-IOV VF 基础设施、`InterconnectBus`/`PciePeerBackend`（结构性声明）、
  `rhetsim-pci` 多 function/FLR/IOMMU 基础设施。
- DPU 现状（`PLAN-DPU`）：Gen1 为 Sapphire 初始最小基线（Corundum +
  virtio-net + virtio-blk + 内部 RISC-V 控制域，不含 RDMA/GPUDirect）；
  **Gen2** 为 BlueField-2 严格 host-visible baseline，包含 PCIe switch、
  network PF 的原生 PCIe RDMA 能力、GPUDirect、管理 function、NVMe/virtio
  emulation PF/VF 与多卡配对路径。
- GPGPU 现状（`PLAN-GPGPU`）：`GpgpuVram` 是 `MemTarget`；PCIe EP/驱动/
  LLM 栈待建；VRAM peer memory 导出契约需与本计划共同冻结；70B 级多卡推理
  的功能验收在 `REL-M4`/`REL-M5`/`REL-M7` 对齐。

## 3. 技术路线与契约

**在 `RDMA-M0` 冻结：**

- **前端**：原生 PCIe RDMA 网络 PF（Corundum NIC PF + RDMA 引擎）：
  PCIe config/BAR/MSI-X/队列/doorbell/中断/UAPI 契约；自有 Vendor/Device ID；
  不采用 virtio-pci 前端，不宣称 NVIDIA `mlx5`/DOCA/SNAP 兼容。
- **传输语义**：RoCEv2 风格 packet/虚拟链路后端（loopback/socket）、
  RC QP 状态机、MR/MKEY、RDMA READ/WRITE、CQ/事件、错误注入与复位/FLR。
- **软件边界**：GPL 手动内核模块 + 用户态 `rdma-core` provider（libibverbs）
  的 ABI/职责切分；与 Leo-Linux 协同维护；ABI 版本与打包脚本。
- **GPUDirect 契约**：GPGPU VRAM 的 MR 注册/权限/边界、peer memory 地址
  翻译（`DmaPort`/`TranslationDomain`/IOMMU）、PCIe P2P/ACS/IOMMU 语义、
  错误路径（越界/权限拒绝）；无 host memory bounce。
- **多卡拓扑**：先单实例内 2 对（2 GPGPU + 2 DPU）经虚拟 RoCE 链路；
  跨实例 socket 可选后补；确定性/可复现要求。

**规范与测试：**

- 原生 PCIe RDMA 网络 PF / RDMA 引擎契约文档（接口/队列/命令/状态/错误/
  复位/feature）；`VIRTIO-RDMA` 若保留作为内部引擎/后续选项，其规范不阻塞
  本计划。
- 单元/集成测试：QP 状态机、MR 权限、坏描述符/错误完成、复位、IOMMU
  越权拒绝、PCIe P2P 边界。
- 标准用户态验收：`rdma-core` 工具（`ibv_devices`、`ibv_rc_pingpong`、
  RDMA READ/WRITE 测试）与 `perftest`。

## 4. 里程碑与工作包

| 里程碑 | 对应 REL | 主要工作包 | 出口 |
|---|---|---|---|
| `RDMA-M0` 规范/契约冻结 | `REL-M0` | `DEC-004` 落档；原生 PCIe RDMA 网络 PF/引擎规范；GPUDirect peer memory/MR 契约；测试计划与拓扑 | 规范/契约评审通过；测试向量就绪 |
| `RDMA-M1` 设备模型与引擎 | `REL-M4`（v0.4.0） | 原生 PCIe RDMA 网络 PF + RDMA 引擎（RC QP/MR/READ/WRITE/CQ/事件）；虚拟链路/switch；单元/集成测试 | 设备枚举、QP 建立、MR/读写、错误/复位回归通过 |
| `RDMA-M2` Linux 软件路径 | `REL-M4`（v0.4.0） | 手动 GPL 内核模块 + `rdma-core` provider；标准工具脚本/打包 | 标准 `rdma-core`/`perftest` 可枚举并跑通读写；源码/构建脚本公开；矩阵标手动支持 |
| `RDMA-M3` GPUDirect 1:1 | `REL-M4`（v0.4.0） | `x86-kvm + GPGPU + DPU` 拓扑；VRAM MR 注册/权限；RDMA 直读/写 VRAM | 1:1 VRAM 读写数据一致、无 host bounce；错误/边界测试通过；evidence |
| `RDMA-M4` 多卡 | `REL-M7`（v0.6.1） | 单实例 2 对（2 GPGPU + 2 DPU）+ 虚拟 RoCE 链路；多卡通信 workload | send/recv/allreduce 功能正确、可复现；evidence+CI |
| `RDMA-M5` 发布硬化 | `REL-M12`（v1.0.0） | 公开资产/脚本、CI、支持矩阵（手动驱动声明）、已知限制 | 场景 6.3 验收包；v1.0.0 证据 |

**与 DPU Gen2 的协作：** DPU Gen2（BlueField-2 strict）负责 PCIe switch、
network PF 的 PCIe/队列/DMA/MSI-X/GPUDirect 集成与 host-visible 形态；
`RDMA-M1`/`M2` 的 RDMA 引擎/驱动契约可在 Gen1 期间并行启动，`RDMA-M3`/
`M4` 的端到端验收与 DPU Gen2、Sagora GPGPU 对齐。NVMe emulation 归
`PLAN-DPU` Gen2，virtio-fs 归 Gen3，不再列为本计划独立 `virtio-nvme` 轨道。

## 5. 验收标准与证据

- `rdma-core`/`perftest`：`ibv_devices` 列出设备、`ibv_rc_pingpong` /
  RDMA READ/WRITE 测试通过；MR 权限/错误路径符合契约；
- GPUDirect：VRAM 注册 MR 后 RDMA READ/WRITE 数据与预期一致，直读/直写
  不经过 host bounce；越界/权限错误被拒绝；
- 多卡：单实例 2 对拓扑下多卡通信 workload 结果正确，确定性可复现；
- 证据：命令输出、驱动日志、MR/QP 状态、CI、公开资产/脚本与已知限制，
  手动驱动明确标为 manually supported。

## 6. 跨项目接口与依赖

- `PLAN-DPU`（[`dpu.md`](dpu.md)）：Gen1 是最小多 function 基线（不含
  RDMA）；**Gen2**（BlueField-2 strict）集成原生 PCIe RDMA 网络 PF、
  GPUDirect RDMA 与 PCIe switch/host-visible 形态；虚机/多 function/热插拔
  集成由 DPU 负责。
- `PLAN-GPGPU`（[`gpgpu.md`](gpgpu.md)）：VRAM peer memory/MR 导出契约与
  1:1 联调；`REL-M6` 完成的 GPGPU EP/驱动是 `REL-M7` 前置。
- Leo-Linux：内核模块、rdma-core provider、发行版/initramfs 与驱动兼容。
- 模拟器公共底座：PCIe/MSI-X/FLR、`DmaPort`/IOMMU/TranslationDomain、
  evidence/checker；`x86-kvm` 宿主。
- NVMe emulation（`PLAN-DPU` Gen2）与 virtio-fs（Gen3）由 DPU 计划维护，
  不作为本计划前置。

## 7. 风险与缓解

| 风险 | 缓解 |
|---|---|
| 原生 PCIe RDMA 网络 PF 无主线内核驱动 | 接受手动内核模块 + `rdma-core` provider；先保证标准用户态工具可跑，源码公开 |
| 规范/协议范围膨胀 | `RDMA-M0` 冻结最小范围（RC QP/MR/READ/WRITE/CQ/事件/复位）；RoCE 虚拟链路只做功能正确性 |
| PCIe P2P/RDMA 与 GPUDirect peer 路径/IOMMU 安全 | 复用 `DmaPort`/`TranslationDomain`；MR 边界/权限/错误路径纳入测试；1:1 先行 |
| 多卡拓扑与虚拟链路复杂 | 先单实例 2 对、确定性复现；跨实例 socket 可选后补 |
| 依赖 DPU Gen2 与 GPGPU EP | 规范/设备模型可早期并行；`REL-M7` 以 `REL-M6` + DPU Gen2 能力为前置 |
| 性能预期误解 | 文档明确功能模拟器，不承诺线速/性能指标 |

## 8. 排期与状态引用

- 里程碑映射：`RDMA-M0`→`REL-M0`；`RDMA-M1`–`M3`→`REL-M4`（v0.4.0）；
  `RDMA-M4`→`REL-M7`（v0.6.1）；`RDMA-M5`→`REL-M12`（v1.0.0）。
- 依赖 `REL-M6` + DPU Gen2（Gen1 最小基线之后的 BF2 host-visible
  baseline）；原生 PCIe RDMA PF/RDMA 引擎契约建议在 `REL-M1`–`REL-M3` 期间
  并行起步。估算/关键路径见
  [`../master-plan.md`](../master-plan.md) §4；live 状态只由
  [`../../status/status.json`](../../status/status.json) 表达。
