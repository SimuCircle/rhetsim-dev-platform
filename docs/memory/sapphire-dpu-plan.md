---
name: sapphire-dpu-plan
plan_id: PLAN-DPU-REQ
description: 先在 RhetSim 建模 Corundum FPGA NIC，再基于该 NIC 设计 Sapphire DPU 的两阶段需求、方案与开发计划
status: planned
metadata:
  type: project
---

# Corundum NIC + Sapphire DPU 需求、方案与开发计划

> 代际路线与 BlueField-2/3/4 对标见 [dpu-roadmap.md](dpu-roadmap.md)（`PLAN-DPU`）；
> 发布时间线与顶层里程碑见 [`roadmap.md`](../plans/roadmap.md) 与
> [`master-plan.md`](../plans/master-plan.md)（对应 `REL-M2–REL-M5`）。本文
> （`PLAN-DPU-REQ`）是 Corundum NIC 与 Sapphire DPU 的需求/方案与契约抽取
> 背景，退出标准以 [dpu-roadmap.md](dpu-roadmap.md) 为准。

## 背景与目标

分两阶段推进，且第二阶段复用第一阶段成果，不重新造一套网卡：

1. **第一阶段：建模 Corundum NIC**
   - 把 Corundum 开源 FPGA 网卡做成 RhetSim 中可复用的功能型 PCIe 网卡组件；
   - 能走通 PCIe 枚举、寄存器和队列配置、DMA、MSI-X/INTx、以太网收发；
   - 以真实 Corundum Linux 驱动 probe + 发包/收包闭环为验收。
2. **第二阶段：基于 Corundum NIC 设计 Sapphire DPU**
   - 项目名称：**Sapphire**（RhetSim Sapphire DPU），代码/组件标识使用
     `sapphire-dpu` / `rhetsim-dpu-sapphire`；
   - 不重新实现网卡数据面，而是把 Corundum NIC 作为 DPU 的主机接口/网络数据面基础；
   - 在周围/内部增加 DPU 控制面、处理流水线、虚拟化/管理能力和内部计算/存储资源；
   - 作为一个可接入通用 manifest 的复合 PCIe DPU 设备/组件。

建模原则：先做 host-visible 的寄存器/队列/DMA/中断/链路功能语义，再按需加性能/时序模型；不先做逐 RTL/逐周期复刻。Corundum 内部流水线保持模型化，接口契约从选定版本的 RTL、头文件和 Linux 驱动中抽取并固化为文档。

## 已确认决策

1. **DPU 形态**：主机 PCIe 插卡式 SmartNIC/DPU（主机侧 PCIe PF/VF，网络侧
   提供物理/虚拟以太网端口）。
2. **控制面 CPU**：需要嵌入式控制面 CPU，沿用现有 `rhetsim-accel-dpu` 的
   RISC-V 子域方式，运行 DPU 固件/控制面（转发表/流表管理、VF 配置、
   遥测、异常处理等）。
3. **Sapphire DPU 首版功能范围**：
   - 基础闭环：Corundum NIC（主机 PCIe/队列/DMA/包收发）+ 管理/控制通道
     + 简单流表/转发 + 内部处理模块；
   - 首版必须包含：SR-IOV VF、ACL/流表、隧道、加密/压缩、QoS、遥测、
     DPU 固件启动，以及 virtio-net 和 virtio-blk（复用现有
     `rhetsim-virtio-net` / `rhetsim-virtio-blk` 与 PCIe/virtio-pci 基础设施）。
4. **与现有 DPU 模型的关系**：作为独立的新 DPU 产品线/项目（Sapphire），
   **复用**现有 `rhetsim-accel-dpu` 的 Composite/子域、DMA/IOMMU、
   SR-IOV、FLR、mailbox 等架构与基础设施，不替代旧模型。
5. **验收目标**：
   - 第一阶段 Corundum NIC：以真实 Corundum Linux 驱动 probe +
     发包/收包闭环为验收；
   - 第二阶段 Sapphire DPU：按第二阶段确定的功能制定验收标准（见
     “验收标准”）。

## 一、需求

### 1. 第一阶段：Corundum NIC 功能模型

#### 1.1 选型和契约冻结

- 选定 Corundum 版本/分支、参考设计或板级配置；
- 选定首版支持范围：
  - 端口数量、PCIe BAR 布局、队列数/队列深度；
  - TX/RX descriptor 格式、doorbell/queue 配置方式；
  - checksum offload、VLAN、RSS、flow steering、timestamp/PTP；
  - MSI-X/INTx、interrupt moderation；
  - 是否需要 SR-IOV/VF（可后置）；
- 从 RTL/头文件/驱动抽取并形成契约文档：
  - PCI Vendor/Device ID、Class Code、BAR 类型/大小/地址；
  - BAR 内 CSR 映射、reset 默认值、RO/RW/W1C 行为；
  - TX/RX queue 寄存器、descriptor ring 内存布局、owner/pending 位、doorbell 语义；
  - MSI-X table/PBA、每个队列/事件对应 vector；
  - MAC/PHY 状态、link up/down、统计计数器；
  - flow/RSS/VLAN/checksum 配置寄存器；
  - 驱动 probe/reset/queue setup/teardown 时序要求。

#### 1.2 主机可见接口

- PCIe function：
  - 配置空间、一个或多个 BAR、64-bit BAR 支持；
  - ECAM/MMIO 映射、BAR 路由；
  - MSI-X capability/table/PBA、MSI-X mask/replay、INTx fallback；
  - 按 Corundum 驱动要求支持 reset/FLR 等。
- CSR/寄存器层：
  - 实现 Corundum CSR register file：reset、RO/RW/W1C、MAC 统计、队列控制、flow table 等；
  - 建议按寄存器表/生成脚本生成 Rust 地址与字段定义，避免手写散落常量。
- 队列与 DMA：
  - TX/RX descriptor ring 读取、payload DMA、completion/writeback；
  - 经现有 `DmaPort` / `GuestMem` 访问主机内存，支持 IOMMU/TranslationDomain/security world，不直接绕过 MemBus；
  - 队列满/空、doorbell、reset、并发保护、字节序/对齐、错误描述符处理。
- 中断：
  - MSI-X per-queue/event、mask/PBA、pending replay；
  - INTx fallback；
  - 接到通用 `MsiSender` 和平台中断路由。
- 网络数据面：
  - 抽象通用 Ethernet port 接口：link state、frame TX/RX、stats；
  - 后端可选 loopback、虚拟 link、TAP/socket/slirp；
  - 按阶段实现 MAC 地址过滤、VLAN、checksum offload、RSS、flow steering 等；
  - 现有 virtio-net backend 可复用网络后端思路，但 Corundum 寄存器/队列协议不同，不直接复用 virtio 协议层。

#### 1.3 模拟器组件结构

- 新增正式 ComponentClass（例如 `rhetsim-net-corundum-pci`，放在 `components/net/`）；
- 复用 `foundation/rhetsim-pci` 的 `PciHost`/`PciFunction`、ECAM、BAR、MSI-X 机制；
- 参考现有 `rhetsim-virtio` PCI 实现和 `rhetsim-accel-dpu` endpoint 的接入方式；
- 配置 schema 至少包含：BDF、BAR 基址、MAC 地址、port/queue 数量、队列深度、网络后端、功能开关、fidelity 等；
- 组件元数据遵循 Component Kit：
  - `ComponentClass`：caps、roles、config schema、factory；
  - `ModelDesc`/`ModelEvidence`（功能模型与性能模型分开标注）；
  - 在 `rhetsim-builtin` 注册；
  - 满足 component/layer/arch-contract 静态门禁，不出现平台层专有分支。

#### 1.4 平台、驱动与测试

- 平台 manifest 中挂载 PCIe 根桥 + ECAM/MMIO 窗口 + Corundum PCI function；
- 平台描述（ACPI MCFG/DSDT 或 DTB）提供 PCIe 与中断信息；
- Guest Linux 集成：
  - 以真实 Corundum Linux 驱动 + 对应内核配置为最终验收；
  - 早期 bring-up 可使用最小测试内核模块/用户态驱动验证 CSR、队列、DMA、MSI-X，再迁移到真实驱动；
  - 准备带驱动/测试工具的 initramfs 或发行版镜像；
  - 启动检查：`lspci -vvv`、驱动 probe、`ip link` 网卡出现、TX/RX、ping/抓包/回环。
- 单元测试：
  - CSR reset/读写/W1C/非法访问；
  - TX/RX descriptor 解析与写回；
  - DMA 经 DmaPort/IOMMU 翻译及越权/越界拒绝；
  - checksum/VLAN/RSS/flow 配置；
  - MSI-X mask/PBA/vector、INTx；
  - link 状态、统计计数器、队列满/空/错误描述符。
- 集成测试：
  - PCI 枚举、真实 Corundum 驱动绑定、队列创建；
  - loopback/双端口/外部网络后端收发；
  - reset/FLR、重复 probe、队列并发/背压；
  - 多队列/多 port（启用相应功能时）。

### 2. 第二阶段：Sapphire DPU

#### 2.1 定位

Sapphire DPU 是新的独立 DPU 产品线，不重新实现网卡，而是以第一阶段
Corundum NIC 作为主机接口与网络数据面基础，增加 DPU 控制面、处理流水线
和内部计算/存储资源，形成 SmartNIC/DPU 复合设备；架构上复用现有
`rhetsim-accel-dpu` 的 Composite/子域/SR-IOV/IOMMU/FLR/mailbox 体系，
不替代旧模型。

#### 2.2 DPU 组成

```text
                  Host (Linux/VM)
                       │ PCIe (PF/VF, MSI-X, DMA, virtio)
                       ▼
┌──────────────────────────────────────────────┐
│           Sapphire DPU (Composite)           │
│                                              │
│  ┌────────────────────────────────────────┐  │
│  │  Corundum NIC 主机接口与数据面          │  │
│  │  PCIe/BAR/CSR/DMA/队列/MSI-X/包引擎     │  │
│  └────────────────────────────────────────┘  │
│          │                     │             │
│  ┌───────▼────────┐   ┌────────▼──────────┐  │
│  │ 网络/包处理流水线│   │ 控制面/嵌入式 CPU │  │
│  │ ACL/流表/隧道/   │   │ RISC-V 子域/固件  │  │
│  │ 加解密/压缩/QoS │   │ 转发表/VF/遥测    │  │
│  └───────┬────────┘   └────────┬──────────┘  │
│          ▼                     ▼             │
│  以太网端口/虚拟端口      本地内存/SRAM/定时器 │
│  ┌────────────────────────────────────────┐  │
│  │ virtio-net / virtio-blk 功能与后端      │  │
│  └────────────────────────────────────────┘  │
└──────────────────────────────────────────────┘
```

具体包括：

1. **主机与虚拟化接口**
   - 复用 Corundum NIC 的 PCIe/NIC 能力；
   - 增加 PF/VF、SR-IOV、管理函数（admin queue/mailbox）、FLR/复位、IOMMU/DMA 隔离；
   - 提供 virtio-net 和 virtio-blk 功能（复用现有 `rhetsim-virtio-net`、
     `rhetsim-virtio-blk` 和 PCIe/virtio-pci 基础设施）；
   - 复用 RhetSim 现有 `rhetsim-pci`、SR-IOV、IOMMU、MSI-X remap、FLR 等基础设施。
2. **内部处理/计算子系统**
   - 嵌入式控制面 CPU：沿用现有 `rhetsim-accel-dpu` 的 RISC-V 子域模式，
     运行 DPU 固件/控制面；
   - 本地 SRAM/DRAM、定时器/中断、DMA/队列；
   - 可编程/可配置包处理与 offload 流水线，首版包含：ACL/流表、
     隧道、加密/压缩、QoS、简单转发和内部处理模块；
   - DPU 固件/控制软件：端口状态、转发表、VF 配置、统计/遥测、异常处理。
3. **系统与组合建模**
   - Sapphire DPU 作为 composite ComponentClass / 复合 PCIe endpoint，
     内部可包含 Corundum NIC 单元和 DPU 子域；
   - 复用现有复合设备、子域、BootSequencer、DmaPort/IOMMU、SR-IOV/FLR、
     mailbox、DmaPortGuestMem 机制；
   - 通过通用 manifest 接入平台（x86 KVM、RISC-V、ARM/M6g.metal 等），
     不引入平台层专门分支；
   - 功能模型先跑通，性能/timing 模型作为后续独立 fidelity 层。

#### 2.3 Sapphire DPU 功能与验证

- 主机侧：PCIe 枚举到 PF/VF、管理函数与 VF mailbox、MSI-X/DMA、FLR/复位；
- 主机侧 virtio：virtio-net 和 virtio-blk 功能可用（具体是 host-visible
  function 还是 DPU 内部设备在实现前细化）；
- DPU 内部：RISC-V 控制面 CPU/固件启动、本地内存/定时器/中断、管理队列；
- 数据面：主机经 PF/VF 与 DPU/网络端口收发包；ACL/流表、隧道、
  加密/压缩、QoS、简单转发行为正确；
- 管理/遥测：计数器、状态查询、配置下发、reset；
- 回归：接入现有平台启动不破坏其他设备；静态门禁和 workspace 测试通过。

## 二、总体方案

### 1. 两阶段依赖关系

```text
阶段一：Corundum NIC
  PCIe/CSR/队列/DMA/MSI-X/MAC/网络后端/真实 Linux 驱动路径
        │  复用 NIC 主机接口、队列/DMA、包收发与驱动契约
        ▼
阶段二：Sapphire DPU
  NIC 数据面 + RISC-V 控制面/固件 + ACL/流表/隧道/加解密/压缩/QoS
  + SR-IOV VF + 遥测 + virtio-net/virtio-blk + Composite/子域集成
```

原则：

- 第一阶段 NIC 保持独立、可单测、可单独接入平台；
- Sapphire DPU 通过组合/复用 NIC 组件实现，不在 DPU 内部复制一套 NIC 逻辑；
- 寄存器/队列/驱动契约在阶段一固化，阶段二只扩展 DPU 层接口；
- 功能模型与性能模型分离，遵循 RhetSim ModelDesc/fidelity 体系。

### 2. 模拟器落地位置

- `components/net/rhetsim-net-corundum-pci`（或对应命名）：
  - PCIe function、CSR、队列/DMA、MSI-X、MAC/网络后端；
- `components/net/` 或公共网络抽象：
  - 通用 Ethernet port/backend 接口；
- Sapphire DPU 组件（阶段二）：
  - 复用 `components/accel/rhetsim-accel-dpu` 的 Composite/子域/PCIe endpoint
    经验与 RISC-V 子域模式；
  - 新增独立 DPU ComponentClass（如 `rhetsim-dpu-sapphire`），把 Corundum
    NIC 作为内部单元/功能，并集成 virtio-net/virtio-blk 能力；
- 平台侧：
  - 参考平台 manifest 中配置 PCIe 根桥、ECAM/MMIO、中断、IOMMU/DMA 与设备；
  - 不写平台层设备特判，走 Catalog/Manifest/ComponentClass 通用路径。

### 3. 测试层次

- 单元测试：寄存器/队列/DMA/中断/offload/配置解析；
- 组件集成测试：PCIe 枚举 + 真实驱动 probe + loopback 收发包；
- 平台启动测试：guest Linux 启动后识别 NIC/Sapphire DPU；
- 负向/错误路径：非法 CSR、错误描述符、DMA fault/IOMMU 拒绝、队列满、reset/FLR；
- 性能/证据（若做 perf 模型）：吞吐/延迟/队列深度/丢包统计、确定性报告、交叉校验。

## 三、开发计划

按阶段分批推进，每批独立验证和提交：

### 阶段 0：调研与契约冻结
- 选定 Corundum 版本/参考设计/功能集和 guest 平台；
- 阅读 RTL 寄存器/队列定义和 Linux 驱动；
- 输出 CSR、队列、DMA、中断、PCIe、驱动 probe 流程契约文档；
- 核对现有 `rhetsim-pci` 能力缺口（多 BAR、64-bit prefetchable BAR、MSI-X PBA、FLR 等）。

### 阶段 1：最小 PCIe + CSR 设备
- 新增组件骨架、PCI 配置空间、BAR、CSR 寄存器；
- 能被 `lspci` 和最小测试驱动 probe/read/write；
- 单元测试 + 组件/架构门禁。

### 阶段 2：队列/DMA/中断/链路最小闭环
- 单 TX/RX 队列、descriptor DMA、MSI-X/INTx、MAC loopback/网络后端；
- 用测试驱动或真实 Corundum 驱动完成发包/收包；
- 验证 Linux 到 NIC 再到网络后端的闭环。

### 阶段 3：功能扩展与平台集成
- 多队列/多 port、checksum offload、RSS、VLAN、flow steering、timestamp/PTP（按需）；
- 目标平台（如 x86 KVM、RISC-V、ARM/M6g.metal）PCIe/ACPI 或 DTB 接入；
- 真实 Corundum Linux 驱动 + 发行版镜像启动验证；
- 按需接入 IOMMU/SR-IOV。

### 阶段 4：性能模型与收口
- 可选 analytical/timing 模型（队列深度/延迟/带宽/丢包统计）；
- benchmark、cross-model 校验（若适用）；
- 文档、测试、evidence、回归和 pin。

### 阶段 5：Sapphire DPU 设计落地
- 明确 Sapphire DPU 内部拓扑/控制面 RISC-V 子域/处理流水线与首版功能；
- Composite/子域集成 Corundum NIC，增加 PF/VF/管理队列/mailbox/FLR/SR-IOV；
- RISC-V 控制面 CPU/DPU 固件启动与本地内存/定时器/中断；
- 首版功能：ACL/流表、隧道、加密/压缩、QoS、遥测、简单转发/内部处理模块；
- 集成 virtio-net 和 virtio-blk；
- 平台实例启动、主机驱动/VF 场景、功能和回归验收收口。

## 四、验收标准

### Corundum NIC
- 选定 Corundum 版本/契约文档完整；
- 真实 Corundum Linux 驱动 probe 通过；
- `lspci`/驱动探测通过，CSR/队列/DMA/MSI-X/链路行为正确；
- 单元测试覆盖寄存器/队列/DMA/中断/offload；
- 主机到 NIC 再到网络后端（loopback/TAP/虚拟 link）的发包/收包闭环通过；
- 接入至少一个平台启动用例，且不破坏现有平台回归；
- 静态门禁、workspace 测试通过。

### Sapphire DPU
- 复用 Corundum NIC 数据面，不重复实现 NIC；
- 主机可见 PF/VF、管理函数与 VF mailbox、MSI-X/DMA、FLR/复位正确；
- RISC-V 控制面 CPU/DPU 固件启动，本地内存/定时器/中断/管理队列可用；
- SR-IOV VF、ACL/流表、隧道、加密/压缩、QoS、遥测、简单转发与内部
  处理模块功能验证通过；
- virtio-net 和 virtio-blk 功能验证通过；
- 平台 manifest 通用接入，无平台层专用分支；
- 单元/集成/回归测试通过并形成文档与 evidence。

## 五、风险与待确认项

1. **Corundum 版本/板级配置差异**：寄存器/队列/驱动接口随版本变化，必须先冻结版本和契约，否则返工风险高。
2. **Corundum 驱动版本与内核兼容**：验收使用真实 Corundum Linux 驱动，需确认驱动分支、内核版本与所需 PCIe/队列/中断/内存布局；早期 bring-up 测试驱动仅作辅助。
3. **PCIe 基础设施能力**：现有 `rhetsim-pci` 是否满足多 BAR/64-bit BAR/MSI-X PBA/FLR/IOMMU 需求，需要阶段 0 核对。
4. **网络后端**：loopback 最简单；TAP/socket/slirp 和双端口虚拟 link 需确定包格式、时序和统计口径。
5. **Sapphire DPU 细化项**：
   - 隧道具体协议（VXLAN/Geneve 等）及封装/解封装格式；
   - 加密/压缩算法与卸载接口语义；
   - QoS 的队列/调度/限速模型；
   - virtio-net/virtio-blk 是 host-visible 功能还是 DPU 内部设备，及其与 DPU PCIe PF/VF 的关系；
   - 管理通道/VF mailbox/固件 ABI 与控制面 RISC-V 软件栈。
6. **性能建模口径**：功能与性能模型分离，不要把 FPGA 周期细节混入首版功能模型。
7. **软件/镜像资产**：真实 Corundum 驱动、DPU 固件、目标发行版内核模块/initramfs 的构建与缓存依赖需提前确认。
