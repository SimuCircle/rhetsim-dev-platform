---
name: gpgpu-plan
plan_id: PLAN-GPGPU
description: "Sagora GPGPU 子项目计划：PCIe EP 化、驱动/运行时/编译器、开源小模型与 GPUDirect VRAM 导出（对应 REL-M4/REL-M5）"
status: planned
metadata:
  type: project
---

# Sagora GPGPU 子项目计划（PLAN-GPGPU）

> 状态：**planned（草案）· 2026-12-22**。依据 [`../roadmap.md`](../roadmap.md)
> （`PLAN-REL`）与 [`../master-plan.md`](../master-plan.md)（`PLAN-MASTER`）
> 派生；对应 `REL-M4`（场景 6.1/6.2）与 `REL-M5`（场景 6.3 的 VRAM 导出）。
>
> **前置决策：** [`DEC-001`](../decisions.md)（GPGPU ISA/执行粒度与 LLM 目标）
> 待确认；未确认前的 ISA/LLM 细节均为建议，不视为冻结契约。
>
> 相关：`PLAN-GPGPU-ISA`（[`../../memory/plans/rvv-gpgpu-isa-draft.md`](../../memory/plans/rvv-gpgpu-isa-draft.md)）、
> `PLAN-RDMA`（[`rdma.md`](rdma.md)）、`PLAN-DPU`（[`dpu.md`](dpu.md)）、
> [`../decisions.md`](../decisions.md)、[`../README.md`](../README.md)。

## 1. 目标与范围

把 `rhetsim-gpgpu-hetero` 从 host 侧功能/解析模型升级为可跑真实软件栈的
**Sagora GPGPU PCIe 设备模型**，对应场景 6 的三个阶段：

- **6.1（`REL-M4`）**：单卡 PCIe EP 功能闭环——PCIe function、BAR/寄存器、
  队列/命令、DMA、MSI-X、FLR、IOMMU，guest 驱动 probe + 最小 kernel 结果校验。
- **6.2（`REL-M4`）**：完整软硬件栈——编译器/运行时/算子/模型加载，固定开源
  小模型端到端推理（结果与 CPU 参考对齐，非 host fallback）。
- **6.3（`REL-M5`）**：VRAM peer memory / GPUDirect 导出——经
  `TranslationDomain`/`DmaPort` 暴露给 `PLAN-RDMA` 的 RDMA 引擎，支持 1:1
  与多卡场景验收。

**当前不做（non-goals）**：CUDA 兼容、训练、完整 PyTorch/框架兼容、
cycle-accurate/性能签核、RISC-V+GPGPU 融合 CPU（HetArch）、多卡集合通信库。

## 2. 现状与源码落点

- `repos/rhetsim/components/accel/rhetsim-gpgpu-hetero/`：约 1.4k 行，host 侧
  功能/解析模型；MMIO 控制寄存器（doorbell/status/op/len/src/dst/kern_addr/
  grid/block）；`GpgpuVram` 为 `MemTarget`；SIMT warp（4 线程、2 SM、RV64I
  整数子集，无 FP/向量/共享内存/barrier/原子）；上限 65536 线程、
  1,000,000 warp steps；无 PCIe function、无 guest driver、无 snapshot。
- `env/instances/x86-kvm-gpgpu/`：宿主 x86 KVM 启动，`gpgpu0` 目前 realized
  在 root domain，尚未作为 PCIe function 挂到宿主。
- 可复用底座：`foundation/rhetsim-pci`（PciHost/PciFunction/MSI-X/FLR）、
  `foundation/rhetsim-virtio-api`（PCIe endpoint attach、DmaPort/IOMMU）、
  `DmaPortGuestMem`、`rhetsim-riscv-isa`（指令解码）、evidence/checker、
  `x86-kvm` 宿主实例与 OVMF/ACPI/PCIe root complex。
- 设计输入：`PLAN-GPGPU-ISA`（RVV + Xgpu 草案）—— 与 Sagora GPGPU ISA/ABI
  的关系由 `DEC-001` 决定。

## 3. 技术路线与契约

**待 `DEC-001` 冻结（GPGPU-M0）：**

- **ISA/执行粒度**：建议冻结“SIMT + 向量/矩阵原语”的功能 ISA/ABI（FP16/
  BF16/INT8 及 FP32、共享内存/barrier/原子）；功能执行器在 GPGPU 组件内用
  Rust 实现，保留现有 RV64I 路径做 conformance；或采用/扩展
  `PLAN-GPGPU-ISA` 草案（二选一，记录为 `DEC-001`）。
- **LLM 目标建议**：0.5B–1.5B 开源小模型（如 Qwen2.5-0.5B-Instruct /
  TinyLlama-1.1B）、int8/int4、短上下文/输出 16–64 token、推理模式、
  输出与 CPU 参考对齐、无 host fallback、记录仿真耗时预算。
- **Kernel/驱动 ABI**：kernel 入口/参数/内存空间（global VRAM/shared）、
  命令队列/doorbell/completion/MSI-X 布局、UAPI 版本；guest 驱动与用户态
  运行时边界。
- **编译器/运行时路线**：优先复用开源推理栈后端适配（如 ggml/llama.cpp
  或等价路径）并补齐 transformer 必需算子（GEMM、Attention、RoPE、
  RMSNorm、Softmax、采样、tokenizer/模型加载），或最小自有编译器/算子集。

**设备与内存模型：**

- PCIe EP：config space/BAR（控制寄存器 + VRAM 窗口/映射）、DMA H2D/D2H
  经 `DmaPort`/IOMMU、MSI-X/mask/PBA、FLR/reset、错误路径。
- 执行：多 SM、warp/SIMT 语义、共享内存/同步、确定性功能执行；异步命令
  提交/完成；不做周期级时序（性能模型后置）。
- 6.3 导出：把 VRAM 作为可受 `TranslationDomain`/`DmaPort` 访问的 peer
  memory 暴露，供 `PLAN-RDMA` 做 MR 注册与 RDMA READ/WRITE；访问受 MR
  边界/IOMMU/权限检查约束。

## 4. 里程碑与工作包

| 里程碑 | 对应 REL | 主要工作包 | 出口 |
|---|---|---|---|
| `GPGPU-M0` 契约冻结 | `REL-M0` | `DEC-001` 落档；ISA/ABI、寄存器/队列/UAPI、内存空间、LLM 验收矩阵、驱动/运行时切分 | 契约评审通过；测试向量/参考输入就绪 |
| `GPGPU-M1` 6.1 单卡 EP 闭环 | `REL-M4` | 执行引擎升级（多 SM/SIMT/向量原语/共享内存/原子/异步队列）；PCIe function；guest 驱动 + 最小运行时 | `lspci`/驱动 probe、`dmesg` 干净；最小 kernel 结果与参考一致；evidence+CI |
| `GPGPU-M2` 6.2 软件栈 + LLM | `REL-M4` | 编译器/运行时/算子/模型加载；固定 LLM 端到端；对齐与耗时记录 | 一条命令可复现；输出与 CPU 参考对齐；证明无 host fallback；模型/配置 hash+evidence |
| `GPGPU-M3` 6.3 VRAM peer/GPUDirect | `REL-M5` | VRAM 导出/peer memory 契约；`TranslationDomain`/`DmaPort` 绑定；与 `PLAN-RDMA` 1:1 联调 | 与 DPU RDMA 的 1:1 读写测试通过；证据归档 |
| `GPGPU-M4` 发布硬化 | `REL-M8` | 公开资产/模型获取方式、CI、支持矩阵、已知限制 | 场景 6 标为 Supported/Preview 的验收包 |

## 5. 验收标准与证据

- **6.1**：`lspci -nn` 枚举 GPGPU function；驱动 probe 成功、`dmesg` 无错误；
  队列/DMA/MSI-X/FLR/IOMMU 基础回归通过；最小 kernel 输出与参考一致。
- **6.2**：固定模型/量化/提示与生成 token 数可复现；输出与 CPU 参考在容差
  内；日志证明计算在建模 GPGPU 上执行（无 host fallback）；记录仿真耗时。
- **6.3**：与 `PLAN-RDMA` 联调时 VRAM MR 可注册，RDMA READ/WRITE 直读/写
  VRAM 数据一致，越界/权限错误按契约拒绝。
- **证据**：命令输出、驱动/固件日志、模型/配置 hash、对齐报告、CI 记录、
  已知限制与 `Supported / Preview / Planned` 分级。

## 6. 跨项目接口与依赖

- `PLAN-RDMA`（[`rdma.md`](rdma.md)）：GPUDirect VRAM peer memory、MR/
  IOMMU/`DmaPort` 契约；6.3 验收需 `REL-M5` 与 RDMA 侧同步。
- `PLAN-DPU`（[`dpu.md`](dpu.md)）：DPU Gen2 2a 的 RDMA function 作为配对
  设备；1:1 / 多卡拓扑。
- Leo-Linux：guest 内核驱动、发行版/initramfs、工具链适配。
- 模拟器公共底座：`rhetsim-pci`、`rhetsim-virtio-api`、DMA/IOMMU、
  evidence/checker；`x86-kvm-gpgpu` 实例。
- `PLAN-GPGPU-ISA`：ISA 设计输入，结论并入 `DEC-001`。

## 7. 风险与缓解

| 风险 | 缓解 |
|---|---|
| ISA/编译器/算子/模型适配范围膨胀 | `GPGPU-M0` 先冻结最小 ISA/ABI 与 LLM 口径（`DEC-001`）；优先复用开源推理栈；固定模型/量化/token 数 |
| 功能模拟器跑 LLM 过慢 | 向量/矩阵原语粗粒度执行；固定小模型/短输出；记录并公开耗时预算，不做性能签核 |
| PCIe/DMA/IOMMU/FLR 与驱动契约不一致 | 复用 `rhetsim-pci`/`DmaPortGuestMem`；先最小 kernel 再全栈；把 FLR/DMA/IOMMU 纳入回归 |
| 与 RDMA 侧 peer memory 语义分歧 | `GPGPU-M0`/`RDMA-M0` 共同冻结 MR/IOMMU/`DmaPort` 契约，1:1 先行 |
| 公开资产/模型许可证或获取问题 | 固定可公开获取的模型/量化与 hash；脚本化下载/校验；标注手动支持驱动 |

## 8. 排期与状态引用

- 里程碑映射：`GPGPU-M0`→`REL-M0`；`GPGPU-M1`/`M2`→`REL-M4`
  （v0.8，2027-09/10 示意）；`GPGPU-M3`→`REL-M5`（v0.9，
  2027-12/2028-01 示意）；`GPGPU-M4`→`REL-M8`。
- 估算与关键路径见 [`../master-plan.md`](../master-plan.md) §4；本计划不
  重复 live 状态，执行状态只由
  [`../../status/status.json`](../../status/status.json) 表达。
