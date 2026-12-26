---
name: riscv-server-plan
plan_id: PLAN-RVSRV
description: "RISC-V Spinel 自定义 Server 计划（Step 2，REL-M16 / v1.3.0）：在完整 QEMU RISC-V virt 基础上增加多域/多 socket 拓扑、域间互联/内存窗口、Spinel 平台/实例、自定义 server 设备与执行语义"
status: planned
metadata:
  type: project
---

# RISC-V Spinel 自定义 Server 计划（PLAN-RVSRV，Step 2 / REL-M16 / v1.3.0）

> 状态：**planned（草案）· 2026-12-25（按 RISC-V 两步拆分更新）**。
> RISC-V server 两步走之 **Step 2**：在 [`PLAN-RV-VIRT`](riscv-virt.md)
> （完整 QEMU RISC-V `virt` 功能平台，Step 1 / `REL-M9`）之上构建自定义
> **Spinel** RISC-V server。
>
> **定位：** **`REL-M16` / v1.3.0**，不阻塞 v1.0 / `REL-M12`；前置为
> `PLAN-RV-VIRT` 完成，前置决策为 [`DEC-008`](../decisions.md) 已
> `decided`（2026-12-25）。
> **开放合规基线：** 对照 **RISC-V Server Platform Specification 1.0**
> （RVA23S64、AIA/IMSIC、RISC-V IOMMU + RIMT、PCIe 6.0 RC/ACS/AER/DPC、
> RAS/RERI、UEFI+ACPI BRS-I、Secure Boot/TPM 2.0、可管理性）；Step 1
> QEMU virt 作为功能底座，合规差距在 `RVSRV-S0` 审计并补齐/列明偏差。
>
> 相关：`PLAN-RV-VIRT`（[`riscv-virt.md`](riscv-virt.md)）、
> [`../decisions.md`](../decisions.md)、[`../README.md`](../README.md)。

## 1. 目标与范围

构建 **Spinel** 自定义 RISC-V server 参考平台：复用 Step 1 完整 QEMU
RISC-V `virt` 的 CPU/AIA/PCIe/ACPI/DT/OpenSBI 能力，在其上实现自定义
server 的多域/多 socket 拓扑、域间互联与内存窗口、Spinel 平台/实例、
启动排序与 Spinel 专属设备/执行语义，并产出可复现证据。

**首版范围（待 `DEC-008` / `RVSRV-S0` 冻结）：**

- 参考平台 `spinel` + dev-platform 实例 `env/instances/spinel/`；
- 多 domain/socket 拓扑（建议 2 domain/socket × 4 hart，`RVSRV-S0` 冻结）；
- 每域 CLINT/PLIC/AIA/时钟（per-domain clock）、域间内存窗口与互联边界
  （复用 Domain/ExecutionScope/Boundary、ChannelBoundary）；
- 多域 BootSequencer：OpenSBI（+ U-Boot 如需要）→ Linux SMP 各域启动 →
  userspace → workload；DT/ACPI 复用 Step 1 能力；
- 执行范围：Deterministic / FreeRunning 语义与 evidence/checker；
- Spinel 自定义 server 专属拓扑/设备/配置与实例；
- 复用 Step 1：AIA APLIC/IMSIC、PLIC、CLINT/ACLINT、PCIe/ECAM/MMIO/high、
  ACPI/DT、fw_cfg、flash、8 virtio-mmio、可选 `riscv-iommu-sys` 等；
- **RISC-V Server Platform 1.0 开放合规基线**：对齐 RVA23S64、AIA/IMSIC
  （S-mode + VS-mode files）、RISC-V IOMMU + RIMT、PCIe 6.0 RC/ACS/AER/
  DPC、RAS/RERI、UEFI+ACPI BRS-I、Secure Boot/TPM 2.0、可管理性接口；
  Step 1 QEMU virt 与规范之间的差距在 `RVSRV-S0` 形成差距清单，按项补齐
  或在支持矩阵中如实列偏差；
- 明确后置/按需：SMMU 深化、NUMA 深化、server 级虚拟化；AIA/PCIe 基础
  已在 Step 1 提供，Step 2 只做 Spinel 定制/缺口回补。

**明确不做：**

- 不重复实现 QEMU RISC-V virt 的通用 CPU/AIA/PCIe/ACPI/DT 基础
  （由 `PLAN-RV-VIRT` 提供）；
- 不复刻 QEMU 源码；KVM/HVF `host` 加速不在目标；
- 性能/周期/物理层签核（功能模拟器口径）。

## 2. 现状与基础

- `PLAN-RV-VIRT`（Step 1）完成后提供：完整 QEMU RISC-V virt 地址布局、
  CPU `rv64`/`rv32`/`max`、CLINT/ACLINT、PLIC、AIA APLIC/IMSIC、
  8 virtio-mmio、PCIe/ECAM/MMIO/high、fw_cfg/flash/UART/RTC/SiFive Test、
  platform bus、ACPI/DT、OpenSBI/Linux SMP、可选 `riscv-iommu-sys`。
- 可复用底座：Domain/ExecutionScope/Boundary、BootSequencer、
  ChannelBoundary、DmaPort/TranslationDomain、Cpu-as-unit、
  `rhetsim-bus-pci`、evidence/checker。
- 现状：当前只有 `riscv-virt` 2-hart；Spinel 平台/实例/多域拓扑尚未实现
  （原计划中的 AIA/AIA 后置项已提升到 Step 1 完整 QEMU virt）。

## 3. 技术路线与契约

**在 `RVSRV-S0` 冻结（`DEC-008`）：**

- **参考拓扑**：domain/socket/hart 数量与分组、共享/独立资源模型、内存
  映射与域间窗口、互联/Boundary 类型（Fabric/Channel/Memory）、时钟域；
- **启动链**：OpenSBI（+ U-Boot?）→ Linux SMP 各域启动顺序、
  PowerControl/BootSequencer 步骤、DT/ACPI 来源（复用 Step 1）；
- **中断与执行语义**：各域 PLIC/AIA 上下文/路由、跨域中断/通道语义、
  Deterministic/FreeRunning 执行范围与确定性要求；
- **PCIe/AIA/ACPI 复用**：核对 Step 1 对 Spinel 多域拓扑的支持缺口
  （MSI/AIA/PCIe/ACPI/DT 多域描述），必要时回补 `PLAN-RV-VIRT`；
- **Spinel 自定义**：Spinel server 专属设备/资源、域间互联/转发、
  管理/遥测与配置项；
- **Server Platform 1.0 合规基线**：在 `RVSRV-S0` 输出 QEMU virt/Step 1
  与 Server Platform 1.0 的 gap 矩阵；按优先级补齐（AIA/IMSIC、IOMMU/
  RIMT、PCIe RC/ACS/AER/DPC、RAS/RERI、BRS-I UEFI+ACPI、TPM/Secure Boot、
  可管理性等），偏差在支持矩阵中如实声明；
- **CPU 浮点语义与软件浮点库**：引入 Berkeley SoftFloat 3e（BSD-3-Clause，
  与项目 Apache-2.0 兼容；不直接复制 QEMU `fpu/softfloat.c` 的混合许可
  代码），替换当前解释器/JIT 的宿主 FPU + libc `fenv` 路径；统一标量
  F/D、后续 Zfh 与向量 FP 的舍入模式（含 RMM）、NaN 规范化、tininess
  与异常标志，消除宿主架构差异和编译器重排隐患。`RVSRV-S0` 冻结支持
  范围、Rust 包装层/JIT 接入方式与许可证登记（`NOTICE`），随后在
  `rhetsim-cpu-riscv` 落地。
- **软件栈**：OpenSBI/Linux 构建与 DT/ACPI 生成、rootfs/initramfs、
  workload 与回归脚本；内核适配归 Leo-Linux。

**平台与实例：**

- `platforms/cpu/server/spinel/`（machine/board/soc 分层）+
  `env/instances/spinel/`；
- 在 `simulator/rhetsim-manifest/src/data/embedded_platforms.rs` 登记
  `spinel` 平台分层入口（machine/board/soc/profile）；
- 多核/多域配置由 manifest/instance 参数化，沿用 `status.json`/实例模型
  与 `./run.sh` 流程。

## 4. 里程碑与工作包（`RVSRV-S0`–`RVSRV-S5`）

| 里程碑 | 对应 REL | 主要工作包 | 出口 |
|---|---|---|---|
| `RVSRV-S0` 契约冻结 | v1.3.0 | `DEC-008` 落档；拓扑/域/内存/中断/启动/DT+ACPI/执行范围/验收矩阵；Step 1 复用缺口清单；RISC-V Server Platform 1.0 gap 矩阵 | 契约/对照评审通过；manifest 能表达参考拓扑；Server Platform 1.0 差距/补齐范围冻结 |
| `RVSRV-S1` 平台与实例骨架 | v1.3.0 | `spinel` machine/board/soc、实例定义、DT/ACPI/启动资产生成（复用 `PLAN-RV-VIRT`） | `./run.sh create/build spinel` 成功；manifest flatten/validate 通过 |
| `RVSRV-S2` 多核/多域 SMP 启动 | v1.3.0 | 多域/多 hart 配置、per-domain CLINT/PLIC/AIA/clock、OpenSBI/U-Boot + Linux SMP 到 userspace、基础 workload | 串口日志到 init/userspace；各域 SMP 上线；workload 结果正确 |
| `RVSRV-S3` 多域语义与边界 | v1.3.0 | 多域 BootSequencer、域时钟/中断/内存窗口/Channel/Fabric、边界隔离与证据 | 多域启动顺序正确；边界/隔离回归与证据包通过 |
| `RVSRV-S4` Spinel 自定义扩展与复用对齐 | v1.3.0 | Spinel 专属设备/拓扑/配置；核对 Step 1 AIA/PCIe/ACPI/DT/SYS IOMMU 多域复用；Server Platform 1.0 合规项补齐；缺口回补 `PLAN-RV-VIRT` | Spinel 扩展功能/回归通过；Server Platform 1.0 项按矩阵通过/声明偏差；Step 1 回补关闭 |
| `RVSRV-S5` 回归与发布硬化 | v1.3.0 | 自动化测试/脚本、文档、已知限制、支持矩阵、公开资产/证据 | 回归全绿+证据；场景 3 标为 Supported/Preview（`REL-M16` / v1.3.0） |

## 5. 验收标准与证据

- `./run.sh create spinel`、`./run.sh build spinel`、`--batch` 启动到
  userspace；串口日志包含 OpenSBI/Linux version/init、各域 SMP CPU 上线
  数量与 workload marker；
- 多域场景：各域按 BootSequencer 启动，域间内存窗口/通道/中断行为符合
  契约；Deterministic/FreeRunning 按 `DEC-008`/S0 冻结；
- 复用 Step 1 PCIe/AIA/ACPI/DT 能力通过多域回归（按启用配置）；
- 对照 RISC-V Server Platform Specification 1.0 的 gap 矩阵完成验收或
  如实声明偏差；
- 公开构建脚本/资产、CI、证据包、已知限制与 `Supported / Preview /
  Planned` 分级。

## 6. 跨项目接口与依赖

- `PLAN-RV-VIRT`（[`riscv-virt.md`](riscv-virt.md)）：Step 1 完整 QEMU
  RISC-V virt 底座；本计划必须复用其 CPU/AIA/PCIe/ACPI/DT 能力，缺口回补
  Step 1，不在 Step 2 重复实现。
- `PLAN-ARM-VIRT` / `PLAN-ARM-M6G`：共享非 x86 PCIe host/endpoint attach
  与 ACPI/DT 经验（注意 RISC-V 中断为 PLIC/APLIC/IMSIC，不是 GIC/ITS）。
- Leo-Linux：OpenSBI/U-Boot/Linux 内核配置、DT/ACPI 与 rootfs/initramfs。
- 模拟器公共底座：CPU RISC-V、PLIC/CLINT/AIA、FDT/ACPI、Domain/
  Boundary/BootSequencer/Channel、`rhetsim-bus-pci`、DMA/IOMMU、evidence。

## 7. 风险与缓解

| 风险 | 缓解 |
|---|---|
| 自定义 server 范围膨胀（SMMU/NUMA/虚拟化/多域 device） | `RVSRV-S0` 冻结最小多域基线，明确后置项；复用 Step 1，不在 Step 2 重复实现 |
| 多域拓扑/数据面语义未定 | `DEC-008`/`RVSRV-S0` 拍板参考拓扑；先单域多核再扩多域；复用 Domain/Boundary 契约 |
| Step 1 对多域支持缺口 | S0 列 Step 1 复用缺口清单；回补 `PLAN-RV-VIRT` 并回归 |
| AIA/PCIe/ACPI 多域路由差异 | 需求在 S0 按 QEMU RISC-V virt 语义冻结；多域 MSI/AIA/ACPI 定向测试 |
| Server Platform 1.0 合规差距 | S0 输出 gap 矩阵；优先补齐 AIA/IMSIC、IOMMU/RIMT、PCIe RC/ACS/AER/DPC、RAS/RERI、BRS-I/TPM 等；偏差在支持矩阵声明 |
| 宿主 FPU/fenv 跨宿主语义与编译重排风险 | RVSRV 引入 Berkeley SoftFloat 3e 软件浮点库统一舍入、NaN、tininess 与异常标志；不直接复制 QEMU 混合许可 `softfloat.c` |
| 固件/内核/DT/ACPI 组合调试周期长 | 先复用 Step 1 已验证 OpenSBI/Linux 启动链；尽早跑通最小 SMP 再扩域 |
| 仿真速度/资源占用 | 首版可运行配置，规格参数留扩展；记录步数/时间预算 |

## 8. 排期与状态引用

- Step 2 定位 **`REL-M16` / v1.3.0**，不阻塞 v1.0 / `REL-M12`；前置为
  `PLAN-RV-VIRT`（Step 1 / `REL-M9`）与 `DEC-008`。
- 估算/依赖见 [`../master-plan.md`](../master-plan.md) §4；live 状态只由
  [`../../status/status.json`](../../status/status.json) 表达。
