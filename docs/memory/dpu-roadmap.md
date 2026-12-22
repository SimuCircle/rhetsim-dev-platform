---
name: dpu-roadmap
plan_id: PLAN-DPU
description: "Sapphire DPU 代际路线：按 BlueField-2 建模，Roadmap 按 BlueField-3/BlueField-4 演进，并集成 VIRTIO-RDMA 与 virtio-nvme"
status: active
metadata:
  type: project
---

# Sapphire DPU Roadmap（BlueField-2 → BlueField-3 → BlueField-4）

> 状态：活跃规划 · 2026-12-21
>
> 范围：功能模拟器（functional）口径；性能/时序/cycle-accurate 建模后置，不在本路线
> 的功能阶段验收内。
>
> 发布归属：本文（`PLAN-DPU`）维护 DPU Gen1/Gen2 的功能范围与 exit criteria
> 细节；发布时间线与顶层里程碑见 [`roadmap.md`](../plans/roadmap.md) 与
> [`master-plan.md`](../plans/master-plan.md)（Gen1 = `REL-M2–REL-M3`，
> Gen2 2a = `REL-M5`，2b 后置 Preview，Gen3 仅本文内部长期路线）。
>
> 相关文档：[sapphire-dpu-plan.md](sapphire-dpu-plan.md)（现有 Corundum NIC +
> Sapphire DPU 需求/方案）、[2026-12-21 模拟器评审](../reviews/2026-12-21-simulator-review.md)、
> [x86-kvm.md](x86-kvm.md)、[dc-1-x86-dpu.md](dc-1-x86-dpu.md)。

## 1. 目标与定位

构建一条可代际演进的 DPU 产品线（项目名 **Sapphire**）：

- **Gen1（基线）**：参考 **NVIDIA BlueField-2** 的功能形态建模——多 function
  PCIe EP + 内部 RISC-V 控制面 + 刚玉（Corundum）NIC + virtio-net + virtio-blk；
  在 `x86-kvm` 宿主上由标准 Linux 驱动枚举并完成数据面闭环。
- **Gen2（演进）**：参考 **BlueField-3** 的功能形态——多 PF/VF、PCIe switch
  仿真/热插拔、e-switch/representor、管理面增强，并集成 **VIRTIO-RDMA** 与
  **virtio-nvme**；支持与 Sagora GPGPU 的 GPUDirect RDMA 路径。
- **Gen3（远期路线）**：参考 **BlueField-4** 的服务器级 DPU 形态——以大内存/
  大存储/多控制域/完整 virtual I/O 套件为目标的功能抽象，作为长期 roadmap，
  不进入首个正式发布承诺。

原则：

1. **功能语义优先**：先实现 host-visible 的 PCIe/队列/描述符/DMA/中断/复位/
   寄存器语义；BlueField 各代的线速（200G/400G/800G）与 PCIe Gen4/5/6 物理层、
   Arm/Grace 微架构周期在功能阶段不复刻，性能阶段再建模。
2. **单一 DPU 项目、多代际 profile**：Gen1/Gen2/Gen3 通过同一 DPU 组件的
   generation/profile 配置与 function 列表演进，不维护三套代码。
3. **组件解耦、先独立后集成**：VIRTIO-RDMA、virtio-nvme 作为 vFabricHub 的
   独立项目/组件先完成 spec 与单独验证，再作为 DPU 的 host-visible function
   集成；DPU 负责多功能框架、控制面、内部交换与集成验收。
4. **真实软件路径**：x86-kvm 宿主内使用标准 Linux 驱动（Corundum 驱动、
   `virtio_net`、`virtio_blk`、后续 `rdma-core`/NVMe 相关驱动）；模型不提供
   绕过 PCIe/MMIO/DMA/中断的后门。
5. **可复现验收**：每个 generation/milestone 都要求可公开获取的镜像/资产、
   一条可复现命令、`lspci`/驱动 probe/数据面结果和 evidence/CI 记录。
6. **命名边界**：BlueField-2/3/4 仅作架构参考与能力对标，不作为产品名，
   不宣称与 NVIDIA 硬件/固件/DOCA 兼容。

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
- 参考现有 `sapphire-dpu-plan.md` 中已冻结的 Corundum NIC 需求、接口抽取、
  队列/DMA/MSI-X/驱动验收路径。

## 3. 架构模型

```text
x86-kvm host (Linux + OVMF/ACPI)
        │  PCIe root complex / ECAM
        ▼
Sapphire DPU（一个物理 PCIe EP，多 function）
  ├─ Host-visible PCI functions
  │    ├─ func0: Corundum NIC host PF（刚玉）
  │    ├─ func1: virtio-net PF（modern virtio-pci）
  │    ├─ func2: virtio-blk PF（modern virtio-pci）
  │    └─ （Gen2+）VF/多 PF、virtio-rdma PF、virtio-nvme PF、管理/RShim 类功能
  ├─ 内部 RISC-V 控制域（Sapphire controller / firmware）
  │    ├─ 控制服务：function 配置、队列/中断管理、reset/FLR、telemetry/管理
  │    ├─ 内部 e-switch / representor（Gen2+）
  │    └─ 内部存储/SNAP-like 服务（virtio-blk/nvme 后端）
  └─ Function backend 注册表
       ├─ Corundum NIC 数据面（host PF ↔ 网络端口）
       ├─ virtio-net backend（↔ 内部 e-switch/Corundum uplink）
       ├─ virtio-blk backend（↔ 内部存储服务）
       ├─ virtio-rdma backend（Gen2+；↔ RoCE/RDMA 引擎）
       └─ virtio-nvme backend（Gen2+；↔ 存储服务）
```

关键边界：

- 每个 host-visible function 独立 config space、BAR、class/vendor-device ID、
  MSI-X/INTx、driver binding、BDF function 号；整槽 presence/power 作用于整个
  DPU，FLR/reset 至少支持 function 级隔离语义。
- DPU 内部 RISC-V 域是控制面与后端服务宿主（类比 BlueField-2 的 Arm
  子系统/controller），不作为 host 可见的普通功能（若需要管理/RShim 类通道，
  作为单独的管理 function 后置）。
- VIRTIO-RDMA / virtio-nvme 在 DPU 内以独立 function 出现，复用各自项目的
  frontend/backend 组件；DPU 只负责多功能集成、资源路由和配置。

## 4. 代际定义与验收

### Gen1：BlueField-2 基线

**功能范围**

- 一个 DPU PCIe EP，多 function：
  - `func0` Corundum NIC host PF（刚玉 NIC）：PCIe config/BAR、队列、
    descriptor、doorbell、DMA、MSI-X/INTx、link/MAC/统计、Linux 驱动 probe
    与收发闭环；
  - `func1` virtio-net PF：modern virtio-pci，宿主 `virtio_net` 驱动；
    数据面经 DPU 内部转发/后端（连接到 Corundum uplink 或内部 loopback/switch，
    按配置可选）；
  - `func2` virtio-blk PF：modern virtio-pci，宿主 `virtio_blk` 驱动；后端为
    DPU 内部存储服务/SRAM（可支持 rootfs/文件系统读写）；
  - 内部 RISC-V 控制域：boot、function 配置/控制、队列/中断/复位管理、
    最小控制通道/固件；内部 e-switch/虚机数据转发可由简单模型承载。
- 多 function 公共语义：Header Type multifunction、BDF 枚举、各 function
  独立 BAR/MSI-X/FLR、IOMMU/DMA 隔离、slot power/reset。
- 配置/资产遵循功能模拟器规则：x86-kvm 宿主、公开可构建的 Linux 镜像/
  initramfs/驱动、可复现测试脚本。

**明确不在 Gen1（挪至 Gen2 或后续）**

- SR-IOV VF/多 PF、PCIe switch emulation + 热插拔、ECPF/representor 完整
  拓扑、RShim/BMC/OOB/NC-SI/MCTP 管理面；
- VIRTIO-RDMA、virtio-nvme、RDMA/RoCE、GPUDirect RDMA；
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

### Gen2：BlueField-3 演进

**功能范围**（在 Gen1 之上增量）

- 多 PF / SR-IOV VF：VF 创建/枚举/config/BAR/MSI-X、VF 隔离与 DMA/IOMMU
  约束、per-VF 通知；
- PCIe switch emulation（可按配置启用）与 virtio/vf 功能热插拔（plug/unplug、
  presence/attention）；
- 内部 e-switch/representor 语义：host PF/VF 与内部 uplink/端口转发，
  port representor（控制面可见）；
- 管理面增强：RShim/调试/管理 function（按需裁剪）、固件/配置项（function
  数量、virtio 开关、MTU/MAC/GID 等）；
- **集成 VIRTIO-RDMA**：host-visible virtio-rdma function，绑定
  vFabricHub 的 VIRTIO-RDMA 前端/后端与 RoCE/RDMA 引擎；支持 RC QP、
  MR/MKEY、RDMA READ/WRITE（范围以 VIRTIO-RDMA 规范为准）；
- **集成 virtio-nvme**：host-visible virtio-nvme function，复用 virtio-nvme
  项目的前端/存储后端；与 virtio-blk 的关系按项目决策并存或可配置替代；
- **GPUDirect RDMA**：DPU RDMA 引擎经 PCIe peer/IOMMU 直接读写 Sagora
  GPGPU VRAM；与 1:1 GPGPU 配对场景验收；
- 多端口/多队列/多 VF 资源限制与配置校验（对齐 BlueField-3 功能的
  功能语义，不要求 400GbE 时序）。

**Gen2 验收（exit criteria）**

1. SR-IOV VF 创建/销毁、宿主枚举、VF 驱动 probe 与数据面（vNIC/virtio/
   RDMA 任选组合）；
2. PCIe switch emulation + 热插拔（至少 virtio-net/virtio-blk 或对应 PF
   的插拔）在宿主侧可见且生命周期正确；
3. VIRTIO-RDMA：标准 `rdma-core` 用户态程序/测试设备可枚举并对本地/对端
   内存做 RDMA READ/WRITE，MR 权限/错误语义正确；
4. GPUDirect RDMA：GPGPU 显存注册 MR 后，DPU RDMA READ/WRITE 直读写出
   正确数据，无需 host 内存 bounce；
5. virtio-nvme：宿主驱动枚举、队列/命令/读写/错误路径正确；
6. 内部 e-switch/representor 控制面能观测 host PF/VF 与 uplink 的转发关系；
7. 可复现、可公开资产与 evidence；性能指标仅作记录，不作签核门槛。

### Gen3：BlueField-4 演进（长期路线）

**方向**（仅 roadmap，不进入当前功能发布承诺）

- 控制面从单 RISC-V 域演进为多核/多域（类比 BlueField-4 集成 Grace CPU），
  支持更大内存/存储与更复杂管理/隔离；
- 800GbE/PCIe Gen6 级能力的**功能抽象**（线速/PHY/周期仍后置）；
- 完整 virtual I/O 套件：virtio-net/blk/rdma/nvme 全 PF/VF 形态、多 host/
  scale-in AI 工厂控制面能力；
- 与 HetArch/服务器平台的协同（更大规模多域、虚拟化、CXL 等按后续计划）。

**进入条件**：Gen1/Gen2 已稳定并被真实场景验证；有明确的需求/伙伴/性能阶段
资源后再展开。

## 5. vFabricHub 项目与依赖

| 项目 | 归属 | 职责 | 进入 DPU 的时机 |
|---|---|---|---|
| **Sapphire DPU** | vFabricHub | DPU 多 function endpoint、内部 RISC-V 控制域、e-switch/存储服务、代际 profile、集成验收 | 主线 |
| **Corundum NIC（刚玉）** | vFabricHub | 独立 PCIe 网卡组件（寄存器/队列/DMA/MSI-X/Linux 驱动），作为 DPU func0/网络数据面 | Gen1 基线 |
| **VIRTIO-RDMA** | vFabricHub | VIRTIO-RDMA 规范 + virtio 前端 + RDMA/RoCE 后端（RC QP/MR/GPUDirect peer） | 先独立验收；**Gen2 集成** |
| **virtio-nvme** | vFabricHub | virtio-nvme 规范/设备/存储后端 | 先独立验收；**Gen2 集成（Gen3 扩展）** |
| **Sagora GPGPU** | SagoraAI | GPGPU 项目，GPUDirect RDMA 的 peer memory 提供方 | Gen2 通过 DPU RDMA 配对验证 |
| **Leo-Linux** | Leo-Linux | Corundum/virtio-net/blk/rdma/nvme 驱动与内核适配、发行版/initramfs | 全程配套 |
| **RhetSim / SimuCircle** | SimuCircle | PCIe/virtio/IOMMU/证据/平台框架，不引入 DPU 专有分支 | 全程底座 |

依赖顺序（硬约束）：

```text
Corundum NIC + virtio-net/blk（可独立）
        │
        ▼
Gen1 DPU（x86-kvm 多功能基线）
        │   + VIRTIO-RDMA / virtio-nvme 独立 spec/组件
        ▼
Gen2 DPU（VF/switch + virtio-rdma/nvme + GPUDirect RDMA + 管理面）
        │   + Gen1/Gen2 真实场景验证、伙伴/需求确认
        ▼
Gen3 DPU（长期 roadmap）
```

## 6. 里程碑与验收路径

本计划内部里程碑编号为 `DPU-M0`–`DPU-M5`（带计划前缀；映射到顶层
`REL-M<n>` 见 [`plans/README.md`](../plans/README.md) §4.2 与
[`master-plan.md`](../plans/master-plan.md) §7）。

| 里程碑 | 内容 | 交付物/验收 |
|---|---|---|
| **DPU-M0 契约冻结** | DPU 代际/profile schema；Gen1 function 布局；Corundum 寄存器/队列/驱动契约；内部 RISC-V 控制域与 function 注册接口；VIRTIO-RDMA、virtio-nvme 独立 spec v0.1；x86 宿主资产说明 | 文档/契约评审通过；manifest 配置项可表达 Gen1/2/3 能力开关 |
| **DPU-M1 Gen1 功能 bring-up** | 多功能 PCIe EP（刚玉 PF + virtio-net PF + virtio-blk PF）+ 内部 RISC-V 控制域；驱动 probe 与最小数据面 | `lspci` 多 function + 驱动 bind；单功能/多功能冒烟 |
| **DPU-M2 Gen1 验收** | Corundum 收发、virtio-net 连通、virtio-blk 读写/rootfs、FLR/隔离/IOMMU 回归 | Gen1 exit criteria 全部通过；可复现脚本 + evidence；作为 DPU hero demo 候选 |
| **DPU-M3 Gen2 基础** | SR-IOV VF/多 PF、PCIe switch emulation/热插拔、e-switch/representor、管理面 | VF/热插拔/e-switch 回归 |
| **DPU-M4 Gen2 集成** | VIRTIO-RDMA + virtio-nvme 作为 DPU functions；GPUDirect RDMA 与 Sagora GPGPU 单 pair/多卡路径 | Gen2 exit criteria；rdma-core/GPUDirect 测试与证据 |
| **DPU-M5 Gen3 探索** | 多域/大内存/大存储/完整 virtual I/O/服务器级控制面 | 仅在设计/原型验证达到进入条件后立项 |

时间窗口（建议，随团队/资产调整）：`DPU-M0` 先于实现；Gen1
（`DPU-M1`–`DPU-M2`）作为首个可演示目标，Gen2（`DPU-M3`–`DPU-M4`）在 Gen1
稳定并完成项目接口后推进；Gen3（`DPU-M5`）不设当前发布日期。映射到顶层：
`DPU-M0`→`REL-M0`，`DPU-M1`→`REL-M2–REL-M3`，`DPU-M2`→`REL-M3`，
`DPU-M3`→2b 后置，`DPU-M4`→2a 部分 `REL-M5`（2b 部分后置），`DPU-M5`→
post-v1.0 长期路线。

## 7. 发布与场景关系

> 顶层发布时间线与里程碑编号见 [`roadmap.md`](../plans/roadmap.md) 与
> [`master-plan.md`](../plans/master-plan.md)：本文 Gen1 = `REL-M2–REL-M3`，
> Gen2 2a（VIRTIO-RDMA/virtio-nvme/GPUDirect）= `REL-M5`，Gen2 2b
> （VF/switch/热插拔/RShim）后置 Preview，Gen3 仅本文内部长期路线。

- **开源功能模拟器发布**：
  - 先发 `RISC-V virt` + `K230` 的开发者预览，尽早获得社区反馈；
  - **DPU hero 发布**（Gen1 完成 + Gen2 预演）可作为正式大版本核心卖点：
    `x86-kvm + BlueField-2-like DPU（刚玉 NIC + virtio-net + virtio-blk）`；
  - Gen2（VF/switch + VIRTIO-RDMA/virtio-nvme + GPUDirect RDMA）作为后续
    hero 版本，不承诺在首个正式发布全部就绪。
- **与 GPGPU 场景**：Gen2 的 GPUDirect RDMA/virtio-rdma 是 Sagora GPGPU
  多卡通信（6.3 阶段）的 DPU 侧依赖；两者按 1:1 配对场景联调。
- README/发布说明需明确列出 Supported / Preview / Planned，未完成代际不得
  标为 Supported。

## 8. 风险与缓解

| 风险 | 影响 | 缓解 |
|---|---|---|
| 多 function/VF/switch/热插拔范围膨胀 | 首发延期 | Gen1 锁定三 function + 内部控制域；VF/switch/hotplug 放 Gen2；用 profile 开关隔离 |
| Corundum 寄存器/队列/驱动契约不完整 | 驱动 probe/收发受阻 | `DPU-M0` 从选定 Corundum 版本 RTL/头文件/驱动抽取并冻结契约；先最小测试模块再切真实驱动 |
| VIRTIO-RDMA/virtio-nvme 标准与内核驱动成熟度 | 集成返工 | 两项目先独立 spec/组件验收；明确 virtio 1.x/PCI 现代接口；驱动归 Leo-Linux 协同 |
| GPUDirect RDMA peer 路径/IOMMU 复杂 | 数据面错误/隔离漏洞 | 复用 DmaPort/IOMMU；先单 pair 本地闭环再跨节点；MR 权限与错误路径纳入测试 |
| 功能模拟速度/资产不可公开 | 演示不可复现 | 明确功能第一，小模型/小规模 workload；公开资产/hash；CI 环境要求显式化 |
| 与 NVIDIA BlueField 命名/兼容误读 | 法律/市场风险 | 文档明确仅作能力对标，不使用 NVIDIA 商标/驱动/固件，不做 DOCA 兼容承诺 |
| 团队/注意力被 DPU+GPGPU+server 多线稀释 | 长期停滞 | 本路线以 Gen1/Gen2 为承诺，Gen3 仅 roadmap；与 RISC-V/K230 共享底层不重复造轮子 |

## 9. 待确认决策

1. **Gen1 function 布局**：是否就定
   `func0 刚玉 NIC host PF + func1 virtio-net PF + func2 virtio-blk PF`？
   内部 RISC-V 控制域是否保留为内部域（对应 BlueField-2 Arm/controller），
   还是作为独立管理 function？Gen1 是否需要 RShim/管理通道？
2. **VIRTIO-RDMA / virtio-nvme 集成代际**：按本路线放 **Gen2**（推荐）；
   是否同意它们先作为 vFabricHub 独立 spec/组件验收后再被 DPU 引用？
3. **virtio-blk 与 virtio-nvme 关系**：Gen2 后并存（兼容）还是由 virtio-nvme
   替代部分 blk 场景？
4. **BlueField-4 类比**：Gen3 控制面继续用 RISC-V 多核/多域，还是仅做与 ISA
   无关的功能抽象？
5. **Corundum 版本/首版功能**：选定 Corundum 版本、端口数、队列数、队列深度、
   VLAN/checksum/RSS/flow steering 等首版子集。
6. **发布节奏**：是否接受"先开发者预览（RISC-V+K230），Gen1 DPU -->
   Gen2（VIRTIO-RDMA/virtio-nvme/GPUDirect）作为后续 hero 版本"的两段式。

## 10. 参考

- [sapphire-dpu-plan.md](sapphire-dpu-plan.md) — Corundum NIC/Sapphire DPU
  既有需求与接口方案
- 现有代码：`components/accel/rhetsim-dpu-sapphire/`（composite endpoint /
  多 function 基础）、`foundation/rhetsim-pci/`、`components/virtio/rhetsim-virtio/`
- 外部对标（仅作架构参考，不代表兼容）：NVIDIA BlueField-2 / BlueField-3 /
  BlueField-4 公开 datasheet 及 virtio-net/virtio-blk emulation、SNAP、
  DPU-operation 文档。
