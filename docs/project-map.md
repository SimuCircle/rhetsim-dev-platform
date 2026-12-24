# RhetSim Project Map

> 一页看懂：RhetSim 是什么、谁在做什么、有哪些发布场景、现在走到哪、下一步去哪、各类问题该看哪份文档。
>
> **本页是导航，不是事实源。** 运行状态以 [`status.json`](status/status.json) 为准；技术规范以 `rhetsim:docs/INDEX.md` 为准；本页只负责把入口串起来。

## 1. 一句话定位

RhetSim 是面向异构 SoC 的虚拟原型/功能仿真平台：用可组合的 IP、声明式 Manifest 和统一执行/证据体系，在芯片就绪前跑真实固件、OS、驱动和加速器软件栈。当前阶段是**功能模拟器**；cycle-accurate/时序签核、性能建模和 FPGA 协同属于后续阶段。

- 初心与设计原则：[`reference/vision.md`](reference/vision.md)
- 架构/设计/指南（模拟器仓）：`rhetsim:docs/INDEX.md`

## 2. 生态结构：OpenFunTech 五社区与项目

| 社区 | 定位 | 主要项目 / 仓库 |
|---|---|---|
| **SimuCircle** | 仿真平台、虚拟原型与验证证据 | RhetSim（`rhetsim`、`rhetsim-dev-platform`、`rhetsim-software-dev-platform`、`cpu-model`） |
| **HetArch** | 异构 SoC 与 CPU 架构 | Spinel（RISC-V server CPU）；RISC-V + GPGPU 深度融合 CPU |
| **vFabricHub** | 互联与 I/O 虚拟化 | Sapphire DPU、Corundum NIC、原生 PCIe RDMA 网络 PF、NVMe/virtio emulation |
| **SagoraAI** | AI 芯片项目、工具与 SDK | Sagora GPGPU、AI 工具链 |
| **Leo-Linux** | Linux 内核、虚拟化与驱动 | `opensbi`、`linux`、`rhetsim-initramfs` 等组件仓库 |

> OpenFunTech 门户、社区品牌与外部链接见 `oft` 仓库 README（仓外）。
> simuverse 的公司/商业/早期规划文档为仓外资料（旧命名体系，当前不在 workspace）。

### 历史名 → 现行名

| 旧称 / 早期文档名 | 现行 |
|---|---|
| OmniSim | RhetSim |
| OmniSOC / HetWorld / SimWorld | SimuCircle |
| HetSoc | HetArch |
| LinkBay | vFabricHub |
| SageroAI | SagoraAI |
| HetVP / HetSim / HeteroVP | 早期商业/产品文档名，非现行仓库名 |
| OmniRTL / LeoLinuxOS / LeoVirt / SageroCA | simuverse 早期规划名，尚未按现行名落地 |

## 3. 发布场景地图（功能模拟器）

场景编号以此为准：**6 个发布场景（1–6），其中场景 6 含 6.1 / 6.2 / 6.3
（6.3 不是独立场景 7）**，与 [`plans/roadmap.md`](plans/roadmap.md) 一致。

| # | 场景 | 发布内容 / 验收口径 | 当前源码状态 | 目标里程碑 | 详细资料 |
|---|---|---|---|---|---|
| 1 | **x86-kvm** | OVMF + ACPI、virtio-pci、virtio-iommu、Linux/BusyBox 启动 | 可用（平台 `v0.4.1`） | 发布硬化 `REL-M8` | [`x86-kvm.md`](memory/x86-kvm.md)、`env/instances/x86-kvm/` |
| 2 | **RISC-V 嵌入式 AI（K230）** | C908 双核、Linux + RT-Smart、KPU/AI2D、最小 AI/媒体负载 | 可用（K1–K8，K4 门禁） | 资产公开化 `REL-M1` / `REL-M8` | [`k230-k4-closeout.md`](memory/k230-k4-closeout.md)、`env/instances/canmv-k230/` |
| 3 | **RISC-V server（riscv-virt → Spinel）** | **Step 1**：完整 QEMU RISC-V `virt` 功能规格（CPU `rv64`/`rv32`/`max`、最多 512 CPU/4 sockets、CLINT/ACLINT、PLIC/AIA APLIC/IMSIC、8 virtio-mmio、PCIe/ECAM/MMIO、fw_cfg/flash/UART/RTC、ACPI/DT、OpenSBI/Linux SMP）；**Step 2（post-v1.0）**：自定义 Spinel server（多域/多 socket 拓扑、域间互联/内存窗口、专属设备；复用 Step 1 AIA/PCIe/ACPI） | 未开始（目前仅 `riscv-virt` 2-hart；无完整 QEMU RISC-V virt/AIA/PCIe/ACPI；无 Spinel 平台） | Step 1 `REL-M7`；Step 2 post-v1.0 | [`riscv-virt.md`](plans/projects/riscv-virt.md)、[`riscv-server.md`](plans/projects/riscv-server.md) |
| 4 | **ARM server（aarch64-virt → M6g.metal）** | **Step 1**：完整 QEMU ARM `virt` 功能规格（地址布局/machine options、GICv2/v3/v4+ITS/LPI、32 virtio-mmio、PCIe/ECAM/MMIO/highmem、SMMUv3、CXL/DIMM、512 CPU/highmem、ACPI/DT、ArmVirtQemu OVMF+ACPI；CPU `cortex-a72`/`neoverse-n1`/`neoverse-n2`/`max`）；**Step 2（post-v1.0）**：M6g.metal 完整对标（复用 Step 1 `neoverse-n1`/PCIe/ITS/LPI，增加 Graviton2/M6g 平台、64 核/256 GiB、NVMe/EBS、ENA） | 部分（ARM64 Linux DTB boot 测试存在；无完整 QEMU ARM virt 平台；无 Graviton2/M6g 平台/NVMe/ENA） | Step 1 `REL-M6`；Step 2 post-v1.0 | [`arm-virt.md`](plans/projects/arm-virt.md)、[`arm-m6g.md`](plans/projects/arm-m6g.md) |
| 5 | **x86-kvm + Sapphire DPU** | **Gen1**：初始最小基线（Corundum NIC PF + virtio-net PF + virtio-blk PF + 内部 RISC-V 控制域，static PF）；**Gen2**：BlueField-2 严格 host-visible baseline（PCIe switch、RShim-like 管理 function、virtio-net/blk/NVMe emulation PF/VF、原生 PCIe RDMA 网络 PF + GPUDirect RDMA）；**Gen3**：BlueField-3 严格 host-visible baseline（post-v1.0：multi-host、virtio-fs、规模/e-switch/representor） | 部分（composite endpoint/内部 RISC-V 域/virtio-blk/SR-IOV VF 已有；无 Corundum NIC、无 virtio-net PF、无 Gen2 RDMA/GPUDirect/switch/管理） | `REL-M2–REL-M3`（Gen1）、`REL-M5`（Gen2）、post-v1.0（Gen3） | [`dpu.md`](plans/projects/dpu.md)、[`dpu-requirements.md`](plans/projects/dpu-requirements.md)、`env/instances/x86-kvm-dpu/` |
| 6 | **x86-kvm + Sagora GPGPU** | **6.1** 单卡 PCIe EP 功能闭环（驱动/队列/DMA/MSI-X/FLR）；**6.2** 驱动/运行时/编译器 + 70B 级开源大模型推理（多卡、短上下文短输出、仅推理）；**6.3** GPUDirect RDMA + 多卡（GPGPU + DPU） | 仅 host 侧功能/解析模型（无 PCIe function、无 driver、RV64I 整数 SIMT、无编译器/运行时/LLM） | `REL-M4`（6.1/6.2）、`REL-M5`（6.3） | [`gpgpu.md`](plans/projects/gpgpu.md)、[`rdma.md`](plans/projects/rdma.md)、`components/accel/rhetsim-gpgpu-sagora/`、`env/instances/x86-kvm-gpgpu/` |

## 4. 路线与状态：两个口径，不要混用

### 4.1 Live 状态（现在实际在做什么）

- 事实源：[`status.json`](status/status.json)（`./run.sh status render` 生成 [`status/roadmap.md`](status/roadmap.md)、[`memory/current-plan.md`](memory/current-plan.md) 与 README 状态块）。
- 当前快照：平台 `v0.4.1`，模拟器 pin `1b8b7c534b86`，focus = **Post-P7 收敛与深入（外部适配器 EXT-1/2/3 全部完成）**（A0–A7、5A/5B、CLI-UX、P0–P8 已收口；CXL/coherency 与外部适配器规格已完成，CXL 仅规格不实现；外部适配器 EXT-1–EXT-3 已全部实现（`rhetsim` `dev` `1b8b7c53`），含协议/传输/握手、窗口/IRQ 数据面、时间同步、evidence、`run_conformance` 套件与 CLI boot 同步钩子，真实 QEMU/SystemC/RTL bridge 实现按规格留在外部仓/后续；Scenario SDK `v0.0.1`（env 0.3.3）与 `v0.0.2`（env 0.3.4）已发布，v0.3.3 发布遗留项已实现，v0.3.4 已通过真实 `release.yml` `publish=true` 发布/复验（run 51476961806），software 默认同步 0.3.4，consumer workflow 已改用 `${{ github.actor }}`（software `26748db`），待凭据收尾）；`ARM-M6G` 与 `DPU-SAPPHIRE` 当前列为 planned backlog。

### 4.2 Release Roadmap（面向全场景发布的提案）

- 顶层规划：[`plans/roadmap.md`](plans/roadmap.md)（`PLAN-REL`，状态 `proposed`）；
  顶层计划：[`plans/master-plan.md`](plans/master-plan.md)（`PLAN-MASTER`）；
  决策台账：[`plans/decisions.md`](plans/decisions.md)（`DEC-001`–`DEC-008` 已 decided；`DEC-009`、`DEC-010` pending）。
- `REL-M0` 待确认决策 `DEC-009`、`DEC-010`；其余已决策；确认前不改变 `current-plan.md` 的 active queue。
- 里程碑速览：

| 里程碑 | 目标 | 发布列车（示意，1 主程+AI） |
|---|---|---|
| `REL-M0` | 契约冻结、发布地基（P3/P4/P7 已收口） | 2027-01 |
| `REL-M1` | 开发者预览：RISC-V virt + K230 + x86-kvm 黄金路径 | **v0.1**（2027-02） |
| `REL-M2–REL-M3` | Corundum NIC → DPU Gen1 最小基线（三 function + 内部 RISC-V 控制） | **v0.5**（2027-05） |
| `REL-M4` | Sagora GPGPU 6.1/6.2：PCIe EP + 驱动/运行时/编译器 + 70B 级开源大模型推理 | **v0.8**（2027-09/10） |
| `REL-M5` | DPU Gen2 BlueField-2 strict + 原生 PCIe RDMA 网络 PF / GPUDirect RDMA + 多卡（6.3） | **v0.9**（2027-12/2028-01） |
| `REL-M6–REL-M7` | ARM server Step 1 `aarch64-virt` + RISC-V server Step 1 `riscv-virt` | 2028-03 |
| `REL-M8` | 发布硬化、全场景 Supported/Preview/Planned 矩阵、v1.0 | **v1.0**（2028-Q2） |
| post-v1.0 | ARM M6g.metal 完整对标（Step 2，`PLAN-ARM-M6G` / `DEC-006`）+ RISC-V Spinel 自定义 Server（Step 2，`PLAN-RVSRV` / `DEC-008`），不阻塞 v1.0 | post-v1.0 |

### 两个口径怎么衔接

`plans/roadmap.md` 经 `REL-M0` 确认转为 `active` 后：`status.json` 跟踪
`REL-M*` 里程碑与当前 focus，`current-plan.md` 承接 active queue；
`plans/projects/{dpu,dpu-requirements,arm-virt,arm-m6g,gpgpu,riscv-virt,riscv-server,rdma}.md`
等作为子计划保留细节，并链回 `plans/master-plan.md` 的对应 `REL-M` 编号，
不各写一套退出标准。

## 5. 文档导航：按问题找入口

| 我想知道… | 看这里 |
|---|---|
| 为什么做这个项目、什么算做成 | [`reference/vision.md`](reference/vision.md) |
| 现在做什么、做到哪 | [`status.json`](status/status.json)、[`memory/current-plan.md`](memory/current-plan.md)、[`status/roadmap.md`](status/roadmap.md) |
| 全场景发布路线与里程碑 | [`plans/roadmap.md`](plans/roadmap.md)（顶层规划）+ [`plans/master-plan.md`](plans/master-plan.md)（顶层计划）+ [`plans/decisions.md`](plans/decisions.md)（DEC） |
| 子项目计划 | [`plans/README.md`](plans/README.md) 注册表：DPU [`dpu.md`](plans/projects/dpu.md)、ARM [`arm-virt.md`](plans/projects/arm-virt.md)/[`arm-m6g.md`](plans/projects/arm-m6g.md)、GPGPU [`gpgpu.md`](plans/projects/gpgpu.md)、RISC-V [`riscv-virt.md`](plans/projects/riscv-virt.md)/[`riscv-server.md`](plans/projects/riscv-server.md)、RDMA [`rdma.md`](plans/projects/rdma.md) |
| 计划分级、模板与编号规则 | [`plans/README.md`](plans/README.md) |
| 场景能力覆盖/缺口 | [`status/coverage.md`](status/coverage.md) |
| 架构契约与设计规范 | `rhetsim:docs/INDEX.md`（`architecture/`、`design/`） |
| 组件怎么写、快速模式 | `rhetsim:docs/guides/component-dev-guide.md`、`rhetsim:docs/guides/quick-mode.md` |
| 构建、运行、测试、发布、容器 | [`ops/build.md`](ops/build.md)、[`ops/testing.md`](ops/testing.md)、[`ops/release.md`](ops/release.md)、[`ops/container.md`](ops/container.md) |
| 历史评审、收口记录、调试经验 | [`memory/MEMORY.md`](memory/MEMORY.md)、[`reviews/`](reviews/)、[`memory/archive/`](memory/archive/) |
| 社区/品牌/外部资料 | `oft` 仓库（OpenFunTech 门户）；`.claude/skills/`（工作流 playbook） |

### 按角色读

- **新贡献者**：§1 → §3 → `reference/vision.md` → `rhetsim:docs/guides/component-dev-guide.md` → 模拟器仓 `CONTRIBUTING.md` / `docs/README.md`
- **组件/IP 作者**：`rhetsim:docs/guides/component-dev-guide.md` + `rhetsim:docs/architecture/component-kit-abi.md` + `rhetsim:docs/architecture/ip-model.md`
- **平台/实例用户**：§3 场景表 → `ops/build.md` → 对应 `env/instances/<name>/README.md` → `rhetsim:docs/guides/use-case-handbook.md`
- **评审/维护者**：`status.json` → `plans/roadmap.md` → `plans/master-plan.md` → `plans/decisions.md` → `status/coverage.md` → `memory/MEMORY.md` → `reviews/`
- **外部合作/社区**：§2 社区表 + 名称映射 → `oft` 仓库；商业/公司资料为仓外 simuverse 文档（旧名体系，非现行规范）

## 6. 维护规则

1. 本页只做导航，不复制退出标准/状态/契约正文；信息变化时改对应事实源并更新本页链接。
2. 事实源优先级：live 状态 → `docs/status/status.json`；发布规划/计划 → `docs/plans/roadmap.md`（`PLAN-REL`，确认后）/ `docs/plans/master-plan.md`（`PLAN-MASTER`）；决策 → `docs/plans/decisions.md`；能力覆盖 → `docs/status/coverage.md`；技术规范 → `rhetsim` 仓库 `docs/`。
3. 新增社区/场景/里程碑/重要文档时同步更新本页与 [`docs/README.md`](README.md)。
4. 修改后运行 `./run.sh status check`（链接与状态块校验）。
