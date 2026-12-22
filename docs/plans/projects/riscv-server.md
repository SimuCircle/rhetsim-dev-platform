---
name: riscv-server-plan
plan_id: PLAN-RVSRV
description: "RISC-V server（Spinel）子项目计划：最小多域/多核参考平台、Linux SMP、启动/中断/内存/互联语义（对应 REL-M7）"
status: planned
metadata:
  type: project
---

# RISC-V server（Spinel）子项目计划（PLAN-RVSRV）

> 状态：**planned（草案）· 2026-12-22**。依据 [`../roadmap.md`](../roadmap.md)
> （`PLAN-REL`）与 [`../master-plan.md`](../master-plan.md)（`PLAN-MASTER`）
> 派生；对应 `REL-M7`（2028-03 示意），并为 `PLAN-ARM-M6G`（[`arm-m6g.md`](arm-m6g.md)）
> 之后的 server 线提供多域基线。
>
> **前置决策：** [`DEC-004`](../decisions.md)（Server 范围：ARM M6g 与 RISC-V
> Spinel 基线）待确认；拓扑/特性范围未确认前均为建议。
>
> 相关：`PLAN-ARM-M6G`（[`arm-m6g.md`](arm-m6g.md)）、
> [`../decisions.md`](../decisions.md)、[`../README.md`](../README.md)。

## 1. 目标与范围

构建 **Spinel** RISC-V server 参考平台：以最小多域/多核拓扑启动 Linux SMP
到 userspace，验证 Domain / ExecutionScope / Boundary 在 server 规模下的
组合，并产出可复现证据。

**建议的首版范围（待 `DEC-004` 冻结）：**

- 参考平台 `spinel` + dev-platform 实例；域定义（例如 2 个 domain/socket ×
  4 hart，具体按决策冻结）；
- 每域 CLINT/PLIC/时钟（per-domain clock），域间内存窗口与互联边界；
- 多域 boot sequencing（复用 Domain/ExecutionScope/Boundary、
  BootSequencer、ChannelBoundary）、多核 SMP 配置；
- 固件/引导：OpenSBI（+ U-Boot 如需要）→ Linux SMP → userspace →
  workload；设备树（DT）描述多核/内存/中断；ACPI 是否纳入由 `DEC-004` 定；
- 多域语义测试：启动顺序、域隔离、跨域通道/内存窗口、确定性或
  free-running 执行范围、证据包。

**明确后置（`DEC-004` 可决定是否升级）：** AIA（当前 CSR 明确 trap）、
H 扩展/EL2/EL3、SMMU、server 级虚拟化、NUMA 深化、ACPI、server 挂 PCIe
设备（见下）。

## 2. 现状与源码落点

- `env/instances/riscv-virt/`：当前只有 `riscv-virt` 2-hart 平台与
  distro/平台启动；PLIC/CLINT/Sstc 可用；AIA 未实现（CSR trap）；无 H 扩展/
  SMMU；`riscv-virt` 的 virtio-pci 路径未接通（文档要求用 virtio-mmio）。
- `repos/rhetsim/components/cpu/rhetsim-cpu-riscv/`：RISC-V CPU/JIT/MTTCG、
  profile、Sv39/Svnapot 等；`components/intc/rhetsim-intc-plic/`、
  `rhetsim-intc-clint/`；`foundation/rhetsim-fdt/`、`rhetsim-acpi/`。
- 通用 PCIe：`components/bus/rhetsim-bus-pci/` 提供 ECAM/MMIO/DT 与
  generic virtio-pci attach；但 `VirtioPciHost::attach_pcie_endpoint` 目前仅
  x86 KVM 实现，非 x86 挂 DPU/GPGPU endpoint 需补实现。
- 可复用：Domain/ExecutionScope/Boundary、BootSequencer、ChannelBoundary、
  DmaPort/TranslationDomain、Cpu-as-unit、`riscv-virt` 启动与测试脚本、
  evidence/checker。

## 3. 技术路线与契约

**待 `DEC-004` 冻结（RVSRV-S0）：**

- **参考拓扑**：domain/socket/hart 数量与分组、共享/独立资源模型、内存
  映射与域间窗口、互联/Boundary 类型（Fabric/Channel/Memory）、时钟域。
- **启动链**：OpenSBI（+ U-Boot?）→ Linux SMP 各域启动顺序、PowerControl/
  BootSequencer 步骤、DT（或 ACPI 若纳入）来源。
- **中断与执行语义**：各域 PLIC context/路由、跨域中断/通道语义、执行范围
  （Deterministic/FreeRunning）与确定性要求。
- **PCIe 范围（可选工作包）**：基线是否只用 virtio-mmio；`DEC-004` 若要求
  server 挂 PCIe 设备，则补 GIC/PLIC MSI 路由、通用 `VirtioPciHost` 实现与
  非 x86 `attach_pcie_endpoint`（可与 `PLAN-ARM-M6G` 共享）。
- **软件栈**：OpenSBI/Linux 构建与 DT/ACPI 生成、rootfs/initramfs、workload
  与回归脚本；内核适配归 Leo-Linux（公开源码/脚本）。

**平台与实例：**

- `platforms/cpu/server/spinel/`（machine/board/soc 分层）+
  `env/instances/spinel/`（或 `Spinel`，按现有实例命名规则定）；
- 平台声明 prerequisite：在
  `simulator/rhetsim-manifest/src/data/embedded_platforms.rs` 登记
  `spinel`（`arch = "riscv64"`，machine/board/soc/profile 分层；若需要
  quick preset 则同时在 `EMBEDDED_QUICK_PLATFORMS` 表登记入口），
  quick/default 解析由 manifest 表驱动，不在 control 层硬编码平台数据；
- 多核/多域配置由 manifest/instance 参数化，沿用 `status.json`/实例模型
  与 `./run.sh` 流程。

## 4. 里程碑与工作包

| 里程碑 | 对应 REL | 主要工作包 | 出口 |
|---|---|---|---|
| `RVSRV-S0` 契约冻结 | `REL-M0` | `DEC-004` 落档；拓扑/域/内存/中断/启动/DT(或 ACPI)/验收矩阵；PCIe 是否纳入 | 契约文档评审通过；manifest 能表达参考拓扑 |
| `RVSRV-S1` 平台与实例骨架 | `REL-M7` | `spinel` machine/board/soc、实例定义、DT/启动资产生成 | `./run.sh create/build spinel` 成功；manifest flatten/validate 通过 |
| `RVSRV-S2` 多核 SMP 启动 | `REL-M7` | 4–8 hart 配置、OpenSBI/U-Boot + Linux SMP 到 userspace、基础 workload | 串口日志到 init/userspace；SMP 上线；workload 结果正确 |
| `RVSRV-S3` 多域语义与边界 | `REL-M7` | 多域 boot sequence、域时钟/中断/内存窗口/Channel、边界隔离与证据 | 多域启动顺序正确；边界/隔离回归与证据包通过 |
| `RVSRV-S4` PCIe 可选工作包 | `REL-M7`（条件） | 仅 `DEC-004` 要求时：通用非 x86 PCIe host/endpoint attach、MSI 路由 | 与 `PLAN-ARM-M6G` 共享；未启用则标 Preview/Planned |
| `RVSRV-S5` 回归与发布硬化 | `REL-M8` | 自动化测试/脚本、文档、已知限制、支持矩阵 | 回归全绿+证据；场景 3 标为 Supported/Preview |

## 5. 验收标准与证据

- `./run.sh create spinel`、`./run.sh build spinel`、`--batch` 启动到
  userspace；串口日志包含 Linux version/init、SMP CPU 上线数量与 workload
  marker；
- 多域场景：各域按 BootSequencer 启动，域间内存窗口/通道/中断行为符合
  契约；确定性/free-running 模式按 `DEC-004`；
- 可选 PCIe：宿主/guest 枚举与设备 probe 成功（仅启用时）；
- 公开构建脚本/资产、CI、证据包、已知限制与 `Supported / Preview /
  Planned` 分级。

## 6. 跨项目接口与依赖

- `PLAN-ARM-M6G`（[`arm-m6g.md`](arm-m6g.md)）：先做 ARM server 模板；
  两者共用非 x86 PCIe host/ITS/端点 attach 工作包。
- 模拟器公共底座：CPU RISC-V、PLIC/CLINT、FDT/ACPI、Domain/Boundary/
  BootSequencer/Channel、`rhetsim-bus-pci`、DMA/IOMMU、evidence/checker。
- Leo-Linux：OpenSBI/U-Boot/Linux 内核配置、DT/ACPI 与 rootfs/initramfs。
- 若 `DEC-004` 纳入 PCIe：与 `PLAN-DPU`/`PLAN-GPGPU` 的 endpoint attach
  路径协同（非 x86 `VirtioPciHost`）。

## 7. 风险与缓解

| 风险 | 缓解 |
|---|---|
| server 范围膨胀（AIA/H/SMMU/虚拟化/ACPI） | `RVSRV-S0` 冻结最小多域基线，明确后置项；不阻塞 v1.0 |
| 多域拓扑和数据面语义未定 | `DEC-004` 拍板参考拓扑；先单域多核再扩多域；复用 Domain/Boundary 契约 |
| 非 x86 PCIe/ITS/endpoint attach 缺口 | 基线优先 virtio-mmio；PCIe 作为条件工作包或 Preview；与 `PLAN-ARM-M6G` 共用投入 |
| 固件/内核/DT 组合调试周期长 | 先复用 `riscv-virt` 已验证启动链；尽早跑通最小 SMP 再扩域 |
| 仿真速度/资源占用 | 首版 4–8 hart 可运行配置，规格参数留扩展；记录步数/时间预算 |

## 8. 排期与状态引用

- 里程碑映射：`RVSRV-S0`→`REL-M0`；`RVSRV-S1`–`S4`→`REL-M7`
  （2028-03 示意，6–10 周）；`RVSRV-S5`→`REL-M8`。
- 估算/依赖见 [`../master-plan.md`](../master-plan.md) §4；live 状态只由
  [`../../status/status.json`](../../status/status.json) 表达。
