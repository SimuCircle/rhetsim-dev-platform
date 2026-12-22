---
name: rdma-plan
plan_id: PLAN-RDMA
description: "VIRTIO-RDMA / GPUDirect / 多卡子项目计划：VIRTIO-RDMA v0.1、RDMA 引擎、rdma-core 软件路径与 GPUDirect RDMA（对应 REL-M5）"
status: planned
metadata:
  type: project
---

# RDMA / VIRTIO-RDMA + GPUDirect + 多卡子项目计划（PLAN-RDMA）

> 状态：**planned（草案）· 2026-12-22**。依据 [`../roadmap.md`](../roadmap.md)
> （`PLAN-REL`）与 [`../master-plan.md`](../master-plan.md)（`PLAN-MASTER`）
> 派生；对应 `REL-M5`（场景 6.3，v0.9）。
>
> **前置决策：** [`DEC-003`](../decisions.md)（RDMA 前端与软件路径、
> GPUDirect/多卡拓扑）待确认；前端选型/拓扑未确认前均为建议。
>
> 相关：`PLAN-DPU`（[`dpu.md`](dpu.md)）、`PLAN-GPGPU`（[`gpgpu.md`](gpgpu.md)）、
> [`../decisions.md`](../decisions.md)、[`../README.md`](../README.md)。

## 1. 目标与范围

在功能模拟器口径下打通标准 RDMA 软件路径与 GPUDirect：

- **`VIRTIO-RDMA v0.1` 规范 + 设备模型**：modern virtio-pci 前端 + RDMA
  引擎（RoCEv2 风格 RC QP、MR/MKEY、RDMA READ/WRITE、CQ/事件、错误/复位）；
  虚拟链路/switch（先单实例内多 DPU，后续可选跨实例 socket）。
- **Linux 软件路径**：手动支持的 GPL 内核模块 + `rdma-core` provider
  （libibverbs），使标准 `rdma-core`/`perftest` 工具可枚举并完成读写测试；
  源码/构建脚本公开，在支持矩阵中标为手动支持驱动。
- **GPUDirect RDMA**：`PLAN-GPGPU` 的 VRAM 通过 peer memory 暴露并注册为 MR，
  DPU RDMA 引擎直读/直写 GPGPU VRAM（无 host 内存 bounce）。
- **多卡**：先 1:1（GPGPU + DPU）本地闭环，再单实例内 2 对（2 GPGPU +
  2 DPU）经虚拟 RoCE 链路做多卡通信 workload（send/recv/allreduce 的功能
  正确性），确定性可复现。
- **独立轨道（不阻塞 6.3）**：`virtio-nvme` spec/设备/驱动约 4–8 周，作为
  `vFabricHub` 独立项，后续可集成 DPU Gen2 2a 扩展。

**当前不做（non-goals）**：线速/延迟/带宽性能签核、cycle-accurate 时序、
非 RDMA 的 scale-up fabric、DPU Gen2 2b（VF/PCIe switch/热插拔/RShim）。

## 2. 现状与源码落点

- 仓库目前**无任何 RDMA/RoCE/virtio-rdma/virtio-nvme 代码**。
- 可复用：`components/virtio/rhetsim-virtio/`（现代 virtio-pci/virtqueue）、
  `foundation/rhetsim-virtio-api/`、`components/net/rhetsim-virtio-net/`
  （null/loopback/user/slirp/tap/socket 后端思路）、`virtio-iommu`、
  `DmaPort`/`DmaPortGuestMem`/`TranslationDomain`、`rhetsim-pci`（MSI-X/FLR）、
  SR-IOV VF 基础设施、`InterconnectBus`/`PciePeerBackend`（结构性声明）。
- DPU 现状（`PLAN-DPU`）：`rhetsim-dpu-sapphire` 已有 composite endpoint
  （内部 4-hart RISC-V 控制域、可选 func1 virtio-blk、SR-IOV VF virtio-net），
  尚待 Gen1 三 function 与 2a RDMA function 集成。
- GPGPU 现状（`PLAN-GPGPU`）：`GpgpuVram` 是 `MemTarget`；PCIe EP/驱动/
  LLM 栈待建；VRAM peer memory 导出契约需与本计划共同冻结。

## 3. 技术路线与契约

**待 `DEC-003` 冻结（RDMA-M0）：**

- **前端**：建议 `VIRTIO-RDMA` 规范 + virtio-pci 前端（备选：原生 PCIe RNIC
  前端）；确定 PCI device ID/配置空间、virtqueue/控制队列、feature bits。
- **传输语义**：RoCEv2 风格 packet/虚拟链路后端（loopback/socket）、
  RC QP 状态机、MR/MKEY、RDMA READ/WRITE、CQ/事件、错误注入与复位/FLR。
- **软件边界**：GPL 手动内核模块 + 用户态 `rdma-core` provider（libibverbs）
  的 ABI/职责切分；与 Leo-Linux 协同维护；ABI 版本与打包脚本。
- **GPUDirect 契约**：GPGPU VRAM 的 MR 注册/权限/边界、peer memory 地址
  翻译（`DmaPort`/`TranslationDomain`/IOMMU）、错误路径（越界/权限拒绝）。
- **多卡拓扑**：先单实例内 2 对（2 GPGPU + 2 DPU）经虚拟 RoCE 链路；
  跨实例 socket 可选后补；确定性/可复现要求。

**规范与测试：**

- `VIRTIO-RDMA v0.1` 文档（接口/队列/命令/状态/错误/复位/feature）。
- 单元/集成测试：QP 状态机、MR 权限、坏描述符/错误完成、复位、IOMMU
  越权拒绝。
- 标准用户态验收：`rdma-core` 工具（`ibv_devices`、`ibv_rc_pingpong`、
  RDMA READ/WRITE 测试）与 `perftest`。

## 4. 里程碑与工作包

| 里程碑 | 对应 REL | 主要工作包 | 出口 |
|---|---|---|---|
| `RDMA-M0` 规范/契约冻结 | `REL-M0` | `DEC-003` 落档；`VIRTIO-RDMA v0.1` 规范；GPUDirect peer memory/MR 契约；测试计划与拓扑 | 规范/契约评审通过；测试向量就绪 |
| `RDMA-M1` 设备模型与引擎 | `REL-M5a` | virtio-rdma function；RDMA 引擎（RC QP/MR/READ/WRITE/CQ/事件）；虚拟链路/switch；单元/集成测试 | 设备枚举、QP 建立、MR/读写、错误/复位回归通过 |
| `RDMA-M2` Linux 软件路径 | `REL-M5b` | 手动 GPL 内核模块 + `rdma-core` provider；标准工具脚本/打包 | 标准 `rdma-core`/`perftest` 可枚举并跑通读写；源码/构建脚本公开；矩阵标手动支持 |
| `RDMA-M3` GPUDirect 1:1 | `REL-M5c` | `x86-kvm + GPGPU + DPU` 拓扑；VRAM MR 注册/权限；RDMA 直读/写 VRAM | 1:1 VRAM 读写数据一致、无 host bounce；错误/边界测试通过；evidence |
| `RDMA-M4` 多卡 | `REL-M5c` | 单实例 2 对（2 GPGPU + 2 DPU）+ 虚拟 RoCE 链路；多卡通信 workload | send/recv/allreduce 功能正确、可复现；evidence+CI |
| `RDMA-M5` 发布硬化 | `REL-M8` | 公开资产/脚本、CI、支持矩阵（手动驱动声明）、已知限制 | 场景 6.3 验收包；v0.9/v1.0 证据 |

**独立轨道（不阻塞 6.3）：** `virtio-nvme` 规范/设备/驱动（约 4–8 周），
单独验收后再作为 DPU Gen2 2a 扩展考虑。

## 5. 验收标准与证据

- `rdma-core`/`perftest`：`ibv_devices` 列出设备、`ibv_rc_pingpong` /
  RDMA READ/WRITE 测试通过；MR 权限/错误路径符合契约；
- GPUDirect：VRAM 注册 MR 后 RDMA READ/WRITE 数据与预期一致，直读/直写
  不经过 host bounce；越界/权限错误被拒绝；
- 多卡：单实例 2 对拓扑下多卡通信 workload 结果正确，确定性可复现；
- 证据：命令输出、驱动日志、MR/QP 状态、CI、公开资产/脚本与已知限制，
  手动驱动明确标为 manually supported。

## 6. 跨项目接口与依赖

- `PLAN-DPU`（[`dpu.md`](dpu.md)）：DPU Gen1 先行；2a 集成 VIRTIO-RDMA 作为
  host-visible function，提供最小 RoCE 数据面；虚机/多 function 集成由 DPU
  负责。
- `PLAN-GPGPU`（[`gpgpu.md`](gpgpu.md)）：VRAM peer memory/MR 导出契约与
  1:1 联调；`REL-M4` 完成的 GPGPU EP/驱动是 `REL-M5c` 前置。
- Leo-Linux：内核模块、rdma-core provider、发行版/initramfs 与驱动兼容。
- 模拟器公共底座：virtio-pci/virtqueue、`DmaPort`/IOMMU、PCIe/MSI-X/FLR、
  evidence/checker；`x86-kvm` 宿主。
- `vFabricHub` 的 `virtio-nvme` 独立项目（不阻塞 6.3）。

## 7. 风险与缓解

| 风险 | 缓解 |
|---|---|
| VIRTIO-RDMA 无主线内核驱动 | 接受手动内核模块 + `rdma-core` provider；先保证标准用户态工具可跑，源码公开 |
| 规范/协议范围膨胀 | `RDMA-M0` 冻结最小范围（RC QP/MR/READ/WRITE/CQ/事件/复位）；RoCE 虚拟链路只做功能正确性 |
| GPUDirect peer 路径/IOMMU 安全 | 复用 `DmaPort`/`TranslationDomain`；MR 边界/权限/错误路径纳入测试；1:1 先行 |
| 多卡拓扑与虚拟链路复杂 | 先单实例 2 对、确定性复现；跨实例 socket 可选后补 |
| 依赖 DPU Gen1 与 GPGPU EP | 规范/设备模型可早期并行；`REL-M5c` 以 `REL-M3`+`REL-M4` 为硬前置 |
| 性能预期误解 | 文档明确功能模拟器，不承诺线速/性能指标 |

## 8. 排期与状态引用

- 里程碑映射：`RDMA-M0`→`REL-M0`；`RDMA-M1`–`M4`→`REL-M5`
  （v0.9，2027-12/2028-01 示意，10–16 周）；`RDMA-M5`→`REL-M8`。
- 依赖 `REL-M3` + `REL-M4`；`VIRTIO-RDMA` spec/设备模型建议在 `REL-M1`–
  `REL-M3` 期间并行起步。估算/关键路径见
  [`../master-plan.md`](../master-plan.md) §4；live 状态只由
  [`../../status/status.json`](../../status/status.json) 表达。
