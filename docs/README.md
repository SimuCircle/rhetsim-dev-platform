# RhetSim dev-platform 文档地图

> 这是 dev-platform 的文档入口。**模拟器仓库**（`rhetsim`）的 `docs/` 负责
> 架构、规范与设计细则；**dev-platform** 负责计划、live 状态、构建/发布操作
> 与历史收口记录。跨仓库引用使用仓库限定路径：`rhetsim:docs/...` 与
> `rhetsim-dev-platform:docs/...`。
>
> 模拟器文档索引：`rhetsim:docs/INDEX.md`（架构入口
> `rhetsim:docs/architecture/overview.md`）。
>
> 文档分工：**现行规划/计划**在 [`plans/`](plans/README.md)（编号规范
> v1.3 frozen，含顶层规划、顶层计划、决策台账与子项目计划）；**live 状态**
> 在 [`status/status.json`](status/status.json)；操作手册在 [`ops/`](ops/architecture.md)；
> 历史收口、证据与调试经验在 [`memory/`](memory/MEMORY.md)。
>
> **建议从这里开始：** [`project-map.md`](project-map.md) — 一页总图（社区/项目、发布场景、路线与状态、文档导航）。

## 1. 状态与计划

| 文档 | 用途 |
|---|---|
| [`project-map.md`](project-map.md) | 一页总图：社区/项目、发布场景、路线与状态、文档导航入口 |
| [`plans/README.md`](plans/README.md) | 计划体系入口：层级定义、模板、编号规范 v1.3（frozen）与计划注册表 |
| [`plans/roadmap.md`](plans/roadmap.md) | 顶层发布规划（`PLAN-REL`，proposed）：6 个场景、版本列车 `v0.1.0`→`v1.0.0`→`v2.0.0`、`REL-M0`–`REL-M23` |
| [`plans/master-plan.md`](plans/master-plan.md) | 顶层计划（`PLAN-MASTER`，proposed）：工作流、里程碑执行细节、验收门、依赖/风险与子计划映射 |
| [`plans/decisions.md`](plans/decisions.md) | 决策台账（`DEC-001`–`DEC-011`；全部已 decided；含旧→新编号映射） |
| [`plans/projects/dpu.md`](plans/projects/dpu.md) | DPU 子项目计划（`PLAN-DPU`）：Sapphire 代际路线与退出标准 |
| [`plans/projects/dpu-requirements.md`](plans/projects/dpu-requirements.md) | DPU 需求/方案背景（`PLAN-DPU-REQ`）：Corundum NIC + Sapphire DPU 需求 |
| [`plans/projects/arm-virt.md`](plans/projects/arm-virt.md) | ARM `aarch64-virt` 完整 QEMU ARM virt 功能平台计划（`PLAN-ARM-VIRT`，Step 1）：CPU `cortex-a72`/`neoverse-n1`/`neoverse-n2`/`max`、GICv2/v3/v4+ITS/LPI、PCIe/ECAM/highmem、SMMUv3、CXL/DIMM、512 CPU/highmem、OVMF/ACPI/AlmaLinux |
| [`plans/projects/arm-m6g.md`](plans/projects/arm-m6g.md) | ARM M6g.metal 完整对标计划（`PLAN-ARM-M6G`，Step 2 / v1.2.0）：Neoverse N1/Graviton2、64 核/256 GiB、NVMe/EBS、ENA（复用 Step 1 PCIe/ITS/LPI） |
| [`plans/projects/gpgpu.md`](plans/projects/gpgpu.md) | Sagora GPGPU 子项目计划（`PLAN-GPGPU`）：PCIe EP / 软件栈 / 70B 级多卡推理 / VRAM 导出 |
| [`plans/projects/riscv-virt.md`](plans/projects/riscv-virt.md) | RISC-V `riscv-virt` 完整 QEMU RISC-V virt 功能平台计划（`PLAN-RV-VIRT`，Step 1）：CPU `rv64`/`rv32`/`max`、AIA/APLIC/IMSIC、8 virtio-mmio、PCIe/ECAM/MMIO、fw_cfg/flash/UART/RTC、ACPI/DT、OpenSBI/Linux SMP |
| [`plans/projects/riscv-server.md`](plans/projects/riscv-server.md) | RISC-V Spinel 自定义 Server 计划（`PLAN-RVSRV`，Step 2 / v1.3.0）：多域/多 socket 拓扑、域间互联/内存窗口、专属设备（复用 Step 1） |
| [`plans/projects/rdma.md`](plans/projects/rdma.md) | RDMA 子项目计划（`PLAN-RDMA`）：原生 PCIe RDMA 网络 PF / GPUDirect / 多卡 |
| [`plans/projects/vcpu-execution.md`](plans/projects/vcpu-execution.md) | vCPU 执行架构 v1 落地计划（`PLAN-VCPU`，planned）：ISA 无关共享执行核心 + 薄 ISA 前端，阶段 `VCPU-S0`…`VCPU-S9` 与工作包、门禁（P1 单 hart 稳态计算超越或追平 QEMU、P0 启动/重复运行、P2 多 hart 扩展）与迁移策略；依据 [`architecture/vcpu-execution-architecture.md`](architecture/vcpu-execution-architecture.md) |
| [`status/status.json`](status/status.json) | **唯一手写 live 状态**：release、pinned refs、phases、focus |
| [`status/roadmap.md`](status/roadmap.md) | 统一路线图与阶段计划（顶部状态块由 `status.json` 生成） |
| [`status/coverage.md`](status/coverage.md) | 异构 SoC 覆盖矩阵与缺口优先级（A6 coverage gate 解析此文件） |
| [`memory/current-plan.md`](memory/current-plan.md) | 当前 active queue（顶部状态块生成；完整历史已归档） |
| [`memory/MEMORY.md`](memory/MEMORY.md) | 知识库索引：收口记录、调试经验、历史计划 |

## 2. 平台操作与参考

| 文档 | 用途 |
|---|---|
| [`ops/architecture.md`](ops/architecture.md) | dev-platform 仓库职责、目录结构、实例模型与构建缓存 |
| [`ops/build.md`](ops/build.md) | 构建、实例创建/运行/清理与 patch 操作手册 |
| [`ops/testing.md`](ops/testing.md) | 测试套件、benchmark、CI workflow 与诊断参数 |
| [`ops/container.md`](ops/container.md) | OCI / devcontainer 镜像 |
| [`ops/release.md`](ops/release.md) | 发布链、CLI/SDK env 资产与 SDK 布局契约（合并原 release/sdk-spec） |
| [`reference/vision.md`](reference/vision.md) | 项目初心与设计原则（项目宪章） |
| [`reference/ip-protection.md`](reference/ip-protection.md) | IP 保护策略草案（非法律意见） |
| [`architecture/vcpu-execution-architecture.md`](architecture/vcpu-execution-architecture.md) | vCPU 执行架构 v1（架构定稿、待落地；暂存 dev-platform，S0–S9 落实后迁移到模拟器仓库 `docs/architecture/`）：ISA 无关共享核心 + 薄 ISA 前端、超越 QEMU TCG 的性能目标与门禁、迁移阶段 S0–S9 |
| [`architecture/vcpu-contracts/README.md`](architecture/vcpu-contracts/README.md) | vCPU S0.1 契约冻结 v1（待评审）：[`ir.md`](architecture/vcpu-contracts/ir.md)、[`abi.md`](architecture/vcpu-contracts/abi.md)、[`tlb.md`](architecture/vcpu-contracts/tlb.md)、[`host-backend-hints.md`](architecture/vcpu-contracts/host-backend-hints.md)、[`conformance.md`](architecture/vcpu-contracts/conformance.md) 与 `vectors/` 机器可读 conformance 测试向量 |

## 3. 模拟器架构与设计文档

以下文档已迁移到模拟器仓库，按架构/设计/指南分类维护：

- 架构与核心契约：`rhetsim:docs/architecture/`（overview、layering、
  domain-execution-boundary-contract、ip-model、platform-model、
  component-kit-abi）
- 子系统设计决策：`rhetsim:docs/design/`（cpu、memory-dma-iommu、interrupt、
  hotplug、power-clock-reset、security、x86-kvm、control-plane、evidence、
  simulator-control-flow、cli-ux）
- 指南：`rhetsim:docs/guides/`（组件开发指南、应用场景手册、quick mode）
- 旧设计稿归档：`rhetsim:docs/archive/legacy/`

## 4. 历史、收口与经验

| 路径 | 用途 |
|---|---|
| [`memory/MEMORY.md`](memory/MEMORY.md) | 项目知识库索引（一行一条短 hook） |
| [`memory/current-plan.md`](memory/current-plan.md) | 当前执行队列 |
| [`reviews/2026-12-20-simulator-review.md`](reviews/2026-12-20-simulator-review.md) | 2026-12-20 模拟器源码评审报告（7 子系统 Critical/Major 清单） |
| [`reviews/2026-12-21-simulator-review.md`](reviews/2026-12-21-simulator-review.md) | 2026-12-21 模拟器源码评审报告（`a9536b15` 收口复核与遗留问题清单） |
| [`reviews/2026-12-22-simulator-review.md`](reviews/2026-12-22-simulator-review.md) | 2026-12-22 模拟器源码评审报告（`3c6c96fa` 复核与新一轮 Critical/High 清单） |
| [`reviews/2026-12-22-pluggability-architecture-review.md`](reviews/2026-12-22-pluggability-architecture-review.md) | 2026-12-22 积木架构与组件可插拔评审报告（`72cc7fb0`：Session IP 注册、插件 DMA/ABI、平台扩展与计划对齐） |
| [`reviews/2026-12-25-simulator-code-architecture-review-ds-flash.md`](reviews/2026-12-25-simulator-code-architecture-review-ds-flash.md) | 2026-12-25 模拟器代码与架构评审报告（`1b8b7c53`，ds-flash 戳：分层/组件/证据/CPU/插件与收敛清单） |
| [`reviews/2026-12-25-simulator-review-ds-pro.md`](reviews/2026-12-25-simulator-review-ds-pro.md) | 2026-12-25 模拟器源码评审报告（`1b8b7c53`，ds-pro：riscv-virt 核心与 EXT 外部适配器，Critical/High 与交叉评审补记） |
| [`memory/plans/`](memory/plans/) | 早期计划与草案（非规范性）；含 GPGPU ISA 设计输入（`PLAN-GPGPU-ISA`） |
| [`memory/archive/`](memory/archive/) | 归档流水、旧 roadmap/work-plan、被取代笔记；不参与链接检查 |

`docs/memory/` 是非规范性历史记录：收口、调试经验、实现限制与非显性事实；
架构/规范/设计以模拟器仓库文档为准，live 状态以 `docs/status/status.json`
为准。

## 5. 状态与校验规则

1. **状态单一来源**：只编辑 `docs/status/status.json`；不要手改生成块。
   `./run.sh status render` 会写入 `README.md`、
   `docs/status/roadmap.md` 与 `docs/memory/current-plan.md` 的状态块。
2. **设计文档不维护 live 状态**：实现范围、收口 digest、限制与门禁记录在
   `docs/memory/*.md` 或归档；设计文档在模拟器仓库维护。
3. **memory 规则**：一个文件一个主题/事实，带 frontmatter；计划/路线/愿景文档
   （`docs/memory/plans/*`，以及根目录文件名含 `plan`/`roadmap`/`vision`/
   `strategy` 且非 `review`/`current-plan` 的文档）必须有 `status`，取值
   `proposed / planned / active / completed / superseded / archived / parked`；
   review/closeout/调试笔记不强制。`docs/plans/**` 的计划文档（`README.md`/
   `decisions.md` 除外）同样必须有 `status` 与 `plan_id`（`PLAN-<AREA>[-<ROLE>]`）。
   `MEMORY.md` 只保留一行短 hook，所有非 archive memory 文档必须被索引，末尾
   状态标签若存在必须与 frontmatter 一致；过时或重复记录合并/归档到
   `memory/archive/` 或 `memory/plans/`，不保留重复正文。
4. **语言口径**：英文 `README.md` 是 GitHub 默认入口，与 `README.zh-CN.md`
   同步维护；内部计划、状态与知识库以中文文档为准；运行状态以
   `docs/status/status.json` 为准。
5. **维护检查**：`./run.sh status check` 校验状态块、pin-review latch、
   所有非 memory 文档在 `docs/README.md` 的索引覆盖，`README.md`、
   `README.zh-CN.md` 与 `docs/**/*.md`（`memory/archive` 除外）的相对链接，
   memory 索引覆盖/状态/标签一致性，计划文档 `plan_id` 格式/唯一性/
   `docs/plans/README.md` 注册表覆盖，以及（`repos/rhetsim` 存在时）
   `rhetsim:docs/...` 跨仓库引用存在性。跨仓库引用使用 `rhetsim:` /
   `rhetsim-dev-platform:` 前缀，不参与本地链接解析。

现行规划/计划的层级、模板、编号规范（v1.3 frozen）与计划注册表见
[`plans/README.md`](plans/README.md)；待决事项见
[`plans/decisions.md`](plans/decisions.md)；`memory/` 保留历史工作包、收口
记录与归档。

新增非 memory 文档时，请在本页登记并运行 `./run.sh status check`。
