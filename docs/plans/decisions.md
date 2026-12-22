---
name: decisions
description: "计划决策台账：DEC-001…DEC-006（来自顶层规划 REL-M0 决策点，原 D1–D6），记录状态、选项、建议与替代关系"
status: active
metadata:
  type: project
---

# 决策台账（Decision Log）

> 状态：生效中 · 2026-12-22
>
> 用于记录影响顶层规划/顶层计划/子项目计划的决策。编号 `DEC-<NNN>` 全局递增、
> **不复用、不可变**；被替代时原记录保留并标注 `superseded by DEC-xxx`。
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

| ID | 主题 | 状态 | 影响范围 | 原编号 |
|---|---|---|---|---|
| `DEC-001` | GPGPU ISA/执行粒度与 LLM 目标（最关键） | pending | `PLAN-GPGPU` / `REL-M4` | D1 |
| `DEC-002` | DPU Gen1 布局与 Corundum 版本/驱动 | pending | `PLAN-DPU` / `REL-M2–REL-M3` | D2 |
| `DEC-003` | RDMA 前端与软件路径、GPUDirect/多卡拓扑 | pending | `PLAN-RDMA` / `REL-M5` | D3 |
| `DEC-004` | Server 范围：ARM M6g 与 RISC-V Spinel 基线 | pending | `PLAN-ARM-M6G` / `PLAN-RVSRV` / `REL-M6–REL-M7` | D4 |
| `DEC-005` | 发布节奏与 Supported/Preview/Planned 边界 | pending | `PLAN-REL` / `PLAN-MASTER` | D5 |
| `DEC-006` | 合规与品牌（QEMU 洁净室、许可、旧名映射、BlueField 声明） | pending | `REL-M0` / `REL-M8` | D6 |

> 新决策从 `DEC-007` 起递增；计划文档只引用 `DEC-###`，不复制决策正文。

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

## DEC-001：GPGPU ISA/执行粒度与 LLM 目标

- **状态**：pending
- **日期**：待填
- **决策人**：待填
- **影响**：`PLAN-GPGPU`、`REL-M4`（场景 6.1/6.2）
- **背景/问题**：现有 `rhetsim-gpgpu-hetero` 是 host 侧功能/解析模型（RV64I
  整数 SIMT，无 PCIe/驱动/FP/运行时），标量执行无法承担开源 LLM。
- **选项**：A. 冻结“SIMT + 向量/矩阵原语”的功能 ISA/ABI，功能执行器在
  GPGPU 组件内用 Rust 粗粒度实现；B. 直接沿用/扩展 `rvv-gpgpu-isa-draft`
  的 RVV + Xgpu 草案；C. 其他自定义 ISA。
- **建议**：A（保留现有 RV64I 路径做 conformance；明确旧草案与 Sagora
  GPGPU 的关系）。
- **LLM 目标建议**：固定 0.5B–1.5B 开源小模型（如 Qwen2.5-0.5B /
  TinyLlama-1.1B）、int8/int4、短上下文/短输出（16–64 token）、推理模式、
  输出与 CPU 参考对齐、无 host fallback。
- **替代关系**：无

## DEC-002：DPU Gen1 布局与 Corundum 版本/驱动

- **状态**：pending
- **日期**：待填
- **决策人**：待填
- **影响**：`PLAN-DPU`、`PLAN-DPU-REQ`、`REL-M2–REL-M3`
- **背景/问题**：Sapphire DPU 现有 composite endpoint（func0=`RiscvSocDevice`，
  可选 func1=`virtio-blk`，SR-IOV VF virtio-net），尚无 Corundum NIC、
  host-visible virtio-net PF 与 Gen1 三 function 布局。
- **选项**：A. 确认 `func0 Corundum NIC PF + func1 virtio-net PF +
  func2 virtio-blk PF + 内部 RISC-V 控制域`；B. 其他布局/管理 function。
- **建议**：A；同时选定 Corundum 版本与驱动路径（优先真实 Corundum Linux
  驱动；备选最小手动驱动并如实标注）；Gen1 明确不做 VF/PCIe switch/热插拔/
  RShim。
- **替代关系**：无

## DEC-003：RDMA 前端与软件路径

- **状态**：pending
- **日期**：待填
- **决策人**：待填
- **影响**：`PLAN-RDMA`、`PLAN-DPU`（2a）、`REL-M5`（场景 6.3）
- **背景/问题**：需要让标准 `rdma-core`/`perftest` 枚举并完成 RDMA
  READ/WRITE；virtio-rdma 无主线内核驱动；GPUDirect 需访问 GPGPU VRAM。
- **选项**：A. `VIRTIO-RDMA` 规范 + 手动 GPL 内核模块 + `rdma-core`
  provider；B. 原生 PCIe RNIC 前端；C. 其他用户态/内核切分。
- **建议**：A；GPUDirect 走 `DmaPort`/`TranslationDomain` 的 peer memory；
  多卡先单实例 2 对（2 GPGPU + 2 DPU），后跨实例 socket。
- **替代关系**：无

## DEC-004：Server 范围

- **状态**：pending
- **日期**：待填
- **决策人**：待填
- **影响**：`PLAN-ARM-M6G`、`PLAN-RVSRV`、`REL-M6–REL-M7`
- **背景/问题**：ARM 目前只有 ARM64 Linux DTB boot 测试；无 Neoverse N1、
  OVMF/ACPI/PSCI、GICv3 ITS/SMMU；RISC-V 只有 `riscv-virt` 2-hart，无
  Spinel 多域平台、AIA/H 扩展/SMMU；非 x86 `attach_pcie_endpoint` 仅 x86
  KVM 实现。
- **选项**：ARM 先按已写好的 M6g 计划（`REL-M6`）做 OVMF+ACPI+Neoverse N1+
  AlmaLinux；RISC-V Spinel（`REL-M7`）冻结最小多域 SMP 基线；是否在 v1.0
  要求 server 挂 PCIe 设备（决定是否投入 GICv3 ITS/LPI 与非 x86 endpoint
  attach）。
- **建议**：先交最小基线（virtio-mmio），PCIe 设备作为明确 Preview/后续；
  若要求 PCIe 则单列 4–6 周工作包。
- **替代关系**：无

## DEC-005：发布节奏与支持等级边界

- **状态**：pending
- **日期**：待填
- **决策人**：待填
- **影响**：`PLAN-REL`、`PLAN-MASTER`、`REL-M1` / `REL-M3` / `REL-M4` / `REL-M8`
- **背景/问题**：是否采用“开发者预览（RISC-V virt + K230）→ hero 版（DPU
  Gen1 → GPGPU LLM → GPUDirect/多卡）→ v1.0（全场景）”两段/三段式节奏。
- **建议**：接受两段式（早预览 + hero 版），每个版本明确
  Supported/Preview/Planned 边界，未达 exit criteria 不得标 Supported。
- **替代关系**：无

## DEC-006：合规与品牌

- **状态**：pending
- **日期**：待填
- **决策人**：待填
- **影响**：`REL-M0` / `REL-M8`、发布资产与对外文档
- **背景/问题**：QEMU TCG 来源与 GPL-2.0 洁净室口径需统一；LICENSE/NOTICE、
  CLA/DCO、旧品牌名映射、BlueField 对标的商标/兼容边界待确认。
- **建议**：先做 QEMU TCG 洁净室/来源审计并统一口径；LICENSE/NOTICE/CLA 或
  DCO；旧名（OmniSim/HetVP/HetSim/HeteroVP）→ 现行名（RhetSim/SimuCircle/
  HetArch/vFabricHub/SagoraAI/Leo-Linux）映射；DPU 仅声明 BlueField 架构
  参考，不使用 NVIDIA 商标/固件/DOCA。
- **替代关系**：无
