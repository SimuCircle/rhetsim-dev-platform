---
name: decisions
description: "计划决策台账：DEC-001…DEC-011（按平台/契约 → 子项目/功能 → 发布节奏/合规重排；原 DEC-001–DEC-010 旧号映射见台账），记录状态、选项、建议与替代关系"
status: active
metadata:
  type: project
---

# 决策台账（Decision Log）

> 状态：生效中 · 2026-12-25（2026-12-25 经确认重排编号）
>
> 用于记录影响顶层规划/顶层计划/子项目计划的决策。2026-12-25 按“平台/契约在前、
> 子项目/功能在后、发布节奏与合规/品牌放最后”重排 DEC 编号；新增
> `DEC-009`（VFIO/vfio-user）插在功能最后，原发布节奏/合规顺延为 `DEC-010`/
> `DEC-011`。旧→新映射见下方；此后恢复 **编号不复用、不可变** 规则，被替代时
> 原记录保留并标注 `superseded by DEC-xxx`。
>
> 关联：[`roadmap.md`](roadmap.md)（`PLAN-REL`，决策点来源）、
> [`master-plan.md`](master-plan.md)（`PLAN-MASTER`）、
> [`plans/README.md`](README.md)（编号规则）。

## 状态取值

- `pending`：待决策（有建议/选项，未定）
- `decided`：已决策（记录日期、决策人、结论、影响）
- `superseded`：已被新决策取代（指向替代者）
- `rejected`：已否决（保留原因）

## 索引

| ID | 主题 | 状态 | 影响范围 | 历史编号 |
|---|---|---|---|---|
| `DEC-001` | 外部 IP ABI v1 边界与 ABI v2 工作流 | decided | `PLAN-MASTER` / `REL-M0` / `REL-M12` / `rhetsim:docs/architecture/component-kit-abi.md` | 旧 `DEC-007` |
| `DEC-002` | DPU Gen1 布局与 Corundum 版本/驱动 | decided | `PLAN-DPU` / `PLAN-DPU-REQ` / `PLAN-RDMA` / `REL-M2–REL-M3` / `REL-M5` / `REL-M19` | 旧 `DEC-002` / D2 |
| `DEC-003` | GPGPU ISA/执行粒度与 LLM 目标 | decided | `PLAN-GPGPU` / `PLAN-GPGPU-ISA` / `REL-M6` / `REL-M7` / `REL-M20` | 旧 `DEC-001` / D1 |
| `DEC-004` | RDMA 前端与软件路径、GPUDirect/多卡拓扑 | decided | `PLAN-RDMA` / `PLAN-DPU` / `PLAN-GPGPU` / `REL-M4` / `REL-M7` | 旧 `DEC-003` / D3 |
| `DEC-005` | ARM aarch64-virt Server 范围 | decided | `PLAN-ARM-VIRT` / `REL-M8` | 旧 `DEC-004` / D4（拆分） |
| `DEC-006` | ARM M6g.metal 完整对标 | decided | `PLAN-ARM-M6G` / `REL-M15`（v1.2.0） | 旧 `DEC-009` / D4（二次拆分） |
| `DEC-007` | RISC-V QEMU virt Server 范围 | decided | `PLAN-RV-VIRT` / `REL-M9` | 旧 `DEC-008` / D4（拆分） |
| `DEC-008` | RISC-V Spinel 自定义 Server 范围 | decided | `PLAN-RVSRV` / `REL-M16`（v1.3.0） | 旧 `DEC-010` / D4（二次拆分） |
| `DEC-009` | VFIO 与 vfio-user 范围 | decided | `PLAN-REL`（x86-kvm / `REL-M13`/`REL-M14`）/ `PLAN-MASTER` / `PLAN-GPGPU` | 新增 |
| `DEC-010` | 发布节奏与 Supported/Preview/Planned 边界 | decided | `PLAN-REL` / `PLAN-MASTER` / `REL-M*` / `v1.0.0` / `v2.0.0` | 旧 `DEC-005`（原 D5） |
| `DEC-011` | 合规与品牌（LICENSE/NOTICE、Apache-style CLA、旧名映射、BlueField 声明） | decided | `REL-M0` / `REL-M12` / `REL-M23` / 发布资产与对外文档 | 旧 `DEC-006`（原 D6） |

**旧 → 新编号映射（2026-12-25 重排）：**

| 原编号 | 新编号 | 主题 |
|---|---|---|
| `DEC-001` | `DEC-003` | GPGPU ISA/执行粒度与 LLM 目标 |
| `DEC-002` | `DEC-002` | DPU Gen1/2/3 布局与 Corundum 版本/驱动 |
| `DEC-003` | `DEC-004` | RDMA 前端与软件路径、GPUDirect/多卡拓扑 |
| `DEC-004` | `DEC-005` | ARM aarch64-virt Server 范围 |
| `DEC-005` | `DEC-010` | 发布节奏与 Supported/Preview/Planned 边界 |
| `DEC-006` | `DEC-011` | 合规与品牌 |
| `DEC-007` | `DEC-001` | 外部 IP ABI v1 边界与 ABI v2 工作流 |
| `DEC-008` | `DEC-007` | RISC-V QEMU virt Server 范围 |
| `DEC-009` | `DEC-006` | ARM M6g.metal 完整对标 |
| `DEC-010` | `DEC-008` | RISC-V Spinel 自定义 Server 范围 |
| — | `DEC-009` | VFIO 与 vfio-user 范围（新增） |

> 初次重排时原发布节奏/合规曾为 `DEC-009`/`DEC-010`；新增 `DEC-009`
> 后顺延为 `DEC-010`/`DEC-011`。后续新决策从 `DEC-012` 起递增；计划文档只引用
> `DEC-###`，不复制决策正文。历史评审/收口文档中的旧编号按上表映射。

## 记录模板

```markdown
### DEC-0NN — 主题

- **状态**：pending | decided | superseded | rejected
- **日期**：YYYY-MM-DD（决策时填写）
- **决策人**：...
- **影响**：`PLAN-...` / `REL-M...`
- **背景/问题**：...
- **选项**：A / B / C 及取舍
- **建议/结论**：...
- **替代关系**：supersedes / superseded by ...
```

## DEC-001：外部 IP ABI v1 边界与 ABI v2 工作流

- **状态**：decided
- **日期**：2026-12-22
- **决策人**：Leo Hou
- **影响**：`PLAN-MASTER`（`REL-M0` / `REL-M12` / post-v1.0）、
  `rhetsim:docs/architecture/component-kit-abi.md`、
  `rhetsim:docs/architecture/ip-model.md`、
  `rhetsim:docs/architecture/platform-model.md`
- **背景/问题**：Component Kit ABI v1 只允许外部动态 IP 提供简单设备
  （MMIO/IRQ/DMA/简单 memory），缺少 `ComponentBehavior`/`SystemDescriber`、
  `ModelDesc`/`ModelEvidence`/metrics、timer/async/生命周期与 PCIe
  endpoint/composite/executable 等能力；DPU/GPGPU/Corundum/CPU 目前只能
  作为内置 `ComponentClass`。若不明确边界，外部作者会误以为任意 IP 都能走
  ABI v1，或把 ABI v2 塞进 v1.0 关键路径。
- **选项**：
  - A. 冻结 ABI v1 外部 IP 简单设备边界；DPU/GPGPU/Corundum/CPU 首版以
    内置参考模型交付；ABI v2 作为 post-v1.0 工作流按触发条件启动。
  - B. 立即实现 ABI v2（完整外部 IP 能力）并把外部 IP 接入 v1.0 里程碑。
- **结论**：采用 A。
  - **ABI v1 外部动态 IP 范围**（`rhetsim:docs/architecture/component-kit-abi.md`）：
    - 显式 `ip.toml` manifest（ABI 1.x、class、license、平台库）；经
      `--plugin` / `--ip` / Session `ip load|unload` 注册与管理；
    - 能力仅 MMIO/IRQ/DMA/简单 memory（`ADDRESSABLE`/`IRQ_SOURCE`；
      MMIO device/IRQ source/DMA initiator/memory role）；DMA 走
      `<unit-id>.dma` boundary `DmaPort`/`TranslationDomain` 绑定，平台
      存在边界但无匹配 port 时 fail-closed；
    - fidelity 仅 `Functional`；动态描述符不携带 `ComponentBehavior`/
      `SystemDescriber`/`ModelDesc`/`ModelEvidence`/metrics，也不参与
      DT/ACPI 设备描述（realizer 跳过并告警）；非 `Functional` fidelity 在
      load 阶段拒绝；
    - 不做：CPU/executable、boundary/IOMMU/fabric、PCIe RC/endpoint/
      composite、专用 timer/async 生命周期、quiesce/shutdown/power/
      snapshot/metrics vtable 入口；
    - v1.0 首批 DPU Gen1/Gen2、Corundum NIC、Sagora GPGPU、ARM/RISC-V
      CPU 等以内置 `ComponentClass`/参考模型交付；外部 IP 可用 ABI v1
      提供简单设备（DPU 代际定义以 `DEC-002` 修订为准）。
  - **ABI v2 工作流（post-v1.0，触发式，不阻塞 v1.0/`REL-M12`）**：补齐
    `ComponentBehavior`/`SystemDescriber`（DT/ACPI 外部设备描述）、
    `ModelDesc`/`ModelEvidence`/metrics/trace、显式 `DmaPort`/IOMMU 绑定
    与翻译域交互、timer/async/tick 与 quiesce/shutdown/reset/FLR/power/
    snapshot 生命周期、必要的 PCIe endpoint/composite/executable/CPU
    扩展及更广 conformance；ABI 版本兼容策略在启动时单列决策。
  - **触发条件**（任一满足即评估启动；未触发则默认 2028-Q2 之后安排）：
    外部闭源/商业 IP 需要在发布版本以动态插件交付且需求超出 ABI v1；
    外部设计伙伴/合同要求完整外部 IP 接口；`REL-M12` 复盘确认 v1 ABI
    稳定、无阻塞缺陷且资源允许。
- **影响/落档**：`master-plan.md` 基线、`REL-M0` 契约冻结与 post-v1.0
  工作流；rhetsim ABI/IP/平台文档增补能力矩阵与 v1 边界；不改变 v1.0
  时间线或现有内置 IP 交付路径。
- **替代关系**：无

## DEC-002：DPU Gen1 布局与 Corundum 版本/驱动

- **状态**：decided
- **日期**：2026-12-25
- **决策人**：Leo Hou
- **影响**：`PLAN-DPU`、`PLAN-DPU-REQ`、`PLAN-RDMA`、`PLAN-GPGPU`
  （GPUDirect 联调）、`REL-M2–REL-M3`、`REL-M5`、`REL-M19`
- **背景/问题**：Sapphire DPU 现有 composite endpoint（func0=`RiscvSocDevice`，
  可选 func1=`virtio-blk`，SR-IOV VF virtio-net），尚无 Corundum NIC、
  host-visible virtio-net PF、管理 function、NVMe emulation、PCIe switch
  仿真与 GPUDirect RDMA。BlueField-2/3/4 的 host-visible 形态需要按代际
  冻结布局、Corundum 版本/驱动路径与能力边界；2026-12-25 修订代际映射为
  Gen1 初始基线、Gen2=BlueField-2、Gen3=BlueField-3（`REL-M19` / v1.6.0）。
- **选项**：
  - A. 仅确认基础布局 `func0 Corundum NIC PF + func1 virtio-net PF +
    func2 virtio-blk PF + 内部 RISC-V 控制域`，其余能力后置；
  - B. Gen1 采用最小 DPU 基线，Gen2 采用严格 BlueField-2 host-visible
    baseline，Gen3 采用严格 BlueField-3 host-visible baseline（`REL-M19` / v1.6.0）。
- **结论**：采用 **B**，代际映射与范围如下：
  - **代际映射**：Gen1 = Sapphire 初始最小 DPU 基线；Gen2 = BlueField-2
    严格 host-visible baseline；Gen3 = BlueField-3 严格 host-visible
    baseline（**`REL-M19` / v1.6.0**）；Gen4/后续 = BlueField-4 长期路线。Sagora
    GPGPU v1/v2 是独立项目代际，不与 DPU Gen 编号混用。
  - **Gen1（初始最小 DPU 基线）**：x86-kvm 单 host 多 function PCIe EP：
    `func0` Corundum NIC PF、`func1` virtio-net PF、`func2` virtio-blk PF
    + 内部 RISC-V 控制域；仅 static PF，standard Corundum/virtio 驱动；
    不含 PCIe switch、NVMe emulation、管理/RShim-like function、
    VF/hotplug、RDMA/GPUDirect RDMA 与 multi-host。
  - **Gen2（BlueField-2 严格 host-visible baseline，单 host）**：
    - 模拟 **PCIe switch**（upstream + downstream 端口）；**multi-host
      不纳入 Gen2，放 Gen3**；
    - **Network PF**：Corundum NIC host PF + 原生 PCIe RDMA verbs 能力
      （DEC-004；自有 Vendor/Device ID、驱动/provider，不兼容
      `mlx5`/DOCA/SNAP）；真实 Corundum Linux 驱动 probe 与收发闭环为
      最终验收；
    - **Management function**：host-visible **RShim-like 管理 function**
      （DMA controller/管理通道角色；自有 ID + 最小 host 驱动，不要求兼容
      NVIDIA `rshim`/DOCA）；
    - **仿真设备**：`virtio-net` PF/VF（modern virtio-pci、standard
      `virtio_net`，static PF + hotplug PF + SR-IOV VF + SF representor）；
      `virtio-blk` PF/VF（standard `virtio_blk`，SNAP-like 后端）；
      `NVMe emulation` PF/VF（标准 NVMe controller 类设备与 `nvme` 驱动，
      SPDK-like/内部存储后端）；`virtio-blk` 与 NVMe emulation 均支持、
      可配置启用，`virtio-nvme` 不作为 BF2 baseline 主表述；
    - **GPUDirect RDMA**：网络 PF/驱动/provider 支持 MR/MKEY、RC QP、
      RDMA READ/WRITE、CQ/事件、错误/复位；经 PCIe P2P/peer memory、
      `DmaPort`/`TranslationDomain`/IOMMU 权限边界直读/直写 Sagora
      GPGPU VRAM；Gen2 交付设备/模型/契约能力，与 Sagora 的端到端联调
      在 GPGPU 就绪后按 `REL-M4`/`REL-M5`/`REL-M7`（场景 6.3）验收；
    - **内部 RISC-V 控制域**（非 host-visible）：controller/管理服务、
      配置/队列/IRQ/reset 管理、SF representor、最小内部 e-switch/转发与
      存储后端；作为 BlueField-2 Arm 控制域的功能对应物。
  - **Gen3（BlueField-3 严格 host-visible baseline，`REL-M19` / v1.6.0）**：
    - **multi-host**（Gen2 明确裁剪，放 Gen3；含多 host PCIe root
      complex/分区/隔离/管理归属）；
    - 更大规模 PF/VF、多端口/多队列资源限制与配置校验；PCIe switch 更多
      downstream/hotplug 端口；
    - `virtio-fs` emulation；NVMe/virtio-blk/virtio-net 规模与配置扩展；
    - 完整 e-switch/representor（host PF/VF + uplink + port/app
      representor 与控制面观测/转发）；
    - 管理面/BMC/遥测/固件配置增强；RDMA/GPUDirect 多卡/拓扑扩展；
    - 仍为功能模拟器口径：不做 400GbE/PCIe Gen5/DDR5 线速、周期/性能模型；
      不宣称 NVIDIA 二进制/软件兼容；不阻塞 v1.0 / `REL-M12`。
  - **Gen4/后续（BlueField-4 长期路线）**：多域控制处理器、更大内存/
    存储、完整 virtual I/O 套件等，仅 roadmap，不进入当前发布承诺。
  - **Corundum 版本/驱动**：在 `DPU-M0` 冻结上游稳定版本、参考设计与
    板级配置，从 RTL/头文件/Linux 驱动抽取并固化 PCIe/CSR/队列/descriptor/
    DMA/MSI-X/驱动时序契约；真实 Corundum Linux 驱动为最终验收，早期最小
    测试驱动仅作辅助，兜底手动驱动须在支持矩阵中如实标注。
  - **兼容边界**：BlueField-2/3/4 仅作架构/功能参考；不使用 NVIDIA 商标/
    Vendor-Device ID/固件，不宣称 `mlx5`/DOCA/SNAP/RShim 兼容；合规与
    品牌口径按 `DEC-011` 执行；独立 `VIRTIO-RDMA` 若保留仅作后续演进/
    内部引擎选项，不替代 Gen2 的 BF2 host-visible RDMA 形态。
- **替代关系**：无

## DEC-003：GPGPU ISA/执行粒度与 LLM 目标

- **状态**：decided
- **日期**：2026-12-25
- **决策人**：Leo Hou
- **影响**：`PLAN-GPGPU`、`PLAN-GPGPU-ISA`、`REL-M6`（场景 6.1/6.2），以及
  `PLAN-RDMA`（场景 6.3 多卡）
- **背景/问题**：现有 `rhetsim-gpgpu-sagora`（2026-12-23 由 `rhetsim-gpgpu-hetero`
  重命名）是 host 侧功能/解析模型（RV64I 整数 SIMT，无 PCIe/驱动/FP/运行时），
  标量执行无法承担大模型推理。项目同时需要支持 CUDA API/运行时语义与源码级
  重新编译的软件路线，并为后续完整 GPGPU 架构预留长期演进空间。
- **选项**：
  - A. 冻结“SIMT + 向量/矩阵原语”的功能 ISA/ABI，功能执行器在 GPGPU
    组件内用 Rust 粗粒度实现；保留现有 RV64I 路径做 conformance；
  - B. 以 `rvv-gpgpu-isa-draft` 的 RVV + Xgpu 草案为起点，采用 RISC-V
    hart 阵列 + 自定义指令阵列实现 GPGPU 抽象，后续再演进到自有完整
    GPGPU ISA；
  - C. 其他自定义 ISA。
- **结论**：采用 **B**，按两代架构演进：
  - **Sagora v1**：基于 **RVV + 自定义扩展指令**，采用 RISC-V hart 阵列 +
    自定义指令阵列实现 GPGPU 抽象；`PLAN-GPGPU-ISA`（RVV + Xgpu 草案）
    作为 ISA 起点，在 `GPGPU-M0` 冻结最小 ISA/ABI/编码子集。功能执行器
    在 GPGPU 组件内实现（不得 host fallback）；保留现有 RV64I 路径做
    conformance。自定义指令/执行器需面向大模型提供粗粒度矩阵/张量原语。
  - **Sagora v2（`REL-M20` / v1.7.0 长期演进）**：自有完整 GPGPU 架构，包含
    **Sagora PTX-like 虚拟 ISA + Sagora SASS-like 原生 GPU ISA**；在架构
    分层、执行模型、指令能力、状态空间与软件栈语义上对标 NVIDIA，名称、
    指令格式、编码、ABI 与实现独立，不逐条复制 NVIDIA 指令格式/编码。
    v2 规划不阻塞 v1.0 / `REL-M6`（`REL-M20`）。
  - **CUDA 兼容边界**：API/运行时语义 1:1 对标（名称独立，必要时通过兼容
    头文件/shim 支持 CUDA 源码迁移）；支持 CUDA 源码重新编译到 Sagora
    v1/v2 后端；**不做** NVIDIA PTX/SASS 二进制兼容，也不逐条复刻 NVIDIA
    指令编码；合规与品牌按 `DEC-011` 处理。
  - **LLM 目标**：**70B 级开源大模型推理**；**多卡**（模型分片/跨卡通信，
    6.3 复用 `PLAN-DPU`/`PLAN-RDMA` 的 GPUDirect/RDMA 路径）；**短上下文、
    短输出**用于功能对齐与可复现性（不限制真实模型上下文能力）；**只做
    推理，不做训练**；输出与 CPU/参考实现对齐、无 host fallback、记录
    仿真耗时。小模型（如 0.5B–1.5B）仅作 bring-up/smoke/CI 负载，不作为
    能力上限；具体模型族、量化方式、精确上下文/输出 token 数、卡数与
    仿真耗时预算在 `GPGPU-M0` 冻结。
- **命名/兼容性决定（2026-12-23，独立于本 ISA 选项）**：已实施全量重命名
  `rhetsim-gpgpu-hetero` → `rhetsim-gpgpu-sagora`（crate、component kind、
  platform project `sagora`、实例、测试、门禁与文档），不保留兼容别名；
  影响清单见 [`projects/gpgpu.md`](projects/gpgpu.md) §9。
- **替代关系**：无

## DEC-004：RDMA 前端与软件路径

- **状态**：decided
- **日期**：2026-12-25
- **决策人**：Leo Hou
- **影响**：`PLAN-RDMA`、`PLAN-DPU`（Gen2）、`PLAN-GPGPU`（VRAM peer
  memory）、`REL-M4` / `REL-M7`（场景 6.3）
- **背景/问题**：需要让标准 `rdma-core`/`perftest` 枚举并完成 RDMA
  READ/WRITE；virtio-rdma 无主线内核驱动；GPUDirect 需访问 GPGPU VRAM。
  DEC-002 已确定 Sapphire DPU **Gen2** 采用严格 BlueField-2 host-visible
  baseline，并要求 Gen2 纳入 GPUDirect RDMA，因此 RDMA host-visible 形态需与
  网络 PF 对齐，不能仅以独立 `virtio-rdma` function 替代。
- **选项**：
  - A. `VIRTIO-RDMA` virtio-pci 前端 + 手动 GPL 内核模块 +
    `rdma-core` provider；
  - B. 原生 PCIe RDMA 网络 PF 前端 + 手动 GPL 内核模块 + `rdma-core`
    provider；
  - C. 其他用户态/内核切分。
- **结论**：采用 **B（原生 PCIe RDMA 网络 PF 前端）**：
  - **Host-visible 形态**：RDMA verbs 能力挂在 **network PF**（Corundum NIC
    PF + RDMA 引擎；自有 Vendor/Device ID、PCIe config/BAR/MSI-X/队列/
    doorbell/UAPI 与自有驱动/provider，不兼容 `mlx5`/DOCA/SNAP）；符合
    DEC-002 的 **Gen2（BlueField-2）** 严格 host-visible baseline。
  - **RDMA 能力**：RoCEv2 风格 RC QP 状态机、MR/MKEY、RDMA READ/WRITE、
    CQ/事件、错误与 reset/FLR 语义；虚拟链路支持 loopback/socket 等
    functional 后端，确定性可复现；`RDMA-M0` 冻结最小规范与测试向量。
  - **Linux 软件路径**：手动支持的 GPL 内核模块 + 用户态 `rdma-core`
    provider（libibverbs），使标准 `rdma-core`/`perftest` 可枚举并完成
    READ/WRITE；源码/构建脚本公开，支持矩阵中标记为手动支持驱动。
    `VIRTIO-RDMA` 若保留，仅作为内部引擎/后续演进选项，不作为 Gen2 的
    BF2 host-visible RDMA 前端。
  - **GPUDirect**：Sagora GPGPU VRAM 作为 peer memory，经 `DmaPort`/
    `TranslationDomain`/IOMMU 边界注册 MR；RDMA 引擎直读/直写 VRAM，无
    host memory bounce；MR 权限/越界/错误路径纳入契约与测试。Gen2 DPU
    提供 RDMA/GPUDirect 能力，与 Sagora GPGPU 的端到端 1:1 联调在
    `REL-M4`/`REL-M5`/`REL-M7`（场景 6.3）验收；Gen1 最小基线不含 RDMA/GPUDirect。
  - **多卡拓扑**：先单实例内 **2 对（2 GPGPU + 2 DPU）**，经虚拟 RoCE
    链路完成多卡通信功能验收；跨实例 socket 后补/可选。目标是 70B 级
    多卡推理的功能正确性与确定性复现，不做线速/性能签核。
  - **计划影响**：`PLAN-RDMA` 原以 `VIRTIO-RDMA` 为 host 前端的假设需改为
    原生 PCIe RDMA 网络 PF 前端；Gen2 DPU 与 `PLAN-RDMA` 的 RDMA 引擎/
    GPUDirect 契约合并推进，端到端联调仍依赖 `REL-M3` + `REL-M6`。
- **替代关系**：无

## DEC-005：ARM aarch64-virt Server 范围

- **状态**：decided
- **日期**：2026-12-25
- **决策人**：Leo Hou
- **影响**：`PLAN-ARM-VIRT`、`REL-M8`
- **背景/问题**：ARM 目前只有 ARM64 Linux DTB boot 测试；无 ARM ACPI
  describer、OVMF/fw_cfg MMIO、PSCI、GICv3、PL011 与 AlmaLinux 启动链。
  原 `PLAN-ARM-M6G` 混合了“QEMU virt 风格 ARM64 基础”和“M6g.metal /
  Graviton2 特有对齐”，2026-12-25 决定把 ARM server 拆为两步：
  Step 1 为仿照 QEMU virt 的 `aarch64-virt` 基础（`PLAN-ARM-VIRT`），
  Step 2 为 `REL-M15` / v1.2.0 的 M6g.metal 完整对标（`PLAN-ARM-M6G` / `DEC-006`）。
- **选项**：
  - A. 完整 QEMU ARM `virt` 功能规格：完整地址布局/machine options、
    GICv2/v3/v4 + ITS/LPI/GICv2M、32 virtio-mmio、PCIe root complex/
    ECAM/MMIO/PIO/highmem、CXL fixed windows/root bridges、DIMM/NVDIFF
    热插拔、SMMUv3、512 CPU/highmem、ACPI/DT、PSCI、ArmVirtQemu
    OVMF+ACPI；CPU 仅 AArch64 `cortex-a72`/`neoverse-n1`/`neoverse-n2`/`max`；
  - B. 最小 QEMU virt 启动子集（boot-only）：只做 OVMF+ACPI+fw_cfg+
    PSCI+GICv3+PL011/PL031+virtio-mmio+AlmaLinux，不做 PCIe/ITS/LPI/
    highmem/512 CPU/SMMUv3/CXL/DIMM 热插拔；
  - C. 折中：完整 QEMU virt 地址/设备子集但部分高级特性（GICv4/EL2、
    SMMUv3、CXL、DIMM 热插拔、512 CPU/highmem）后置。
- **结论**：采用 **A**，Step 1 `PLAN-ARM-VIRT` 冻结为**完整 QEMU ARM
  `virt` 功能规格**（参考 QEMU 版本在 `ARM-VIRT-S0` 冻结，建议当前 stable）
  而非最小子集：
  - **CPU/Category**：支持四种 AArch64 CPU type：`cortex-a72`、
    `neoverse-n1`（N1）、`neoverse-n2`（N2）与 `max`（RhetSim max =
    RhetSim ARM CPU 已实现/验证的全部 feature 集合，无固定 MIDR/核心语义，
    按构建/版本快照并在 S0 冻结 feature 清单/ID 寄存器行为；不承诺与
    QEMU `max` feature 完全一致，除非完成逐项审计）；`instance.toml`
    可显式选择，推荐默认 `cortex-a72`，**绝不回退 QEMU 的 32-bit
    `cortex-a15` 默认**；不纳入 `cortex-a710`/`a64fx`/`host` 等 QEMU CPU
    type；`neoverse-n1` 按 QEMU `neoverse-n1` 模型 feature 集对齐
    （Armv8.2-A、MIDR/ID 寄存器等；M6g/Graviton2 在 Step 2 复用）；
    `neoverse-n2` 按 QEMU `neoverse-n2` 模型 feature 集对齐（Armv9.0-A、
    SVE/SVE2、MTE/BTI/PAuth/RAS、48-bit PA 等，`ARM-VIRT-S0` 逐项审计
    RhetSim 实现/补齐，不虚报未实现 feature）；
  - **地址布局/设备**：完整 QEMU ARM virt 约定：flash `0x0000_0000`、
    RAM `0x4000_0000` + highmem（>255 GB）、GICv2/v3/v4 + ITS/LPI/GICv2M、
    PL011 `0x0900_0000`、PL031 `0x0901_0000`、fw_cfg `0x0902_0000`
    （size `0x18`）、GPIO `0x0903_0000`、**32 个 virtio-mmio**
    （`0x0a00_0000` 起，stride `0x200`）、platform bus `0x0c00_0000`、
    PCIe root complex + legacy/highmem ECAM/MMIO/PIO、CXL fixed memory
    windows/root bridges、hotpluggable DIMM/NVDIMM、SMMUv3、Generic
    Timer/PMU、flash/变量区、ACPI/DT、PSCI；
  - **中断/规模**：GICv2（最多 8 CPU）、GICv3（ITS/LPI，最多 512 CPU +
    highmem）、GICv4（需 virtualization/EL2，最多 317 CPU）；支持
    `gic-version`、`highmem`/`highmem-ecam`/`highmem-mmio`/`highmem-redists`/
    `compact-highmem`、`secure`/`mte`/`ras`/`virtualization` 等 QEMU virt
    machine options 语义；CPU/内存/highmem 配置随 manifest/ACPI/DT 展开；
  - **启动/固件**：EDK2 `ArmVirtQemu` 的 `QEMU_EFI.fd` + ACPI；支持
    ACPI/DT 生成，guest Linux 可走 ACPI（firmware-only DT 允许仅给 OVMF）；
    AlmaLinux 10 aarch64 经 virtio-blk（virtio-mmio/virtio-pci 按 QEMU virt
    语义均支持）；
  - **明确不做**：32-bit AArch32/`cortex-a15`、KVM/HVF `host` CPU/加速、
    QEMU 源码移植；M6g.metal/Graviton2 平台与 64 核/256 GiB 规格、NVMe/EBS、
    ENA、AWS Nitro 等 Step 2 `DEC-006`（`REL-M15` / v1.2.0）专项（`neoverse-n1`
    CPU profile 已在 Step 1 提供，Step 2 复用）。
- **拆分说明**：原 D4 先拆为 `DEC-005`（ARM）与 `DEC-007`（RISC-V
  Spinel）；ARM 再拆为 `DEC-005`（`PLAN-ARM-VIRT`，Step 1）与
  `DEC-006`（`PLAN-ARM-M6G`，Step 2 `REL-M15` / v1.2.0）。两者独立决策，Step 2
  以 Step 1 为前置。
- **替代关系**：无

## DEC-006：ARM M6g.metal 完整对标（Step 2，REL-M15 / v1.2.0）

- **状态**：decided
- **日期**：2026-12-25
- **决策人**：Leo Hou
- **影响**：`PLAN-ARM-M6G`、`REL-M15`（v1.2.0）；依赖 `PLAN-ARM-VIRT`（`DEC-005`）
- **背景/问题**：`aarch64-virt` 完成完整 QEMU ARM virt 功能规格后，需要决定
  M6g.metal 完整对标的范围。真实 AWS M6g.metal/Graviton2 与 QEMU virt
  基线的差异包括：64 个 Neoverse N1 核（无 SMT）、256 GiB 内存、NVMe/EBS
  存储、ENA 网络、AWS Nitro 固件/虚拟化语义与 M6g.metal 规格；PCIe
  root complex/ECAM/MCFG、GICv3 ITS/LPI、highmem、512 CPU 能力及
  `neoverse-n1` CPU profile 已由 Step 1 `PLAN-ARM-VIRT` 提供，Step 2 复用。
  Step 2 不阻塞 v1.0 与 `REL-M8`，定位为 `REL-M15` / v1.2.0。
- **选项**：
  - A. 功能级完整对标：复用 Step 1 的 `neoverse-n1` CPU profile 与
    PCIe/ITS/LPI/highmem/512 CPU 能力，增加 Graviton2/M6g 规格与
    `m6g-metal`/`graviton2` 平台、`M6g.metal` 实例、64 核/256 GiB
    配置与规模验证、NVMe/EBS 功能存储路径、ENA 功能网络模型与 M6g
    UEFI/ACPI/设备拓扑；明确不复制 AWS Nitro 固件/专有行为/性能/周期
    模型，并列出偏差清单。
  - B. 子集对标：只做 Neoverse N1/Graviton2 + 64 核/256 GiB + M6g 命名/
    配置，NVMe/EBS、ENA 继续后置。
  - C. 其他范围（需说明）。
- **结论**：采用 **A（功能级完整对标）**：
  - 复用 Step 1 `PLAN-ARM-VIRT` 的 `neoverse-n1` CPU profile、
    PCIe root complex/ECAM/MMIO/highmem、GICv2/v3/v4 + ITS/LPI/GICv2M、
    SMMUv3、CXL fixed windows/root bridges、DIMM/NVDIFF 热插拔、
    highmem/512 CPU 等完整 QEMU ARM virt 能力；缺口回补 Step 1；
  - 新增/对齐 M6g.metal / Graviton2 平台：machine `m6g-metal`、SoC
    `graviton2`、实例 `env/instances/M6g.metal/`；核对/补齐 Graviton2/M6g
    profile/MIDR/ID 差异；
  - 64 核/256 GiB 规格：manifest/ACPI MADT/GICR/内存布局可表达并验证；
    本机运行采用可运行小配置（如 2 hart/2 GiB），评估稀疏内存；不要求
    本机 256 GiB 满配分配；
  - NVMe/EBS 功能存储路径：标准 `nvme` 驱动、EBS-only（无本地 NVMe）
    语义、SPDK-like/内部存储后端、队列/命令/读写/错误/FLR；
  - ENA 功能网络模型：最小 ENA 设备/驱动路径（设备发现、队列/DMA/中断、
    基本收发），范围在 `ARM-S0` 冻结；不复制 AWS 专有 ENA/EBS 行为；
  - M6g UEFI/ACPI/设备拓扑：复用 Step 1 ArmVirtQemu OVMF+ACPI 与
    PCIe/ITS/LPI，扩展 M6g 设备描述/拓扑与启动路径；
  - **明确不复制**：AWS Nitro 固件/专有行为、安全启动/TPM/Enclaves、
    真实 2.5GHz/CMN-600/L2/L3/DRAM 通道、64 lanes PCIe Gen4 物理通道/线速、
    Nitro 加密/压缩加速等性能/周期模型；不使用 AWS 商标/专有固件；按
    `ARM-S0` 输出对照/偏差清单；
  - 定位 **`REL-M15` / v1.2.0**，不阻塞 v1.0 / `REL-M8` / `REL-M12`；按
    `ARM-S0`–`ARM-S6` 分批推进（S0 对照/契约 → S1 Graviton2/M6g 平台 →
    S2 设备/ACPI/DT 与 Step 1 PCIe/ITS 复用 → S3 NVMe/EBS+ENA →
    S4 启动/设备集成 → S5 验收/回归 → S6 文档/合规/收口）。
- **拆分说明**：由原 D4/`DEC-005` 的 ARM server 范围二次拆出，独立于
  `DEC-005`（Step 1 `aarch64-virt`）与 `DEC-007`（RISC-V QEMU virt）。
- **替代关系**：无

## DEC-007：RISC-V QEMU virt Server 范围

- **状态**：decided
- **日期**：2026-12-25
- **决策人**：Leo Hou
- **影响**：`PLAN-RV-VIRT`、`REL-M9`
- **背景/问题**：RISC-V 目前只有 `riscv-virt` 2-hart；PLIC/CLINT/Sstc
  可用；AIA 未实现（CSR trap）；无 H 扩展/EL2/EL3、SMMU、`spinel` 多域
  平台/实例；`riscv-virt` 的 virtio-pci 路径未接通（当前用 virtio-mmio）。
  参考 ARM server 的两步拆分，决定把 RISC-V server 拆为：
  Step 1 完整 QEMU RISC-V `virt` 功能平台（`PLAN-RV-VIRT`），Step 2
  自定义 Spinel server（`PLAN-RVSRV` / `DEC-008`，`REL-M16` / v1.3.0）。
- **选项**：
  - A. 完整 QEMU RISC-V `virt` 功能平台：CPU/内存/中断/AIA/PCIe/ACPI/DT
    等按 QEMU RISC-V `virt` 规格实现（详见结论）；
  - B. 最小 `riscv-virt` 子集：仅 PLIC/CLINT/virtio-mmio/OpenSBI/Linux，
    不做 AIA/PCIe/ACPI/512 CPU 等；
  - C. 折中：完整 QEMU virt 地址/设备基础，但 AIA/PCIe/ACPI 等部分后置。
- **结论**：采用 **A**，Step 1 `PLAN-RV-VIRT` 冻结为**完整 QEMU RISC-V
  `virt` 功能规格**（参考 QEMU 版本在 `RV-VIRT-S0` 冻结）：
  - **CPU**：支持最多 **512 个 RV32GC/RV64GC CPU**、最多 **4 sockets**；
    CPU type 采用 `rv64`（RV64GC，默认）、`rv32`（RV32GC，QEMU virt
    32-bit 形态，具体扩展/验收在 S0 冻结）与 `max`（RhetSim max =
    RhetSim RISC-V CPU 已实现/验证的全部扩展集合，按构建/版本快照，S0
    冻结 feature 清单/ID 行为；不承诺与 QEMU `max` 完全一致）；不纳入
    KVM/HVF `host`/加速；具体扩展按 CPU type 配置，不虚报未实现 feature；
  - **地址布局/设备（QEMU RISC-V virt 约定）**：debug `0x0`、MROM
    `0x1000`、SiFive Test `0x100000`、Goldfish RTC `0x101000`、CLINT
    `0x0200_0000`、ACLINT SSWI `0x02F0_0000`、PCIe PIO `0x0300_0000`、
    SYS IOMMU `0x0301_0000`、platform bus `0x0400_0000`、PLIC/APLIC_M
    `0x0C00_0000`、APLIC_S `0x0D00_0000`、NS16550 UART `0x1000_0000`、
    **8 个 virtio-mmio** `0x1000_1000` 起、fw_cfg `0x1010_0000`
    （size `0x18`）、flash（CFI NOR，2 banks）`0x2000_0000`、IMSIC M/S
    `0x2400_0000`/`0x2800_0000`、PCIe ECAM `0x3000_0000`（256 MB）、
    PCIe MMIO `0x4000_0000`（1 GB）+ RV64 high PCIe MMIO（16 GB）/RV32
    `0x3_0000_0000`（4 GB）、DRAM `0x8000_0000` 起；
  - **中断/AIA**：CLINT 或 ACLINT（`aclint=on|off`）、PLIC、
    `aia=none|aplic|aplic-imsic`、`aia-guests`（最多 7 IMSIC guest）、
    APLIC wired/MSI 与 IMSIC MSI 路由；默认 `aia=none`（PLIC）；
  - **设备/能力**：通用 PCIe host bridge/ECAM/PIO/MMIO/high MMIO、
    fw_cfg、CFI NOR flash 2 banks、NS16550 UART、Goldfish RTC、SiFive
    Test、platform bus、1–2 UART、可选 `riscv-iommu-sys`（`iommu-sys=
    on|off`，默认 off）、默认 CPU hypervisor 扩展（H）、`acpi=on|off|auto`
    （默认 on，生成 ACPI tables 到 `etc/acpi/rsdp`/`etc/acpi/tables`）与
    DTB 生成、qemu `virt` machine options 语义；
  - **启动**：OpenSBI + Linux SMP（通过 DT 或 ACPI）→ userspace/workload；
    现有 `riscv-virt` 实例升级/扩展为完整 QEMU RISC-V virt 形态；
  - **开放合规参照**：以 RISC-V Server Platform Specification 1.0 为规范
    参照，`RV-VIRT-S0` 输出 QEMU RISC-V virt 与 Server Platform 1.0 的
    差距清单（Step 1 不宣称完整 Server Platform 1.0 合规，差距在 Step 2
    `PLAN-RVSRV` 审计/补齐）；
  - **明确不做**：自定义 Spinel 多域/server 拓扑、Spinel 平台/实例、
    Spinel 专属设备与 SMMU/NUMA/server 级虚拟化（Step 2 `PLAN-RVSRV` /
    `DEC-008`，`REL-M16` / v1.3.0）；KVM/HVF `host` CPU/加速；QEMU 源码移植。
- **拆分说明**：原 D4（`DEC-005`）拆分而来，独立于 ARM server；RISC-V
  再拆为 `DEC-007`（`PLAN-RV-VIRT`，Step 1）与 `DEC-008`（`PLAN-RVSRV`，
  Step 2 `REL-M16` / v1.3.0）。
- **替代关系**：无

## DEC-008：RISC-V Spinel 自定义 Server 范围（Step 2，REL-M16 / v1.3.0）

- **状态**：decided
- **日期**：2026-12-25
- **决策人**：Leo Hou
- **影响**：`PLAN-RVSRV`、`REL-M16`（v1.3.0）；依赖 `PLAN-RV-VIRT`（`DEC-007`）
- **背景/问题**：Step 1 完整 QEMU RISC-V `virt` 完成后，需要决定自定义
  RISC-V server（Spinel）的范围：多域/多 socket 拓扑、域隔离、互联边界、
  启动排序与 Spinel 专属设备/执行语义；Step 1 已提供 PLIC/AIA/IMSIC、
  PCIe/ECAM/MMIO、ACPI/DT、OpenSBI、最大 512 CPU/4 sockets 等能力，Step 2
  复用。开放服务器基线参考 **RISC-V Server Platform Specification 1.0**
  （RVA23S64、AIA/IMSIC、IOMMU+RIMT、PCIe RC、RAS/RERI、UEFI+ACPI BRS-I、
  Secure Boot/TPM 2.0、可管理性等；Step 1 QEMU virt 未自动完全合规，需 S0
  审计差距）。定位 `REL-M16` / v1.3.0，不阻塞 v1.0 / `REL-M9`。
- **选项**：
  - A. 自定义 Spinel server + 开放合规基线：在 `PLAN-RV-VIRT` 上增加多
    domain/socket 参考拓扑（建议 2 domain/socket × 4 hart，`RVSRV-S0`
    冻结）、每域 CLINT/PLIC/AIA/时钟、域间内存窗口/互联边界（Reuse
    Domain/ExecutionScope/Boundary、ChannelBoundary）、多域 BootSequencer/
    OpenSBI/Linux SMP、Spinel 平台/实例、Deterministic/FreeRunning 执行
    语义与 evidence；复用 Step 1 AIA/IMSIC/PCIe/ACPI/DT/SYS IOMMU；对照
    **RISC-V Server Platform Specification 1.0** 审计/补齐合规项（含
    RVA23S64、AIA/IMSIC ≥5 VS-mode files、IOMMU/RIMT、PCIe 6.0 RC/ACS/
    AER/DPC、RAS/RERI、BRS-I UEFI+ACPI、Secure Boot/TPM 2.0、可管理性），
    偏差如实列明；SMMU/NUMA 深化/server 级虚拟化后置/按需。
  - B. 最小 Spinel 多域基线：只做多域拓扑/启动/隔离，不做 Step 1 之外的
    server 专属设备/PCIe/AIA 扩展，也不做 Server Platform 1.0 完整合规。
  - C. 其他自定义 server 范围（需说明）。
- **结论**：采用 **A（自定义 Spinel server + 开放合规基线）**：
  - 以 `PLAN-RV-VIRT`（完整 QEMU RISC-V virt）为功能底座，Step 2 复用
    CPU `rv64`/`max`、AIA APLIC/IMSIC、PLIC、CLINT/ACLINT、PCIe/ECAM/MMIO/
    high MMIO、ACPI/DT、OpenSBI、可选 SYS IOMMU 等，缺口回补
    `PLAN-RV-VIRT`；
  - 参考平台 `spinel` + 实例 `env/instances/spinel/`；多 domain/socket
    参考拓扑基线 **2 domain/socket × 4 hart**（精确拓扑/内存映射在
    `RVSRV-S0` 冻结）；
  - 每域 CLINT/PLIC/AIA/时钟；域间内存窗口与互联边界复用 Domain/
    ExecutionScope/Boundary、ChannelBoundary；支持域隔离/跨域通道语义；
  - 多域 BootSequencer：OpenSBI（+ U-Boot 可选）→ Linux SMP 各域启动 →
    userspace/workload；执行语义支持 **Deterministic / FreeRunning** 并
    产出 evidence/checker；
  - 描述方式：DT 为主、ACPI 复用 Step 1；多域 ACPI 细节在 `RVSRV-S0`
    冻结；
  - Spinel 专属设备/拓扑/管理/telemetry/配置在 `RVSRV-S0` 以最小可用集
    冻结并纳入验收；不重复实现 QEMU virt 通用能力；
  - **RISC-V Server Platform Specification 1.0 开放合规基线**：
    `RVSRV-S0` 输出 Step 1/Spinel 与规范的差距矩阵，按项审计/补齐
    RVA23S64、AIA/IMSIC（含 ≥5 VS-mode files）、RISC-V IOMMU + RIMT、
    PCIe 6.0 RC/ACS/AER/DPC、RAS/RERI、UEFI+ACPI BRS-I、Secure Boot/
    TPM 2.0、可管理性等；未补齐项在支持矩阵中如实声明偏差；
  - SMMU 深化、NUMA 深化、server 级虚拟化后置/按需；
  - 定位 **`REL-M16` / v1.3.0**，不阻塞 v1.0 / `REL-M9`；按 `RVSRV-S0`–`RVSRV-S5`
    分批推进。
- **拆分说明**：由原 D4/`DEC-007` 的 RISC-V server 范围二次拆出，与
  `DEC-007`（Step 1 QEMU RISC-V virt）独立，Step 2 以 Step 1 为前置。
- **替代关系**：无

## DEC-009：VFIO 与 vfio-user 范围

- **状态**：decided
- **日期**：2026-12-25
- **决策人**：Leo Hou
- **影响**：`PLAN-REL`（场景 1 x86-kvm / `REL-M13` v1.1.0 / `REL-M14` v1.1.1）、
  `PLAN-MASTER`、`PLAN-GPGPU`（vfio-user GPGPU 设备）
- **背景/问题**：post-v1.0 需要在 x86-kvm 场景支持 VFIO 真实设备直通和 vfio-user
  用户态设备协议；当前规划文档未覆盖，历史 memory 仅把 vfio-user 列为 P2
  客户触发项。需冻结范围与支持等级。
- **结论**：纳入 post-v1.0 / v1.1.x 范围，按 `Supported` 级要求交付：
  - **VFIO**：仅要求 **x86-kvm 宿主/guest**；真实 PCI/PCIe 设备直通给 guest，
    覆盖 IOMMU/DMA 映射、MSI-X/INTx、FLR/reset、设备生命周期与直通/模拟设备
    共存；
  - **vfio-user**：仅先落在 **x86-kvm**；设备范围先实现 **一版 GPGPU**（把
    Sagora GPGPU 作为 vfio-user 设备接入 guest），本阶段不要求扩展到其他设备
    类型；
  - **支持级别**：两项均要求 `Supported`，必须有完整 exit criteria、公开资产、
    CI/evidence（无 skip-as-pass）；
  - 具体 exit criteria 与支持矩阵在对应 release hardening 及 `x86-kvm` /
    `REL-M13`、`REL-M14` 验收中冻结。
- **替代关系**：无

## DEC-010：发布节奏与支持等级边界

- **状态**：decided
- **日期**：2026-12-25
- **决策人**：Leo Hou
- **影响**：`PLAN-REL`、`PLAN-MASTER`、`REL-M*`（含 `v1.0.0`、`v2.0.0`）
- **背景/问题**：确定发布节奏、版本号规则、v1.0 发布门槛与
  `Supported / Preview / Planned` 支持等级边界。
- **结论**：采用 **严格 v1.0**，版本号采用三位 SemVer（`v0.x.x` →
  `v1.0.0` → `v1.x.x` → `v2.0.0`）：
  - `v1.0.0`（`REL-M12`）发布前，6 个发布场景（场景 1–6，其中场景 6 含
    6.1 / 6.2 / 6.3）必须全部达到 `Supported`，且全部 exit criteria 达成；
    任一场景未达 `Supported`，不得发布 `v1.0.0`；
  - `v2.0.0`（`REL-M23`）为 v2.0 规划收口发布；具体范围按 v2.0 规划；
  - 中间里程碑/版本（含 `v0.x.x`、`v1.x.x`）可用于早预览、组件验收、
    hero 验证和 v2.0 规划推进，但 `v1.0.0` 前不得将未达 exit criteria 的
    场景标为 `Supported`；
  - `Supported`：达到 exit criteria + 公开可复现资产/脚本 + CI/evidence
    （无 skip-as-pass）+ 手动支持驱动透明清单 + 已知限制；
  - `Preview`：功能路径存在，但有明确范围/规模/资产限制，限制写入支持矩阵；
  - `Planned`：仅规格/计划，未实现或不在当前版本；
  - 未达 exit criteria 不得标 `Supported`；发布前必须给出完整支持矩阵和
    公开证据。
- **替代关系**：无

## DEC-011：合规与品牌

- **状态**：decided
- **日期**：2026-12-25
- **决策人**：Leo Hou
- **影响**：`REL-M0`、`REL-M12`、`REL-M23`、发布资产与对外文档
- **背景/问题**：LICENSE/NOTICE、贡献协议、旧品牌名映射、BlueField 对标的
  商标/兼容边界待确认。
- **结论**：
  - **LICENSE / NOTICE**：项目采用 Apache-2.0；维护 `NOTICE`、第三方依赖
    许可清单/SBOM、资产来源与 hash（OVMF、AlmaLinux、K230 SDK、模型权重
    等）；发布包随附 `LICENSE`/`NOTICE`。
  - **贡献协议**：采用 **Apache-style CLA**（个人/公司）；外部贡献需签署
    CLA；保留 `Signed-off-by` 作为提交溯源。
  - **旧品牌映射**：`OmniSim` → `RhetSim`；`OmniSOC` / `HetWorld` /
    `SimWorld` → `SimuCircle`；`HetSoc` → `HetArch`；`LinkBay` →
    `vFabricHub`；`SageroAI` → `SagoraAI`；`HetVP` / `HetSim` /
    `HeteroVP` 为早期商业/产品文档名，不作为现行仓库/产品名；
    `OmniRTL` / `LeoLinuxOS` / `LeoVirt` / `SageroCA` 为 simuverse 早期
    规划名，尚未按现行名落地。新公开文档与发布物统一使用现行名，历史文档
    保留映射。
  - **BlueField 边界**：BlueField-2/3/4 仅作架构参考与能力对标；对外产品名
    使用 **Sapphire DPU Gen1/Gen2/Gen3**；不使用 NVIDIA 商标/Logo/固件；
    不复制 DOCA/SNAP/mlx5/RShim 实现，不宣称兼容；公开文档声明非 NVIDIA
    官方产品/不兼容。
  - **NOTICE-AI-DRAFT**：临时纳入 `DEC-011` 范围，作为法律审阅草案随合规
    模板维护；在法务定稿前不生效、不替代 `LICENSE`；后续调整由法务/新决策
    处理。
- **替代关系**：无
