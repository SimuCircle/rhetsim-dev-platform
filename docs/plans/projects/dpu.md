---
name: dpu-plan
plan_id: PLAN-DPU
description: "Sapphire DPU 代际路线：Gen1 初始最小基线、Gen2 对标 BlueField-2、Gen3 对标 BlueField-3（REL-M19 / v1.6.0）、Gen4/后续 BlueField-4 长期路线"
status: active
metadata:
  type: project
---

# Sapphire DPU 子项目计划（Gen1 → Gen2 BlueField-2 → Gen3 BlueField-3 → Gen4/后续）

> 状态：活跃规划 · 2026-12-25（按 `DEC-002`/`DEC-004` 修订代际映射）
>
> 范围：功能模拟器（functional）口径；性能/时序/cycle-accurate 建模后置，不在本路线
> 的功能阶段验收内。
>
> 发布归属：本文（`PLAN-DPU`）维护 DPU Gen1/Gen2/Gen3 的功能范围与 exit
> criteria 细节；发布时间线与顶层里程碑见 [`roadmap.md`](../roadmap.md) 与
> [`master-plan.md`](../master-plan.md)（Gen1 = `REL-M2–REL-M3`；Gen2 =
> `REL-M5` / v0.5.0；Gen3 = `REL-M19` / v1.6.0；排期按 `DEC-010`）。
>
> 相关文档：[dpu-requirements.md](dpu-requirements.md)（Corundum NIC +
> Sapphire DPU 需求/方案）、[decisions.md](../decisions.md)（`DEC-002`/`DEC-004`）、
> [2026-12-21 模拟器评审](../../reviews/2026-12-21-simulator-review.md)、
> [x86-kvm.md](../../memory/x86-kvm.md)、[dc-1-x86-dpu.md](../../memory/dc-1-x86-dpu.md)。

## 1. 目标与定位

构建一条可代际演进的 DPU 产品线（项目名 **Sapphire**）：

- **Gen1（Sapphire 初始最小 DPU 基线）**：单 host 多 function PCIe EP +
  内部 RISC-V 控制域 + 刚玉（Corundum）NIC + virtio-net + virtio-blk；在
  `x86-kvm` 宿主上由标准 Linux 驱动枚举并完成数据面闭环；仅 static PF。
- **Gen2（BlueField-2 严格 host-visible baseline，单 host）**：模拟 PCIe
  switch、Corundum NIC PF + 原生 PCIe RDMA / GPUDirect RDMA、RShim-like 管理
  function、virtio-net/virtio-blk/NVMe emulation PF/VF（含 static PF、
  hotplug PF、SR-IOV VF、SF representor）；**multi-host 放 Gen3**。
- **Gen3（BlueField-3 严格 host-visible baseline，`REL-M19` / v1.6.0）**：新增
  **multi-host**、更大规模 PF/VF 与端口/资源模型、virtio-fs emulation、完整
  e-switch/representor、管理面/遥测/固件配置增强与 RDMA/GPUDirect 多卡拓扑
  扩展。
- **Gen4/后续（BlueField-4 长期路线）**：参考 BlueField-4 的服务器级 DPU
  形态——大内存/大存储/多域控制处理器/完整 virtual I/O 套件；仅长期 roadmap，
  不进入当前发布承诺。

原则：

1. **功能语义优先**：先实现 host-visible 的 PCIe/队列/描述符/DMA/中断/复位/
   寄存器语义；BlueField 各代的线速（200G/400G/800G）与 PCIe Gen4/5/6 物理层、
   Arm/Grace 微架构周期在功能阶段不复刻，性能阶段再建模。
2. **单一 DPU 项目、多代际 profile**：Gen1/Gen2/Gen3（及后续）通过同一 DPU
   组件的 generation/profile 配置与 function 列表演进，不维护多套代码。
3. **组件解耦、先独立后集成**：Corundum NIC、原生 PCIe RDMA 网络 PF/RDMA
   引擎、NVMe/virtio-blk/virtio-fs 后端在各自项目/组件中验证后再集成；`VIRTIO-RDMA`
   若保留仅作内部引擎/后续演进，不作为 Gen2 的 BF2 host-visible 前端；
   `virtio-nvme` 不作为 BF baseline 主表述。
4. **真实软件路径**：x86-kvm 宿主内使用标准/公开驱动路径（Corundum Linux
   驱动、`virtio_net`、`virtio_blk`、`nvme`、手动支持的 RDMA 驱动/provider）；
   模型不提供绕过 PCIe/MMIO/DMA/中断的后门。
5. **可复现验收**：每个 generation/milestone 都要求可公开获取的镜像/资产、
   一条可复现命令、`lspci`/驱动 probe/数据面结果和 evidence/CI 记录。
6. **命名边界**：BlueField-2/3/4 仅作架构参考与能力对标，不作为产品名，
   不宣称与 NVIDIA 硬件/固件/DOCA/SNAP/RShim 兼容；合规口径按 `DEC-011`。

## 2. 当前 RhetSim 基础

已具备、可直接复用：

- `foundation/rhetsim-pci`：`PciHost`/`PciFunction`、ECAM/config/BAR/MSI-X、
  `set_multifunction()`（Header Type bit 7）、slot/presence/power、SR-IOV VF
  config 基础。
- `components/virtio/rhetsim-virtio`：现代 virtio-pci、virtqueue、
  `VirtioNet`、`VirtioBlk` 等后端/功能与 MSI-X 支持。
- `components/accel/rhetsim-dpu-sapphire`：composite PCIe endpoint 已有
  **func0 = RiscvSocDevice（内部 RISC-V 控制域/virtio service）** +
  **可选 func1 = virtio-blk** 的多 function 结构
  （`endpoint.rs:135-215`）。
- `x86-kvm` 宿主实例、ACPI/OVMF/PCIe root complex、IOMMU/DmaPort、内层
  RISC-V 子域 boot 与 evidence/checker 基础设施。
- 参考现有 `dpu-requirements.md`（`PLAN-DPU-REQ`）中已冻结的 Corundum NIC 需求、接口抽取、
  队列/DMA/MSI-X/驱动验收路径。

## 3. 架构模型

```text
Gen1（x86-kvm 单 host）
  PCIe root complex
    └─ Sapphire DPU（多 function PCIe EP，static PF）
         ├─ func0: Corundum NIC host PF（刚玉）
         ├─ func1: virtio-net PF（modern virtio-pci）
         ├─ func2: virtio-blk PF（modern virtio-pci）
         └─ 内部 RISC-V 控制域（非 host-visible）
              └─ controller/配置/队列/IRQ/reset/存储后端

Gen2（BlueField-2 严格 host-visible baseline，单 host）
  PCIe root complex
    └─ 模拟 PCIe switch（upstream + downstream 端口）
         ├─ Network PF: Corundum NIC PF + 原生 PCIe RDMA / GPUDirect
         ├─ Management function: RShim-like（DMA controller/管理通道）
         ├─ virtio-net PF/VF（modern virtio-pci）
         ├─ virtio-blk PF/VF（modern virtio-pci）
         └─ NVMe emulation PF/VF（标准 NVMe controller 类设备）
  内部 RISC-V 控制域（非 host-visible）:
    controller/管理服务 + SF representor + e-switch/转发 + 存储后端

Gen3（BlueField-3 严格 host-visible baseline，`REL-M19` / v1.6.0）
  ├─ multi-host（多个 host PCIe root complex 接入同一 DPU switch）
  ├─ 更大规模 PF/VF、端口/队列/资源模型
  ├─ virtio-fs emulation、NVMe/virtio-blk/virtio-net 规模扩展
  ├─ 完整 e-switch/representor 与管理/遥测/固件配置增强
  └─ RDMA/GPUDirect 多卡与拓扑扩展
```

关键边界：

- 每个 host-visible function 独立 config space、BAR、class/vendor-device ID、
  MSI-X/INTx、driver binding、BDF function 号；整槽 presence/power 作用于整个
  DPU，FLR/reset 至少支持 function 级隔离语义。
- DPU 内部 RISC-V 域是控制面与后端服务宿主（功能对应 BlueField-2 的 Arm
  子系统/controller），Gen1 不暴露 host-visible 管理 function；Gen2 以独立
  RShim-like 管理 function 暴露最小管理通道，不要求 NVIDIA `rshim` 兼容。
- Gen2 RDMA verbs 能力挂在 network PF 上（DEC-004），不引入 `virtio-rdma`
  host function；NVMe 以标准 NVMe controller emulation 呈现，与 `virtio-blk`
  均可配置启用。

## 4. 代际定义与验收

### Gen1：Sapphire 初始最小 DPU 基线

**功能范围**

- 一个 DPU PCIe EP（单 host），多 function，仅 static PF：
  - `func0` Corundum NIC host PF（刚玉 NIC）：PCIe config/BAR、队列、
    descriptor、doorbell、DMA、MSI-X/INTx、link/MAC/统计、Linux 驱动 probe
    与收发闭环；
  - `func1` virtio-net PF：modern virtio-pci，宿主 `virtio_net` 驱动；
    数据面经 DPU 内部转发/后端（连接到 Corundum uplink 或内部 loopback/switch，
    按配置可选）；
  - `func2` virtio-blk PF：modern virtio-pci，宿主 `virtio_blk` 驱动；后端为
    DPU 内部存储服务/SRAM（可支持 rootfs/文件系统读写）；
  - 内部 RISC-V 控制域：boot、function 配置/控制、队列/中断/复位管理、
    最小控制通道/固件；内部 e-switch/数据转发可由简单模型承载。
- 多 function 公共语义：Header Type multifunction、BDF 枚举、各 function
  独立 BAR/MSI-X/FLR、IOMMU/DMA 隔离、slot power/reset。
- 配置/资产遵循功能模拟器规则：x86-kvm 宿主、公开可构建的 Linux 镜像/
  initramfs/驱动、可复现测试脚本。

**明确不在 Gen1（移入 Gen2/Gen3）**

- PCIe switch emulation、SR-IOV VF/hotplug PF、SF representor；
- 管理/RShim-like function、NVMe emulation；
- RDMA、原生 PCIe RDMA 网络 PF、GPUDirect RDMA；
- multi-host；
- 性能/线速/时序模型（200GbE/PCIe Gen4 仅作能力标签，不作周期/带宽签核）。

**Gen1 验收（exit criteria）**

1. x86-kvm 宿主 `lspci -nn` 显示同一个 DPU 设备下的多 function
   （Corundum PF / virtio-net / virtio-blk）；
2. 三个宿主驱动均 probe 成功，`dmesg` 无错误/未处理异常；
3. Corundum：link up，发包/收包闭环（内部回环或对端），统计计数可读；
4. virtio-net：出现在宿主网络接口列表，ping/TCP 与 DPU 后端路径可通；
5. virtio-blk：出现 `/dev/vdX`，读写/文件系统（或作为 rootfs 启动）通过；
6. function 级 FLR/复位/配置读写互不破坏其他 function（若设备级 reset
   语义则明确记录）；DMA/IOMMU 映射正确；
7. 可复现脚本 + 公开资产 + evidence/日志归档，纳入回归测试。

### Gen2：BlueField-2 严格 host-visible baseline（单 host）

**功能范围**（在 Gen1 之上增量）

- **模拟 PCIe switch**：upstream + downstream 端口，暴露各 host-visible
  function；**multi-host 不纳入 Gen2（放 Gen3）**。
- **Network PF**：Corundum NIC host PF + **原生 PCIe RDMA verbs**（DEC-004）：
  自有 Vendor/Device ID、PCIe config/BAR/MSI-X/队列/doorbell/UAPI 与自有驱动/
  provider；真实 Corundum Linux 驱动 probe/收发闭环为最终验收。
- **Management function**：host-visible RShim-like 管理 function（DMA
  controller/管理通道角色；自有 ID + 最小 host 驱动；不要求 NVIDIA `rshim`/
  DOCA 兼容），提供控制/状态/复位/管理通道。
- **virtio-net PF/VF**：modern virtio-pci、宿主 `virtio_net` 驱动；支持
  static PF、hotplug PF、SR-IOV VF 与 DPU 侧 SF representor；
- **virtio-blk PF/VF**：modern virtio-pci、宿主 `virtio_blk` 驱动；支持
  static PF/hotplug PF/SR-IOV VF；后端为 SNAP-like/内部存储服务；
- **NVMe emulation PF/VF**：标准 NVMe controller 类设备与宿主 `nvme` 驱动；
  SPDK-like/内部存储后端；与 `virtio-blk` 并存、可配置启用（`virtio-nvme`
  不作为 BF2 baseline 主表述）；
- **GPUDirect RDMA**：经 PCIe P2P/peer memory、`DmaPort`/`TranslationDomain`/
  IOMMU 权限边界，使 RDMA 引擎直读/直写 Sagora GPGPU VRAM；host 软件路径为
  手动支持的 GPL 内核模块 + `rdma-core` provider；MR 权限/越界/错误路径纳入
  契约与测试；与 Sagora GPGPU 端到端 1:1 联调在 `REL-M4`/`REL-M5`/`REL-M7` 验收；
- **内部 RISC-V 控制域**：controller/管理服务、配置/队列/IRQ/FLR/reset、
  SF representor、最小内部 e-switch/转发与存储后端；
- **Gen2 明确裁剪**：multi-host 放 Gen3；不做 400GbE/PCIe Gen4 线速/物理层/
  周期性能模型。

**Gen2 验收（exit criteria）**

1. x86-kvm 宿主 `lspci -nn` 显示 PCIe switch 下游的 Corundum PF、
   RShim-like 管理 function、virtio-net、virtio-blk、NVMe emulation
   function；
2. Corundum、`virtio_net`、`virtio_blk`、`nvme` 驱动 probe 成功，`dmesg`
   无错误/未处理异常；
3. static PF、hotplug PF、SR-IOV VF 创建/销毁/枚举/驱动 probe 与数据面
   （virtio-net/blk、NVMe 任选组合）通过，FLR/隔离/IOMMU 回归通过；
4. 管理 function 的控制/状态/复位/管理通道可用（自有 host 驱动），不破坏
   其他 function；
5. virtio-net/virtio-blk/NVMe 的读写、队列、错误/背压路径与 SF representor
   可观测性通过；
6. RDMA：标准 `rdma-core`/`perftest` 可枚举并完成 RDMA READ/WRITE，MR/MKEY
   权限/错误语义正确；
7. GPUDirect RDMA：GPGPU 显存注册 MR 后，DPU RDMA READ/WRITE 直读写出正确
   数据，无需 host 内存 bounce；越界/权限错误被拒绝（与 Sagora GPGPU 端到端
   验收在 `REL-M4`/`REL-M5`/`REL-M7`）；
8. 可复现、可公开资产与 evidence；性能指标仅作记录，不作签核门槛。

### Gen3：BlueField-3 严格 host-visible baseline（`REL-M19` / v1.6.0）

**方向**（`REL-M19` / v1.6.0，不阻塞 v1.0.0 / `REL-M12`）

- **multi-host**：多个 host PCIe root complex 接入同一 DPU PCIe switch
  （Gen2 裁剪项，放 Gen3）；每 host 独立 downstream port/function 分区、
  DMA/IOMMU/IRQ 隔离、管理归属与跨 host 转发；
- **更大规模 PF/VF 与资源模型**：多 PF/多端口、多队列、多 VF、per-VF 隔离、
  资源限制与配置校验；
- **PCIe switch 扩展**：更多 downstream/hotplug 端口；
- **仿真设备扩展**：virtio-fs emulation；NVMe/virtio-blk/virtio-net 规模与
  配置扩展；
- **完整 e-switch/representor**：host PF/VF + uplink + port/app representor
  的转发关系与控制面观测；
- **管理面增强**：管理/调试/遥测/固件配置增强（功能抽象，不要求 NVIDIA
  BMC/RShim/DOCA 二进制兼容）；
- **RDMA/GPUDirect 扩展**：多卡/多端口/更大规模拓扑扩展；
- 仍为功能模拟器口径：不做 400GbE/PCIe Gen5/DDR5 线速、PHY、周期/性能模型。

**进入/验收**：具体 exit criteria 与里程碑在 Gen3 启动前随 `PLAN-DPU`
更新冻结；不阻塞 v1.0。

### Gen4/后续：BlueField-4 长期路线

**方向**（仅 roadmap，不进入当前功能发布承诺）

- 控制面从单 RISC-V 域演进为多核/多域（类比 BlueField-4 集成 Grace CPU），
  支持更大内存/存储与更复杂管理/隔离；
- 800GbE/PCIe Gen6 级能力的**功能抽象**（线速/PHY/周期仍后置）；
- 完整 virtual I/O 套件：virtio-net/blk/rdma/nvme 全 PF/VF 形态、多 host/
  scale-in AI 工厂控制面能力；
- 与 HetArch/服务器平台的协同（更大规模多域、虚拟化、CXL 等按后续计划）。

**进入条件**：Gen1/Gen2/Gen3 已稳定并被真实场景验证；有明确的需求/伙伴/
性能阶段资源后再展开。

## 5. vFabricHub 项目与依赖

| 项目 | 归属 | 职责 | 进入 DPU 的时机 |
|---|---|---|---|
| **Sapphire DPU** | vFabricHub | DPU 多 function/PCIe switch、内部 RISC-V 控制域、e-switch/存储服务、代际 profile、集成验收 | 主线 |
| **Corundum NIC（刚玉）** | vFabricHub | 独立 PCIe 网卡组件（寄存器/队列/DMA/MSI-X/Linux 驱动），作为 DPU func0/网络数据面 | Gen1 基线 |
| **原生 PCIe RDMA 网络 PF / RDMA 引擎** | vFabricHub | 原生 PCIe RDMA verbs、RC QP/MR/MKEY/READ/WRITE/CQ/事件/复位与 `rdma-core` provider；GPUDirect peer memory（DEC-004） | Gen2 集成；RDMA 引擎/契约可在 Gen1 期间并行 |
| **NVMe emulation / virtio-blk / virtio-fs** | vFabricHub | NVMe controller 仿真、virtio-blk 存储后端与 virtio-fs 仿真 | NVMe/virtio-blk Gen2；virtio-fs Gen3 |
| **Sagora GPGPU** | SagoraAI | GPGPU 项目，GPUDirect RDMA 的 peer memory 提供方 | Gen2 通过 DPU RDMA 配对验证（`REL-M5`） |
| **Leo-Linux** | Leo-Linux | Corundum/virtio-net/blk/nvme/RDMA 驱动与内核适配、发行版/initramfs | 全程配套 |
| **RhetSim / SimuCircle** | SimuCircle | PCIe/virtio/IOMMU/证据/平台框架，不引入 DPU 专有分支 | 全程底座 |

依赖顺序（硬约束）：

```text
Corundum NIC + virtio-net/blk（可独立）
        │
        ▼
Gen1 DPU（x86-kvm 最小多 function 基线，static PF）
        │   + 原生 PCIe RDMA 网络 PF / RDMA 引擎 / NVMe emulation 契约
        ▼
Gen2 DPU（BlueField-2 strict：PCIe switch + 管理 function + NVMe/virtio
          emulation + VF/hotplug + 原生 RDMA/GPUDirect RDMA）
        │   + Gen1/Gen2 真实场景验证、Sagora GPGPU `REL-M6` 就绪
        ▼
Gen3 DPU（BlueField-3 strict，`REL-M19` / v1.6.0：multi-host + 规模/性能无关扩展
          + virtio-fs + 完整 e-switch/representor + 管理增强）
        │   + Gen3 真实场景验证、需求/伙伴确认
        ▼
Gen4/后续 DPU（BlueField-4 长期 roadmap）
```

## 6. 里程碑与验收路径

本计划内部里程碑编号为 `DPU-M0`–`DPU-M5`（带计划前缀；映射到顶层
`REL-M<n>` 见 [`plans/README.md`](../README.md) §4.2 与
[`master-plan.md`](../master-plan.md) §7）。

| 里程碑 | 内容 | 交付物/验收 |
|---|---|---|
| **DPU-M0 契约冻结** | DPU 代际/profile schema；Gen1 最小 function 布局；Gen2 BF2 host-visible 布局（PCIe switch/管理 function/NVMe/virtio emulation/VF/hotplug）；Gen3 multi-host/规模 outline；Corundum 寄存器/队列/驱动契约；内部 RISC-V 控制域与 function 注册接口；原生 PCIe RDMA 网络 PF/GPUDirect 契约；x86 宿主资产说明 | 文档/契约评审通过；manifest 配置项可表达 Gen1/2/3 能力开关 |
| **DPU-M1 Gen1 功能 bring-up** | 多功能 PCIe EP（刚玉 PF + virtio-net PF + virtio-blk PF）+ 内部 RISC-V 控制域；驱动 probe 与最小数据面 | `lspci` 多 function + 驱动 bind；单功能/多功能冒烟 |
| **DPU-M2 Gen1 验收** | Corundum 收发、virtio-net 连通、virtio-blk 读写/rootfs、FLR/隔离/IOMMU 回归 | Gen1 exit criteria 全部通过；可复现脚本 + evidence；作为 DPU hero demo 候选 |
| **DPU-M3 Gen2 host-visible 基础** | PCIe switch emulation、RShim-like 管理 function、virtio-net/blk/NVMe emulation PF/VF、static/hotplug PF + SR-IOV VF + SF representor | host-visible 拓扑/驱动/热插拔/VF/NVMe 回归 |
| **DPU-M4 Gen2 RDMA/GPUDirect 集成** | 原生 PCIe RDMA 网络 PF + RDMA 引擎 + GPUDirect RDMA；与 Sagora GPGPU 单 pair/多卡路径（先 2 对） | Gen2 exit criteria；rdma-core/GPUDirect 测试与证据 |
| **DPU-M5 Gen3（`REL-M19` / v1.6.0）** | multi-host、规模 PF/VF/端口、virtio-fs、完整 e-switch/representor、管理增强 | 在 Gen3 启动前冻结范围/验收；不阻塞 v1.0 |

时间窗口（建议，随团队/资产调整）：`DPU-M0` 先于实现；Gen1
（`DPU-M1`–`DPU-M2`）作为首个可演示目标（`REL-M2–REL-M3`）；Gen2
（`DPU-M3`–`DPU-M4`）在 Gen1 稳定并完成项目接口后推进，GPUDirect 端到端与
`REL-M4`/`REL-M5`/`REL-M7` 对齐（按 `DEC-010`）。Gen3（`DPU-M5`）对应
`REL-M19` / v1.6.0。映射到顶层：`DPU-M0`→`REL-M0`，`DPU-M1`→
`REL-M2–REL-M3`，`DPU-M2`→`REL-M3`，`DPU-M3`→`REL-M5`，`DPU-M4`→
`REL-M4`/`REL-M5`，`DPU-M5`→`REL-M19`。

## 7. 发布与场景关系

> 顶层发布时间线与里程碑编号见 [`roadmap.md`](../roadmap.md) 与
> [`master-plan.md`](../master-plan.md)：Gen1 = `REL-M2–REL-M3`；
> Gen2 = `REL-M5` / v0.5.0；Gen3 = `REL-M19` / v1.6.0；按 `DEC-010`。

- **开源功能模拟器发布**：
  - 先发 `RISC-V virt` + `K230` 的开发者预览，尽早获得社区反馈；
  - **DPU hero 发布**（Gen1 完成）可作为正式大版本核心卖点：
    `x86-kvm + Sapphire DPU Gen1（刚玉 NIC + virtio-net + virtio-blk）`；
  - Gen2（BlueField-2 strict：PCIe switch + 管理 + NVMe/virtio emulation +
    VF/hotplug + 原生 RDMA/GPUDirect）作为后续 hero 版本，不承诺在首个正式
    发布全部就绪；
  - Gen3（BlueField-3 strict）为 `REL-M19` / v1.6.0。
- **与 GPGPU 场景**：Gen2 的原生 PCIe RDMA 网络 PF / GPUDirect RDMA 是
  Sagora GPGPU 多卡通信（6.3 阶段）的 DPU 侧依赖；两者按 1:1 配对、先 2 对
  （2 GPGPU + 2 DPU）联调。
- README/发布说明需明确列出 Supported / Preview / Planned，未完成代际不得
  标为 Supported。

## 8. 风险与缓解

| 风险 | 影响 | 缓解 |
|---|---|---|
| Gen2 BF2 strict 范围膨胀（switch/管理/NVMe/VF/hotplug/RDMA/GPUDirect） | 进度延期 | Gen1 先锁定最小三 function + 内部控制域；Gen2 拆 `DPU-M3` host-visible 基础与 `DPU-M4` RDMA/GPUDirect；profile 开关隔离；按 DEC-002 列出裁剪项（multi-host 留 Gen3） |
| multi-host 放 Gen3 后 host 可见形态与 BF2 有偏差 | 对标口径争议 | DEC-002/PLAN-DPU 明确标为 scope 裁剪；Gen3 补 multi-host（`REL-M19`） |
| Corundum 寄存器/队列/驱动契约不完整 | 驱动 probe/收发受阻 | `DPU-M0` 从选定 Corundum 版本 RTL/头文件/驱动抽取并冻结契约；先最小测试模块再切真实驱动 |
| 原生 PCIe RDMA 网络 PF/驱动/provider 与 GPUDirect 复杂 | 数据面错误/隔离漏洞/进度风险 | 复用 DmaPort/TranslationDomain/IOMMU；`RDMA-M0` 冻结最小 verbs/格式契约；先标准 rdma-core/本地 pair 再 2 对；MR 权限/错误路径纳入测试 |
| NVMe/virtio 仿真设备与 PCIe switch 范围膨胀 | 集成返工 | Gen2 按 host-visible baseline 冻结最小功能集；virtio-fs/大规模留 Gen3 |
| 功能模拟速度/资产不可公开 | 演示不可复现 | 明确功能第一、固定短上下文/短输出 workload；公开资产/hash；CI 要求显式化 |
| 与 NVIDIA BlueField 命名/兼容误读 | 法律/市场风险 | 文档明确仅作能力对标，不使用 NVIDIA 商标/驱动/固件，不做 DOCA/SNAP/mlx5/RShim 兼容承诺 |
| 团队/注意力被 DPU+GPGPU+server 多线稀释 | 长期停滞 | 本路线以 Gen1/Gen2 为承诺，Gen3 仅 `REL-M19` / v1.6.0 roadmap；与 RISC-V/K230 共享底层不重复造轮子 |

## 9. 待确认决策

1. **Corundum 版本/首版功能**：在 `DPU-M0` 选定 Corundum 版本、参考设计/
   板级配置、端口数、队列数、队列深度及 VLAN/checksum/RSS/flow steering 等
   首版子集。
2. **Gen2 BF2 细项冻结**：`DPU-M0` 冻结 PCIe switch 端口数、管理 function
   最小接口、各 PF/VF 上限/资源限制、NVMe/virtio-blk/virtio-net 配置矩阵。
3. **原生 PCIe RDMA 网络 PF 契约**：与 `PLAN-RDMA`/`RDMA-M0` 联合冻结 PCIe
   配置/BAR/MSI-X/队列/doorbell/UAPI、verbs/MR/MKEY/CQP 与 GPUDirect peer
   memory 边界。
4. **Gen3 BF3 范围/验收**：在 Gen3 启动前冻结；multi-host、规模、virtio-fs、
   e-switch/representor 与管理增强的优先级/acceptance。
5. **发布节奏/REL 映射**：按 `DEC-010`；Gen1=`REL-M2–REL-M3`、
   Gen2=`REL-M5`、Gen3=`REL-M19`。
6. **Release/资产**：x86-kvm 宿主、公开 Linux 镜像/initramfs/驱动与
   evidence 的公开口径由 `DEC-010`/`DEC-011` 统一约束。

## 10. 参考

- [decisions.md](../decisions.md) — `DEC-002`（代际布局/Corundum）与
  `DEC-004`（原生 PCIe RDMA 网络 PF / GPUDirect / 多卡）
- [dpu-requirements.md](dpu-requirements.md) — Corundum NIC/Sapphire DPU
  既有需求与接口方案
- 现有代码：`components/accel/rhetsim-dpu-sapphire/`（composite endpoint /
  多 function 基础）、`foundation/rhetsim-pci/`、`components/virtio/rhetsim-virtio/`
- 外部对标（仅作架构参考，不代表兼容）：NVIDIA BlueField-2 / BlueField-3 /
  BlueField-4 公开 datasheet 及 virtio-net/virtio-blk/NVMe emulation、SNAP、
  DPU-operation 文档。
