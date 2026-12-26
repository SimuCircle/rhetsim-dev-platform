# 计划体系（Plans）

> 状态：生效中 · 2026-12-26 · **编号规范 v1.3（frozen）**
>
> 本目录管理 RhetSim 的**现行规划与计划**。本文件定义计划分类、各层边界、
> 模板、编号规则和计划注册表；具体计划正文放在本目录下。
>
> 本文件是规则与导航，不是状态源：运行状态以
> [`status.json`](../status/status.json) 为准；技术契约与设计规范在模拟器仓库
> `rhetsim:docs/`；历史收口与调试经验在 [`docs/memory/`](../memory/MEMORY.md)。

## 1. 层级总览

计划按“从宏观到执行”单层派生：

```text
愿景 / 战略（Vision / Strategy）        为什么做、长期成为什么
        │
        ▼
顶层规划（Release Roadmap）             做哪些场景、发哪些版本、何时、边界
        │
        ▼
顶层计划（Master Plan）                 如何达成：工作流、里程碑分解、依赖、验收门
        │
        ▼
子项目计划（Project Plans）             每条产品线具体怎么做
        │
        ▼
工作包 / 批次计划（Work Packages）      一次性任务/评审/重构的实施方案
```

| 层级 | 回答的问题 | 时间尺度 | 变更节奏 | 编号空间 |
|---|---|---|---|---|
| **1. 愿景 / 战略** | 为什么做、什么算成功、长期方向 | 3–5 年/长期 | 极少变更；可 `parked` 保留 | 不编号，文档名 + `status` |
| **2. 顶层规划（Roadmap）** | 做哪些场景、版本列车、高层里程碑、范围与非目标 | 12–24 个月 | 规划级变更（里程碑/范围） | `REL-M0`…`REL-M23` 等计划前缀编号 |
| **3. 顶层计划（Master Plan）** | 每个里程碑怎么拆工作流、依赖/关键路径、交付物与验收门、资源/风险、Owner | 一个发布周期 | 按里程碑滚动复审 | 引用 `REL-M<n>` + 工作流/需求编号 |
| **4. 子项目计划（Project Plans）** | DPU/GPGPU/ARM/RISC-V/RDMA 等各自的技术路线、契约、工作包、验收 | 项目周期 | 在顶层计划边界内迭代 | `PLAN-<AREA>` + `<AREA>-M/S<n>` |
| **5. 工作包 / 批次计划** | 一次评审、重构、spike 的具体改动步骤 | 天–周 | 完成即归档 | `REV-<YYYYMMDD>[-B<n>]` / `WP-*` |

**不属于计划层级、但每层都引用的两套东西：**

- **执行状态层**：[`status.json`](../status/status.json) →
  [`status/roadmap.md`](../status/roadmap.md)、
  [`memory/current-plan.md`](../memory/current-plan.md)。它回答“现在实际做到哪”，
  不写计划正文；计划也不抄状态百分比。
- **证据 / 记录层**：[`reviews/`](../reviews/)、`memory/` 下的 closeout、限制、
  调试经验与归档。它为里程碑验收提供证据，不作为计划编号对象。

核心规则是**单向派生**：下层引用上层的编号与范围，不反向修改上层；上层范围
变化（例如场景、版本顺序变化）必须触发下层复审。决策单独记录在
[`decisions.md`](decisions.md)（`DEC-###`；`DEC-001`–`DEC-009` 已
`decided`（`DEC-001`–`DEC-011`）；原 `D1–D6` 已登记，2026-12-25 一次性
重排的旧→新映射见台账）。

## 2. 各层职责与边界

| 层级 | 应包含 | 不应包含 |
|---|---|---|
| **愿景 / 战略** | 初心与原则、定位、长期目标、成功标准、parked 的战略方向 | 里程碑排期、任务拆分、当前状态 |
| **顶层规划（Roadmap）** | 发布场景与优先级、版本列车（如 v0.1.0/v0.2.0/v0.2.1/v1.0.0/v2.0.0）、高层里程碑与目标时间窗、范围/non-goals、成功指标、待决策点 | 详细 WBS/任务清单、每项验收脚本、逐周排期、实现设计 |
| **顶层计划（Master Plan）** | 工作流（含公共底座/发布工程水平工作流）、里程碑分解、交付物与验收门、依赖与关键路径、资源与估算假设、风险、Owner、子计划映射、变更控制 | 某个设备的寄存器/接口细节、具体代码改法、单次评审批次步骤 |
| **子项目计划（Project Plans）** | 项目范围与目标（引用 roadmap/master）、技术路线与契约、工作包与里程碑、跨项目接口/依赖、详细验收标准与 demo/证据、风险、排期 | 重定义顶层规划的场景/时间线、重复抄写其他子计划内容 |
| **工作包 / 批次计划** | 背景、范围、步骤/提交拆分、验证方法、退出条件、回滚/风险 | 作为长期路线或顶层承诺；完成后只留历史记录 |

## 3. 目录结构与迁移状态

目标布局：

```text
docs/
  reference/vision.md              # 愿景（长期）
  plans/
    README.md                      # 本文件：规则 + 模板 + 注册表
    roadmap.md                     # 顶层规划（PLAN-REL）
    master-plan.md                 # 顶层计划（PLAN-MASTER）
    decisions.md                   # 决策台账（DEC-###）
    projects/
      dpu.md                       # DPU（Sapphire/Corundum）
      arm-virt.md                  # aarch64-virt（Step 1 完整 QEMU ARM virt 功能平台）
      riscv-virt.md                # riscv-virt（Step 1 完整 QEMU RISC-V virt 功能平台）
      gpgpu.md                     # Sagora GPGPU
      arm-m6g.md                   # ARM server（M6g.metal）
      riscv-server.md              # RISC-V Spinel 自定义 Server（Step 2，REL-M16 / v1.3.0）
      rdma.md                      # 原生 PCIe RDMA 网络 PF / GPUDirect / 多卡
    strategy/                      # 战略（parked/历史）
  status/                          # live 状态（status.json 及生成物）
  reviews/                         # 评审报告
  memory/                          # 收口、调试经验、历史工作包与归档
```

**当前迁移状态（2026-12-25）：** 顶层规划 `roadmap.md`、顶层计划
`master-plan.md`、决策台账 `decisions.md` 已落成；**DPU（`dpu.md` /
`dpu-requirements.md`）、ARM aarch64-virt（`arm-virt.md`）、ARM M6g
（`arm-m6g.md`）、RISC-V virt（`riscv-virt.md`）、RISC-V Spinel server
（`riscv-server.md`）、GPGPU（`gpgpu.md`）、RDMA（`rdma.md`）子项目计划已
落成并位于 `projects/`**；GPGPU ISA 设计输入暂留 `memory/plans/`；历史
completed 计划与工作包不搬入 `plans/`，保留在 `memory/`（必要时归档到
`memory/archive/`）。

## 4. 编号规则（v1.3，已冻结）

**编号规范 v1.3 自 2026-12-26 起冻结（v1.2 自 2026-12-25、v1.1 自
2026-12-25、v1.0 自 2026-12-22 起）。** 既有编号的语义不再改变、不得复用；
新增区域码、角色或编号类型必须修订本文件并提升版本（`v1.x`），不得临时
造号。v1.3 新增区域码 `VCPU`（`PLAN-VCPU`，vCPU 执行架构落地计划）。自动
校验由 `scripts/status.py` 执行（见 §7）。

### 4.1 格式

| 对象 | 格式 | 示例 | 说明 |
|---|---|---|---|
| 计划文档 ID | `PLAN-<AREA>[-<ROLE>]` | `PLAN-REL`、`PLAN-MASTER`、`PLAN-DPU`、`PLAN-DPU-REQ`、`PLAN-ARM-VIRT`、`PLAN-ARM-M6G`、`PLAN-GPGPU-ISA`、`PLAN-RVSRV`、`PLAN-RDMA` | `AREA` 取自下方区域码表；`ROLE ∈ {REQ, ISA, ABI}`（省略表示主计划）；frontmatter 写 `plan_id`，并在本文件注册表登记 |
| 顶层规划里程碑 | `REL-M<n>` | `REL-M0`…`REL-M23` | 仅顶层规划/顶层计划使用；子计划引用时写全 `REL-M<n>` |
| 子项目里程碑 | `<AREA>-M<n>` | `DPU-M0`…`DPU-M5` | 必须带计划前缀；在注册表映射到 `REL-M<n>` |
| 子项目阶段 | `<AREA>-S<n>` | `ARM-S0`…`ARM-S6` | m6g 阶段 0–6 的稳定编号 |
| 工作包 / 评审批次 | `REV-<YYYYMMDD>` / `-B<n>`；`WP-<YYYYMMDD>-<n>` | `REV-20261222-B1` | 一次性任务；完成即归档，不进入长期编号空间 |
| 决策 | `DEC-<NNN>` | `DEC-003` | 全局递增、不复用；2026-12-25 一次性重排后固定（旧→新映射见 [`decisions.md`](decisions.md)）；被替代写 `superseded by DEC-xxx`；原 `D1–D6` 已纳入台账 |
| 发布场景 | `1–6`；`6.1 / 6.2 / 6.3` | 场景 6.3 | **6 个发布场景（1–6），场景 6 含 6.1/6.2/6.3，6.3 不是独立场景 7** |

#### 区域码（AREA）

| AREA | 含义 | 已用 / 预留 ID |
|---|---|---|
| `REL` | 顶层发布规划 | `PLAN-REL` |
| `MASTER` | 顶层计划 | `PLAN-MASTER` |
| `DPU` | Sapphire DPU 子项目 | `PLAN-DPU`、`PLAN-DPU-REQ`（ROLE `REQ`） |
| `ARM-VIRT` | ARM aarch64-virt（Step 1，完整 QEMU ARM virt 功能平台） | `PLAN-ARM-VIRT` |
| `ARM-M6G` | ARM M6g.metal 完整对标（Step 2，v1.2.0 / REL-M15） | `PLAN-ARM-M6G` |
| `GPGPU` | Sagora GPGPU | `PLAN-GPGPU`、`PLAN-GPGPU-ISA`（ROLE `ISA`，设计输入） |
| `RV-VIRT` | RISC-V QEMU virt（Step 1，完整 RISC-V virt 功能平台） | `PLAN-RV-VIRT` |
| `RVSRV` | RISC-V Spinel 自定义 Server（Step 2，v1.3.0 / REL-M16） | `PLAN-RVSRV` |
| `RDMA` | 原生 PCIe RDMA 网络 PF / GPUDirect / 多卡 | `PLAN-RDMA` |
| `ARCH` | 架构工作入口 | `PLAN-ARCH` |
| `VCPU` | vCPU 执行架构落地（v1 架构） | `PLAN-VCPU` |
| `NPU` | NPU 接口规范 | `PLAN-NPU-ABI`（ROLE `ABI`） |
| `K230` | K230 建模计划 | `PLAN-K230` |
| `SUPPORT` | 平台支持历史计划 | `PLAN-SUPPORT` |

**ROLE 取值：** `REQ`（需求/背景）、`ISA`（设计输入/ISA 草案）、`ABI`
（接口规范）；新增角色须修订本节。

规则：

1. **不复用**：编号作废后不回收；范围变化用新编号或 `superseded` 注明替代者。
2. **子计划必须带前缀**：`DPU-M0` 不能写成裸 `M0`；跨文档只引用 `REL-M<n>`
   或带前缀的编号。
3. **场景编号与计划里程碑分开**：场景属于发布范围（`1–6 / 6.1–6.3`），里程碑
   属于进度管理（`REL-M<n>`）。
4. **历史编号冻结**：`A0–A7`、`5A/5B`、`P0–P8`、`CLI-UX P0–P2`、`K0–K8`、
   `D1–D4`、`H2`、`b1–b5` 等保留原义、不再新增；新文档引用时加限定词
   （如 `Platform P3`、`CLI-UX P1`），避免与同名编号混淆。
5. **不建裸 `M` 新用法**：新计划一律带 `PLAN-` / 区域前缀；现行子计划的
   旧编号（如 `dpu-roadmap.md` 的 `M0–M5`）在迁移时改写为带前缀编号，历史
   已完成文档不追溯改名。

### 4.2 现行编号冲突处理

| 冲突 | 处理 |
|---|---|
| `dpu.md`（原 `dpu-roadmap.md`）的旧 `M0–M5` vs 顶层发布 `REL-M0–REL-M23` | 顶层用 `REL-M0`…`REL-M23`；DPU 本地里程碑 `DPU-M0`…`DPU-M5`，并在注册表映射（`DPU-M0` 契约冻结→`REL-M0`；`DPU-M1` Gen1 最小基线 bring-up→`REL-M2–REL-M3`；`DPU-M2` Gen1 验收→`REL-M3`；`DPU-M3` Gen2 host-visible 基础→`REL-M5`；`DPU-M4` Gen2 RDMA/GPUDirect 集成→`REL-M4`/`REL-M5`；`DPU-M5` Gen3 BlueField-3 strict→`REL-M19`） |
| 原 `D1–D6` 决策 vs 历史 `D1–D4` 工作包 | 原 `D1–D6` 已登记并纳入 [`decisions.md`](decisions.md)（2026-12-25 重排，旧→新映射见台账）；历史 `D1–D4` 冻结为 legacy，不再用于新决策 |
| `CLI-UX P0–P2` vs 平台 `P0–P8` | 两者均为 legacy；新文档写全称（`Platform P3`、`CLI-UX P1`） |
| 评审批次 `b1–b5` | 仅限 `review-2026-12-22-*` 上下文内使用；新评审用 `REV-<YYYYMMDD>[-B<n>]` |

## 5. 计划注册表

### 5.1 现行 / 规划中的计划

| Plan ID | 层级 | 状态 | 当前文档 | 规划落点 | 备注 |
|---|---|---|---|---|---|
| `PLAN-REL` | 顶层规划 | proposed | [`roadmap.md`](roadmap.md) | `docs/plans/roadmap.md` | 已收敛为纯规划；版本列车 `REL-M0`–`REL-M23`（`v0.1.0`→`v1.0.0`→`v2.0.0`）；`DEC-001`–`DEC-011` 已决策 |
| `PLAN-MASTER` | 顶层计划 | proposed | [`master-plan.md`](master-plan.md) | `docs/plans/master-plan.md` | 已从 `PLAN-REL` 拆出：工作流、里程碑执行细节、验收门、依赖/资源/风险与子计划映射 |
| `PLAN-DPU` | 子项目计划 | active | [`projects/dpu.md`](projects/dpu.md) | `docs/plans/projects/dpu.md` | 已迁移（原 `dpu-roadmap.md`）；DPU Gen1（`REL-M3`）/Gen2（`REL-M5`）/Gen3（`REL-M19`）范围与 exit criteria，本地里程碑 `DPU-M0`…`DPU-M5`；multi-host 放 Gen3 |
| `PLAN-DPU-REQ` | 子项目需求背景 | planned | [`projects/dpu-requirements.md`](projects/dpu-requirements.md) | `docs/plans/projects/dpu-requirements.md` | 已迁移（原 `sapphire-dpu-plan.md`）；Corundum NIC/Sapphire 需求与契约素材，不定义发布时间线，范围以 `PLAN-DPU` + `PLAN-REL` 为准 |
| `PLAN-ARM-VIRT` | 子项目计划 | active | [`projects/arm-virt.md`](projects/arm-virt.md) | `docs/plans/projects/arm-virt.md` | ARM server Step 1（完整 QEMU ARM virt 功能平台；CPU `cortex-a72`/`neoverse-n1`/`neoverse-n2`/`max`）；阶段 `ARM-VIRT-S0`…`ARM-VIRT-S6`；当前前期工作：`ARM-VIRT-S0` 规格冻结/探针，ARM 完整 MTTCG / 跨核内存序纳入 S2/S4 工作包；对应 `REL-M8` / v0.7.0；`DEC-005` 已 decided |
| `PLAN-ARM-M6G` | 子项目计划 | planned | [`projects/arm-m6g.md`](projects/arm-m6g.md) | `docs/plans/projects/arm-m6g.md` | ARM server Step 2（M6g.metal 完整对标，`REL-M15` / v1.2.0；复用 Step 1 PCIe/ITS/LPI/highmem，增补 Neoverse N1/Graviton2、64 核/256 GiB、NVMe/EBS、ENA）；阶段 `ARM-S0`…`ARM-S6`；依赖 `PLAN-ARM-VIRT`；`DEC-006` 已 decided |
| `PLAN-GPGPU` | 子项目计划 | planned | [`projects/gpgpu.md`](projects/gpgpu.md) | `docs/plans/projects/gpgpu.md` | Sagora GPGPU 6.1/6.2/6.3；对应 `REL-M6`（v0.6.0）/`REL-M7`（v0.6.1）、Sagora v2 `REL-M20`（v1.7.0）；本地里程碑 `GPGPU-M0`…`GPGPU-M4`；依赖 `DEC-003` |
| `PLAN-RV-VIRT` | 子项目计划 | planned | [`projects/riscv-virt.md`](projects/riscv-virt.md) | `docs/plans/projects/riscv-virt.md` | RISC-V server Step 1（完整 QEMU RISC-V virt 功能平台；CPU `rv64`/`rv32`/`max`）；阶段 `RV-VIRT-S0`…`RV-VIRT-S6`；对应 `REL-M9` / v0.8.0；`DEC-007` 已 decided |
| `PLAN-RVSRV` | 子项目计划 | planned | [`projects/riscv-server.md`](projects/riscv-server.md) | `docs/plans/projects/riscv-server.md` | RISC-V server Step 2（Spinel 自定义 server + Server Platform 1.0 开放合规基线，`REL-M16` / v1.3.0）；阶段 `RVSRV-S0`…`RVSRV-S5`；依赖 `PLAN-RV-VIRT`；`DEC-008` 已 decided |
| `PLAN-RDMA` | 子项目计划 | planned | [`projects/rdma.md`](projects/rdma.md) | `docs/plans/projects/rdma.md` | 原生 PCIe RDMA 网络 PF / GPUDirect / 多卡；RDMA=`REL-M4` / v0.4.0，多卡=`REL-M7` / v0.6.1；本地里程碑 `RDMA-M0`…`RDMA-M5`；`DEC-004` 已决定 |
| `PLAN-VCPU` | 子项目计划（架构执行） | planned | [`projects/vcpu-execution.md`](projects/vcpu-execution.md) | `docs/plans/projects/vcpu-execution.md` | vCPU 执行架构 v1 落地（依据 `docs/architecture/vcpu-execution-architecture.md`，落地后迁模拟器文档）；阶段 `VCPU-S0`…`VCPU-S9`；P1 单 hart 稳态计算超越或追平 QEMU、P0 启动/重复运行、P2 多 hart free-running 扩展与确定性开销；不占 `REL-M` 编号 |
| `PLAN-GPGPU-ISA` | GPGPU 设计输入 | proposed | [`../memory/plans/rvv-gpgpu-isa-draft.md`](../memory/plans/rvv-gpgpu-isa-draft.md) | `docs/plans/projects/gpgpu.md`（引用） | 暂留 `memory/plans/` 作为设计输入；RVV + Xgpu 草案作为 Sagora v1 ISA 起点（`DEC-003` 方案 B），具体子集在 `GPGPU-M0` 冻结 |
| `PLAN-ARCH` | 架构工作入口 | active | [`../memory/architecture-work-plan.md`](../memory/architecture-work-plan.md) | 保留 `memory/` 入口 | 阶段计划与 live 状态由 `status.json`/`status/roadmap.md` 驱动 |
| `PLAN-NPU-ABI` | 接口规范/计划 | active | [`../memory/plans/npu-abi.md`](../memory/plans/npu-abi.md) | 保留 `memory/plans/` | 已实现初版，作为后续兼容扩展输入 |
| `PLAN-K230` | 历史计划 | completed | [`../memory/plans/k230-modeling-plan.md`](../memory/plans/k230-modeling-plan.md) | `memory/archive/` | K0–K4 已收口 |
| `PLAN-SUPPORT` | 历史计划 | superseded | [`../memory/plans/platform-support-plan.md`](../memory/plans/platform-support-plan.md) | `memory/archive/` | 由 [`../status/coverage.md`](../status/coverage.md) 取代 |

> 决策台账：[`decisions.md`](decisions.md)（`DEC-001`–`DEC-010` 已
> `decided`（`DEC-001`–`DEC-011`）；`DEC-001`
> 为外部 IP ABI v1 边界与 ABI v2 触发式工作流；
> `DEC-002` 为 DPU 代际；`DEC-003` 为 GPGPU；`DEC-004` 为 RDMA；
> `DEC-005` 为 ARM virt；`DEC-006` 为 ARM M6g；`DEC-007` 为 RISC-V virt；
> `DEC-008` 为 RISC-V Spinel；`DEC-009` 为 VFIO/vfio-user 范围；
> `DEC-010` 为发布节奏与支持等级边界；`DEC-011` 为合规与品牌）。

### 5.2 愿景 / 战略（宏观，非执行计划）

| ID | 类型 | 状态 | 文档 | 说明 |
|---|---|---|---|---|
| `VISION-PLATFORM` | 愿景 | active | [`../reference/vision.md`](../reference/vision.md)、[`../memory/component-platform-vision.md`](../memory/component-platform-vision.md) | 初心、原则、达成标准（项目宪法） |
| `STRAT-BIZ` | 战略（parked） | parked | [`../memory/plans/strategy.md`](../memory/plans/strategy.md) | 产品/商业策略备忘 |
| `VISION-AI` | 愿景（parked） | parked | [`../memory/plans/ai-chip-platform-vision.md`](../memory/plans/ai-chip-platform-vision.md) | AI 芯片平台愿景 |
| `VISION-8S` | 愿景（parked） | parked | [`../memory/plans/riscv-8s-dpu-vision.md`](../memory/plans/riscv-8s-dpu-vision.md) | GPGPU+DPU 新计算平台设想 |

> 所有现行/规划中子项目计划均已登记；`PLAN-GPGPU` / `PLAN-RDMA` 对应
> `DEC-002` / `DEC-003` / `DEC-004` 已决策；`PLAN-ARM-VIRT` 对应
> `DEC-005`、`PLAN-RV-VIRT` 对应 `DEC-007`、`PLAN-ARM-M6G` 对应
> `DEC-006`、`PLAN-RVSRV` 对应 `DEC-008` 均已决策；`PLAN-ARM-VIRT` 已进入
> 前期工作。新增计划须先在 §5 注册。

## 6. 模板

### 6.1 顶层规划（Roadmap）

```markdown
---
name: release-roadmap
plan_id: PLAN-REL
description: ...
status: proposed
---
# 顶层规划：...
## 1. 定位与目标（引用愿景）
## 2. 发布场景（编号 1–6；场景 6 含 6.1/6.2/6.3）
## 3. 版本列车与高层里程碑（REL-M<n>、目标时间窗、入口/退出主题）
## 4. 范围与非目标
## 5. 成功标准与决策点（DEC-###）
## 6. 与下层计划的关系（指向 PLAN-MASTER / 子项目计划）
```

### 6.2 顶层计划（Master Plan）

```markdown
---
name: master-plan
plan_id: PLAN-MASTER
description: ...
status: proposed
---
# 顶层计划：...
## 1. 依据与范围（引用 PLAN-REL 版本）
## 2. 工作流与里程碑 WBS（含公共底座/发布工程水平工作流）
## 3. 依赖与关键路径
## 4. 交付物与验收门（每项对应 evidence/测试命令）
## 5. 资源假设与排期
## 6. 风险与缓解
## 7. 子项目计划映射（PLAN-DPU / PLAN-GPGPU / PLAN-ARM-M6G / ...）
## 8. 变更控制
```

### 6.3 子项目计划（Project Plan）

```markdown
---
name: dpu-plan
plan_id: PLAN-DPU
description: ...
status: planned
---
# 子项目计划：...
## 1. 目标与范围（引用 REL-M<n> 与 PLAN-MASTER）
## 2. 技术路线与契约（接口、依赖、兼容性）
## 3. 里程碑与工作包（<AREA>-M/S<n>）
## 4. 验收标准与证据（demo/测试/CI/已知限制）
## 5. 跨项目接口与依赖
## 6. 风险与缓解
## 7. 排期与状态引用（不抄写 live 状态）
```

### 6.4 工作包 / 批次计划（Work Package）

```markdown
# 批次计划：...
## 1. 背景与目标
## 2. 范围（文件/模块/契约）
## 3. 步骤与提交拆分
## 4. 验证命令与回归
## 5. 退出条件与回滚/风险
```

## 7. 维护规则

1. **单一归属**：每个现行计划只落在一个文档；上层引用下层时只给链接和编号，
   不重复抄写其内容。子项目计划不得重定义顶层规划的场景/版本边界。
2. **状态取值**：`proposed / planned / active / completed / superseded / archived / parked`
   （与 `scripts/status.py` 的 memory 状态校验一致）；计划文档 frontmatter 必须
   含 `name`、`description`、`status`；本目录下的计划文档必须含 `plan_id`。
3. **状态与证据分离**：计划不维护“完成百分比”；live 状态只改
   [`../status/status.json`](../status/status.json) 并 `./run.sh status render`；
   验收证据写 `reviews/`、`memory/` 或运行证据包。
4. **变更控制**：
   - 顶层规划（范围/版本/时间窗）变更 → 需 Owner 确认并在决策台账登记；
   - 顶层计划在规划边界内滚动调整 → 更新依赖/资源/风险与子计划映射；
   - 子项目计划在顶层计划边界内迭代 → 不反向改上层；
   - 工作包完成后不修改历史结论，用 closeout/证据记录结果。
5. **编号治理**：新计划先在本文件 §5 注册 `plan_id`，再创建/移动文档；编号按
   §4 规则分配，不复用、不混用裸 `M`；历史编号冻结清单见 §4.1。
6. **入口同步**：新增/移动计划文档时同步更新本文件注册表、
   [`../README.md`](../README.md)（文档地图）、[`../project-map.md`](../project-map.md)
   与 `MEMORY.md` 索引（如涉及 memory 文档），并运行 `./run.sh status check`。
7. **自动校验**：`scripts/status.py` 校验 `docs/plans/**` 计划文档（除
   `README.md`/`decisions.md`）与带 `plan_id` 的 memory 文档：`plan_id` 符合
   `PLAN-<AREA>[-<ROLE>]`、全局唯一、已在本文件注册表登记、`status` 合法；
   编号规范变更（v1.x）需同时更新本规则与校验。
8. **冻结**：v1.0 自 2026-12-22 冻结；现有编号不得改写或复用，新增编号类型
   按 §4 修订流程执行。

## 8. 修订记录

- **v1.0（2026-12-22，frozen）**：确定计划层级、区域码与角色、`REL-M`/`DPU-M`/
  `ARM-S` 里程碑、`DEC` 决策、`REV`/`WP` 工作包与场景编号；`PLAN-` 格式收紧为
  `PLAN-<AREA>[-<ROLE>]`；GPGPU 设计输入统一为 `PLAN-GPGPU-ISA`。
