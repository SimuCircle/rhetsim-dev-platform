---
name: release-roadmap
plan_id: PLAN-REL
description: "功能模拟器顶层发布规划：6 个发布场景、版本列车 v0.1→v1.0、REL-M0–REL-M8 高层里程碑与边界；详细执行见 master-plan"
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
> [`decisions.md`](decisions.md)（`DEC-001`–`DEC-006` pending；`DEC-007` decided）。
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
- 主流开源软件栈直接跑（Linux/固件/virtio/`rdma-core`/开源小模型），
  个别必要驱动以手动支持清单化；
- 每个支持场景有公开资产（或获取方式+hash）、一条命令可复现脚本、CI
  证据与已知限制。

**场景编号以此为准：6 个发布场景（1–6）；场景 6 含 6.1 / 6.2 / 6.3 三个
阶段，6.3 不是独立场景 7。**

## 2. 发布场景（权威编号）

| 场景 | 名称 | 宏观范围 | 主责计划/项目 | 对应里程碑 |
|---|---|---|---|---|
| 1 | **x86-kvm** | x86 KVM 宿主、OVMF/ACPI、virtio-pci/virtio-iommu、Linux/BusyBox | 公共底座 + 发布工程 | 发布硬化 `REL-M8` |
| 2 | **RISC-V 嵌入式 AI（K230）** | C908 双核、Linux + RT-Smart、KPU/AI2D、最小 AI/媒体负载 | 公共底座 + 发布工程 | 资产公开化 `REL-M1` / `REL-M8` |
| 3 | **RISC-V server（Spinel）** | 多域/多核参考平台、Linux SMP 到 userspace | [`PLAN-RVSRV`](projects/riscv-server.md) | `REL-M7` |
| 4 | **ARM server（M6g.metal）** | Neoverse N1、OVMF + ACPI、PSCI、AlmaLinux 10 aarch64 | [`PLAN-ARM-M6G`](projects/arm-m6g.md) | `REL-M6` |
| 5 | **x86-kvm + Sapphire DPU** | **Gen1**：Corundum NIC PF + virtio-net PF + virtio-blk PF + 内部 RISC-V 控制域；**Gen2 2a**：VIRTIO-RDMA/virtio-nvme + GPUDirect；**2b**：VF/PCIe switch/热插拔/RShim（后置 Preview） | [`PLAN-DPU`](projects/dpu.md) + [`PLAN-DPU-REQ`](projects/dpu-requirements.md) | Gen1 `REL-M2–REL-M3`；2a `REL-M5` |
| 6 | **x86-kvm + Sagora GPGPU** | **6.1** 单卡 PCIe EP 功能闭环；**6.2** 驱动/运行时/编译器 + 开源小模型端到端；**6.3** GPUDirect RDMA + 多卡（GPGPU + DPU） | [`PLAN-GPGPU`](projects/gpgpu.md) + [`PLAN-RDMA`](projects/rdma.md) | 6.1/6.2 `REL-M4`；6.3 `REL-M5` |

## 3. 版本列车与高层里程碑

| 里程碑 | 版本/主题 | 目标时间窗（示意） | 出口主题 |
|---|---|---|---|
| `REL-M0` | 收口、契约冻结与发布地基 | 2027-01 | 契约/决策 `DEC-001`–`DEC-006` 落档（`DEC-007` 已决策）；P7 收口（P3/P4 已收口）；公开 CI/资产骨架 |
| `REL-M1` | **v0.1 开发者预览** | 2027-02 | RISC-V virt + K230 + x86-kvm 黄金路径可按文档一条命令复现 |
| `REL-M2` | Corundum NIC 独立组件 | 2027-Q1/Q2 | 独立 NIC 组件 + 真实驱动 probe/收发闭环 |
| `REL-M3` | **v0.5 DPU Gen1 Hero** | 2027-05 | 三 function（Corundum + virtio-net + virtio-blk）标准驱动与数据面闭环 |
| `REL-M4` | **v0.8 GPGPU Sagora** | 2027-09/10 | Sagora GPGPU 6.1/6.2：PCIe EP + 驱动/运行时/编译器 + 开源小模型端到端 |
| `REL-M5` | **v0.9 RDMA + 多卡** | 2027-12/2028-01 | VIRTIO-RDMA + GPUDirect RDMA + 多卡（场景 6.3；DPU Gen2 2a） |
| `REL-M6` | ARM server（M6g.metal） | 2028-03 | OVMF+ACPI+Neoverse N1+AlmaLinux 10 aarch64 到 userspace |
| `REL-M7` | RISC-V server（Spinel） | 2028-03 | 最小多域基线 + Linux SMP 到 userspace |
| `REL-M8` | **v1.0 全场景发布** | 2028-Q2 | 发布硬化：支持矩阵、公开资产、合规审计、外部可复现 |

> 时间窗为示意，估算基准为 **1 名主程 + AI 协作**；关键路径、工作量与并行
> 假设见 [`master-plan.md`](master-plan.md) §4。

## 4. 范围边界与非目标

- **GPGPU 分阶段（都属于场景 6）**：6.1 单卡 EP 功能闭环；6.2 完整软件栈 +
  LLM + GPUDirect 显存导出；6.3 GPUDirect RDMA + 多卡（GPGPU + DPU）。
- **DPU Gen2 拆分**：2a（发布必需）= VIRTIO-RDMA/virtio-nvme + GPUDirect +
  最小 RoCE 数据面；2b（Preview/后续）= VF/多 PF、PCIe switch/热插拔、
  e-switch/representor、RShim/管理面。2b 不阻塞 v1.0。
- **Server 顺序**：ARM（M6g）先做模板，再带 RISC-V server（Spinel）；两者
  共用的非 x86 PCIe host/ITS/端点 attach 单列工作包。
- **先独立后集成**：VIRTIO-RDMA、virtio-nvme 作为 vFabricHub 独立 spec/
  组件先行验收，再作为 DPU function 集成。
- **外部动态 IP 边界（`DEC-007`）**：ABI v1 仅支持显式 manifest 的简单
  设备（MMIO/IRQ/DMA/简单 memory、Functional fidelity）；完整外部 IP
  （`ComponentBehavior`/DT/ACPI、模型证据/metrics、生命周期、PCIe
  endpoint/composite/executable）属 ABI v2，post-v1.0 按触发条件启动，
  不阻塞 v1.0。

**当前发布 Non-goals**：cycle-accurate/性能签核、FPGA/RTL 协同、
CXL/chiplet 数据面、CUDA 兼容/训练/完整 AI 框架、非 RDMA 的 scale-up
fabric、DPU Gen2 的完整 VF/PCIe switch/热插拔/RShim、RISC-V+GPGPU 融合 CPU
（HetArch 长周期项）、Windows/其他 RTOS。

## 5. 关键决策点（M0）

以下 `DEC-001`–`DEC-006` 在 `REL-M0` 冻结前保持 `pending`；`DEC-007`
（外部 IP ABI v1 边界与 ABI v2 工作流）已于 2026-12-22 决策（`decided`），
详见 [`decisions.md`](decisions.md)：

- `DEC-001`（原 D1）GPGPU ISA/执行粒度与 LLM 目标（最关键）
- `DEC-002`（原 D2）DPU Gen1 布局与 Corundum 版本/驱动
- `DEC-003`（原 D3）RDMA 前端与软件路径、GPUDirect/多卡拓扑
- `DEC-004`（原 D4）Server 范围：ARM M6g 与 RISC-V Spinel 基线
- `DEC-005`（原 D5）发布节奏与 Supported/Preview/Planned 边界
- `DEC-006`（原 D6）合规与品牌（QEMU 洁净室、LICENSE/NOTICE、旧名映射等）
- `DEC-007`（decided，2026-12-22）外部 IP ABI v1 边界与 ABI v2 工作流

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
