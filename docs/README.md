# RhetSim 文档地图

> 这是 `docs/` 的唯一入口。文档按“规格/契约 → 产品与子系统决策 →
> 计划与 live 状态 → 操作发布 → 历史与经验”分层；live 状态只来自
> [`docs/status.json`](status.json)，收口与经验记录放在
> [`docs/memory/`](memory/)，均不是规范性文档。

## 1. 快速导航

- **第一次了解项目**：先读 [`vision.md`](vision.md)，再看
  [`architecture.md`](architecture.md) 与
  [`simulator-architecture.md`](simulator-architecture.md)。
- **查当前状态/下一步**：[`status.json`](status.json)、
  [`roadmap.md`](roadmap.md) 与
  [`current-plan.md`](memory/current-plan.md)。
- **写组件 / IP / 插件**：[`ip-model.md`](ip-model.md)、
  [`component-kit-abi.md`](component-kit-abi.md)、[`build.md`](build.md)。
- **构建、运行、发布**：[`build.md`](build.md)、
  [`container.md`](container.md)、[`release.md`](release.md)、
  [`sdk-spec.md`](sdk-spec.md)。
- **查设计决策**：第二节各子系统文档；文档冲突时以冻结契约/决策文档
  为准，实现状态说明不再写在设计文档正文中。

## 2. 文档分层

### 规格、契约与总体架构（稳定）

| 文档 | 用途 |
|---|---|
| [`vision.md`](vision.md) | 项目初心与设计原则（“宪法”） |
| [`architecture.md`](architecture.md) | dev-platform 仓库职责与目录结构 |
| [`layering.md`](layering.md) | 顶层层级、crate 边界、依赖方向与测试布局 |
| [`domain-execution-boundary-contract.md`](domain-execution-boundary-contract.md) | Domain / ExecutionScope / Boundary v1 冻结契约 |
| [`heterogeneous-soc-coverage.md`](heterogeneous-soc-coverage.md) | 异构 SoC 建模覆盖矩阵与缺口优先级 |
| [`simulator-architecture.md`](simulator-architecture.md) | 模拟器架构索引（主题 → 决策文档） |

### 产品与子系统决策（决策/规格记录）

| 文档 | 用途 |
|---|---|
| [`ip-model.md`](ip-model.md) | 组件即插件即 IP：生命周期、ABI、IP 交付包 |
| [`platform-model.md`](platform-model.md) | 两类用户、场景/实例模型与双通道 monitor |
| [`component-kit-abi.md`](component-kit-abi.md) | Component Kit ABI 边界与决策 |
| [`control-plane.md`](control-plane.md) | Monitor / Control Plane（Session、命令、事件） |
| [`cli-ux.md`](cli-ux.md) | CLI 人机接口决策与计划 |
| [`cpu-design.md`](cpu-design.md) | CPU 模型、执行契约与模块化收口 |
| [`hotplug-design.md`](hotplug-design.md) | 热插拔 H1/H2 语义、ready gate 与 root release |
| [`interrupt.md`](interrupt.md) | 中断、MSI/MSI-X、INTx 与 remap |
| [`memory-dma-iommu.md`](memory-dma-iommu.md) | Memory / DMA / IOMMU / 一致性 |
| [`power-clock-reset.md`](power-clock-reset.md) | Power / Clock / Reset 子系统 |
| [`security.md`](security.md) | world / 内存保护 / 设备隔离 |
| [`x86-kvm.md`](x86-kvm.md) | x86 host-driven KVM 设计决策 |
| [`evidence.md`](evidence.md) | Evidence / 可观测 / 门禁契约 |
| [`simulator-control-flow.md`](simulator-control-flow.md) | argv → Request → Provider → execute 控制流 |
| [`ip-protection.md`](ip-protection.md) | IP 保护策略草案（非法律意见） |

### 计划与 live 状态

| 文档 | 用途 |
|---|---|
| [`status.json`](status.json) | **唯一手写 live 状态**：release、pinned refs、phases、focus |
| [`roadmap.md`](roadmap.md) | 路线图与阶段状态（顶部状态块由 `status.json` 生成） |
| [`architecture-work-plan.md`](architecture-work-plan.md) | A0–A7 架构阶段范围、验收与依赖（状态块由 `status.json` 生成） |

### 操作与发布

| 文档 | 用途 |
|---|---|
| [`build.md`](build.md) | 构建、运行与调试操作手册 |
| [`container.md`](container.md) | OCI / devcontainer 镜像 |
| [`release.md`](release.md) | 发布链（CLI 与 SDK env 资产） |
| [`sdk-spec.md`](sdk-spec.md) | SDK 布局与发布契约 |

### 历史、收口与经验（非规范性）

| 路径 | 用途 |
|---|---|
| [`memory/MEMORY.md`](memory/MEMORY.md) | 项目知识库索引（一行一条短 hook） |
| [`memory/current-plan.md`](memory/current-plan.md) | 执行队列与历史收口流水（生成状态块见顶部） |
| [`memory/plans/`](memory/plans/) | 已归档计划与早期草案 |
| [`memory/`](memory/) | 收口记录、设计取舍、调试经验、非显性事实 |

## 3. 状态与权威性规则

1. **状态单一来源**：只编辑 `docs/status.json`；不要手改生成块。
   `./run.sh status render` 会写入 [`README.md`](../README.md)、
   [`docs/roadmap.md`](roadmap.md)、
   [`docs/architecture-work-plan.md`](architecture-work-plan.md) 与
   [`docs/memory/current-plan.md`](memory/current-plan.md) 的状态块。
2. **设计文档不维护 live 状态**：设计/决策文档只保留语义、契约与决策；
   实现范围、收口 digest、限制与门禁记录在 `docs/memory/*.md`，由设计
   文档末尾链接过去。阶段状态由 `status.json` 生成块表达。
3. **权威顺序**：冻结契约/决策文档 > 实现记录（memory）。实现与文档冲突
   时先修实现或走契约变更流程，不要把冲突藏进实现状态段落。
4. **memory 规则**：`docs/memory/` 一个文件记一个事实/主题，带 frontmatter；
   在 `MEMORY.md` 中只保留一行短 hook；过时或重复的记录更新/合并/归档到
   `memory/plans/`，不要新增同名快照。

## 4. 维护检查

`./run.sh status check`（已接入 smoke 与 closeout 门禁）会校验：

- 所有生成状态块与 `docs/status.json` 一致；
- `env/versions.toml` 的 pinned refs 已经过状态复核；
- 每个顶层 `docs/*.md` 都已在本索引中链接；
- `README.md` 与 `docs/**/*.md` 的内部相对链接都能解析。

新增顶层文档时，请同时在本页登记并运行 `./run.sh status check`。
