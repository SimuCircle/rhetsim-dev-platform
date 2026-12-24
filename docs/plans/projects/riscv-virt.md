---
name: riscv-virt-plan
plan_id: PLAN-RV-VIRT
description: "RISC-V QEMU virt 完整功能平台计划（Step 1，REL-M9 / v0.8.0）：QEMU RISC-V virt 地址布局/设备/机器选项 + CPU rv64/rv32/max（最多 512 CPU/4 sockets）+ CLINT/PLIC/AIA/APLIC/IMSIC + 8 virtio-mmio + PCIe/ECAM/MMIO + fw_cfg/flash/UART/RTC + ACPI/DT + OpenSBI/Linux SMP"
status: planned
metadata:
  type: project
---

# RISC-V `virt`：完整 QEMU RISC-V virt 功能平台计划（PLAN-RV-VIRT）

> 状态：**planned（草案）· 2026-12-25（按 `DEC-007`）**。RISC-V server
> 两步走之 **Step 1**：完整对齐 QEMU RISC-V `virt` 虚拟板功能规格；Step 2
> 自定义 Spinel server（[`riscv-server.md`](riscv-server.md)，`REL-M16` /
> v1.3.0，`DEC-008`）依赖本计划。
>
> **前置决策：** [`DEC-007`](../decisions.md) 已 `decided`（2026-12-25）：
> `riscv-virt` 对齐完整 QEMU RISC-V `virt` 功能规格，CPU type 为 `rv64` /
> `rv32` / `max`（RhetSim max）。
>
> 依据 [`../roadmap.md`](../roadmap.md)（`PLAN-REL`）与
> [`../master-plan.md`](../master-plan.md)（`PLAN-MASTER`）派生；对应
> `REL-M9` / v0.8.0（RISC-V server 基础）。相关：`PLAN-RVSRV`
> （[`riscv-server.md`](riscv-server.md)）、[`../decisions.md`](../decisions.md)、
> [`../README.md`](../README.md)。

## 1. 目标与范围

在 RhetSim 上实现 **`riscv-virt`**：完整对齐 QEMU RISC-V `virt` 虚拟板的
功能规格（以 `RV-VIRT-S0` 冻结的 QEMU 版本为准，建议当前 stable），包括
CPU/扩展、内存、中断/AIA、设备、PCIe/ECAM/MMIO、fw_cfg、flash、ACPI/DT、
OpenSBI/Linux SMP 与 machine options，并跑通 RISC-V Linux SMP 到 userspace。
**不是**只做最小 `riscv-virt` 子集，也不是移植 QEMU 源码。

**Step 1 范围：**

- **CPU 类型（AArch64 无 32-bit 问题；RISC-V 支持 RV32GC/RV64GC）**：
  - `rv64`（RV64GC，默认）；
  - `rv32`（RV32GC，QEMU RISC-V virt 32-bit 形态；具体扩展/验收在
    `RV-VIRT-S0` 冻结）；
  - `max`：**RhetSim max** = RhetSim RISC-V CPU 在构建时实现/验证的全部
    扩展/feature 集合（按构建/版本快照，S0 冻结 feature 清单/ID 行为；
    不承诺与 QEMU `max` 完全一致，除非完成逐项审计）；
  - 不纳入 KVM/HVF `host` CPU/加速；CPU 扩展按 type/属性配置，不虚报未实现
    extension；
- **规模**：最多 **512 个 RV32GC/RV64GC CPU**、最多 **4 sockets**；
  `-smp`/cpus/sockets 配置展开到 manifest/DT/ACPI；
- **地址布局/设备（完整 QEMU RISC-V virt 约定）**：
  - debug `0x0`、MROM `0x1000`、SiFive Test `0x100000`、Goldfish RTC
    `0x101000`；
  - CLINT `0x0200_0000`、ACLINT SSWI `0x02F0_0000`；
  - PCIe PIO `0x0300_0000`、SYS IOMMU `0x0301_0000`、platform bus
    `0x0400_0000`（32MB）；
  - PLIC/APLIC_M `0x0C00_0000`、APLIC_S `0x0D00_0000`；
  - NS16550 UART `0x1000_0000`、**8 个 virtio-mmio** `0x1000_1000` 起
    （8 × 4KB 槽位）、fw_cfg `0x1010_0000`（size `0x18`）；
  - flash（CFI NOR，2 banks）`0x2000_0000`；
  - IMSIC M `0x2400_0000` / IMSIC S `0x2800_0000`；
  - PCIe ECAM `0x3000_0000`（256 MB）、PCIe MMIO `0x4000_0000`（1 GB）+
    RV64 high PCIe MMIO（16 GB，基址随 RAM top）/RV32 `0x3_0000_0000`
    （4 GB）；
  - DRAM `0x8000_0000` 起（size 可配）；
- **中断/AIA**：CLINT 或 ACLINT（`aclint=on|off`）、PLIC、
  `aia=none|aplic|aplic-imsic`、`aia-guests`（最多 7 IMSIC guest）、
  PLIC/APLIC wired 与 IMSIC MSI/MSI-X 路由；默认 `aia=none`（PLIC）；
- **设备/能力**：通用 PCIe host bridge（ECAM/PIO/MMIO/high MMIO）、fw_cfg、
  CFI NOR flash 2 banks、NS16550 UART（1–2 个）、Goldfish RTC、SiFive Test、
  platform bus、可选 `riscv-iommu-sys`（`iommu-sys=on|off`，默认 off）、
  默认 CPU hypervisor 扩展（H）、`acpi=on|off|auto`（默认 on，生成 ACPI
  tables 到 `etc/acpi/rsdp`/`etc/acpi/tables`）与 DT 生成、QEMU `virt`
  machine options 语义；
- **启动/固件**：OpenSBI（`repos/opensbi`/公开资产）+ Linux SMP，可通过
  DT 或 ACPI 启动到 userspace/workload；支持 FW/DT/ACPI 注入与
  `platform_reference_dtb` 可选；
- **实例**：现有 `env/instances/riscv-virt/` 升级/扩展为完整 QEMU RISC-V
  virt 实例（保留 `riscv-virt` 名称，machine/profile 命名在 S0 冻结）。

**开放基线参照：** 以 **RISC-V Server Platform Specification 1.0**
（RVA23S64、AIA/IMSIC、IOMMU+RIMT、PCIe RC、RAS/RERI、UEFI+ACPI BRS-I、
Secure Boot/TPM 2.0、可管理性等）作为规范参照；`RV-VIRT-S0` 输出 QEMU
RISC-V virt 与 Server Platform 1.0 的差距清单（Step 1 以 QEMU virt 功能
规格为主，不宣称完整 Server Platform 1.0 合规，差距在 S0 记录并在 Step 2
`PLAN-RVSRV` 审计/补齐）。

**Step 1 明确不做：**

- 自定义 Spinel 多域/multi-socket server 拓扑、Spinel 平台/实例、域间互联
  /spinel 专属设备与 SMMU/NUMA/server 级虚拟化（Step 2 `PLAN-RVSRV` /
  `DEC-008`，`REL-M16` / v1.3.0）；
- KVM/HVF `host` CPU/硬件加速；QEMU 源码移植；
- 性能/周期/物理层签核（功能模拟器口径，但完整提供 QEMU RISC-V virt 的
  地址/设备/选项/ACPI/DT/中断/PCIe/AIA 等功能语义）。

## 2. 需求

### 2.1 平台与实例

- 扩展现有 `riscv-virt` 平台/实例（`env/instances/riscv-virt/`）以覆盖
  完整 QEMU RISC-V virt 配置；`platforms/cpu/server/riscv-virt/`（或现有
  `riscv-virt` 目录）分层 machine/board/soc 在 S0 冻结；
- 在 `simulator/rhetsim-manifest/src/data/embedded_platforms.rs` 登记/更新
  `riscv-virt` 分层入口，`arch = "riscv64"`（rv32 形态按 S0 确认）；
- CPU type `rv64`/`rv32`/`max` 的 profile/扩展/ID（mis a/misa 等）配置；
- 实例 `instance.toml` 支持 cpus/sockets/memory/CPU type/AIA/ACPI/aclint/
  iommu-sys 等 QEMU virt machine options。

### 2.2 CPU / 系统寄存器

- `rv64`（RV64GC）默认：补齐所需扩展/CSR/ID 寄存器与 feature 审计；
- `rv32`（RV32GC）：按 QEMU virt 32-bit 形态支持；具体扩展/CSR/地址
  宽度/启动链在 S0 冻结；
- `max`：RhetSim RISC-V CPU 已实现/验证的全部扩展集合（版本化 feature
  清单/ID 行为）；只宣告实际实现并验证的 feature；
- 支持默认 CPU 的 hypervisor 扩展（H）及相关 CSR/异常/中断行为；
- 按 cpus/sockets 配置展开 CPU units、hartid、CLINT/PLIC/APLIC/IMSIC
  上下文、ACPI MADT/DT CPU 节点。

### 2.3 内存/中断/总线/设备

- 完整 QEMU RISC-V virt 地址布局（见 §1 地址列表）；
- CLINT/ACLINT（`aclint=on|off`，TCG 语义）、PLIC、需支持
  `aia=none|aplic|aplic-imsic`（APLIC_M/APLIC_S、APLIC wired/MSI、
  IMSIC M/S、`aia-guests` 0–7、MSI/MSI-X 路由）；可配置 CPU 数下的
  PLIC/APLIC/IMSIC 资源空间；
- 8 个 virtio-mmio transport；PCIe host bridge/ECAM（256MB）/PIO/MMIO
  (1GB)/high MMIO（RV64 16GB / RV32 4GB）、MSI-X/MSI/INTx/FLR/IOMMU；
- fw_cfg MMIO（`0x1010_0000`，size `0x18`）：selector/directory/file 读写、
  ACPI/DT 注入；ACPI tables (`etc/acpi/rsdp`/`etc/acpi/tables`) 与 DTB
  生成按 QEMU virt 语义；
- CFI NOR flash（2 banks，`0x2000_0000`）、NS16550 UART、Goldfish RTC、
  SiFive Test、platform bus、1–2 UART、可选 `riscv-iommu-sys`
  （`iommu-sys=on|off`）；
- OpenSBI 固件、Linux SMP 启动链、ACPI/DT 双路径、PSCI/SBI 关机/复位。

### 2.4 dev-platform 侧

- 现有 `riscv-virt` 构建/运行脚本扩展：支持 sockets/cpus/memory/CPU
  type/AIA/ACPI/`aclint`/`iommu-sys` 等配置；
- OpenSBI/Linux/rootfs 资产获取与构建、可复现命令与证据；
- `instance-build/run` 支持 batch/日志/COW overlay 等现有机制；
- 文档与已知限制/支持矩阵。

## 3. 开发计划（`RV-VIRT-S0`–`RV-VIRT-S6`）

### RV-VIRT-S0：QEMU RISC-V virt 规格冻结与基线

- 冻结参考 QEMU 版本与 `virt` machine options/地址布局/设备规格；
- 冻结 CPU type/扩展策略：`rv64`（默认）、`rv32`、`max`（RhetSim max）
  的 feature 清单、ID/CSR、RV32 支持范围；
- 冻结 AIA（none/aplic/aplic-imsic）、ACPI 默认 on/DT 生成、SYS IOMMU 等
  的最小验收矩阵；
- 产出：RISC-V virt 规格对照表、CPU/AIA/ACPI feature 缺口清单、与
  RISC-V Server Platform 1.0 的差距清单、Spinel 差异输入清单。

### RV-VIRT-S1：平台/实例与配置骨架

- 更新 `riscv-virt` 平台/实例/embedded platform 登记；
- 配置 schema：cpus/sockets/memory/CPU type/AIA/ACPI/aclint/iommu-sys；
- 验收：`./run.sh create/build/validate riscv-virt` 骨架通过。

### RV-VIRT-S2：CPU（rv64 / rv32 / max）、H 扩展与配置展开

- 补齐/审计 rv64（RV64GC）、rv32（RV32GC）、max 的 profile/feature/ID；
- 实现默认 CPU hypervisor 扩展（H）及 CSR/异常/中断语义；
- 按 cpus/sockets 配置展开 hartid、PLIC/APLIC/IMSIC 上下文、MADT/DT 节点；
- 验收：CPU/CSR/feature/配置单测；现有 `riscv-virt` 回归不破坏。

### RV-VIRT-S3：CLINT/ACLINT + PLIC + AIA/APLIC/IMSIC + 平台设备

- CLINT/ACLINT、PLIC、APLIC_M/APLIC_S、IMSIC M/S、wired/MSI 路由、
  `aia=none|aplic|aplic-imsic`、`aia-guests`；
- 8 virtio-mmio、NS16550 UART、Goldfish RTC、SiFive Test、platform bus、
  fw_cfg、flash 2 banks；
- 验收：中断/AIA/MSI/设备/地址布局单测与 QEMU 对照。

### RV-VIRT-S4：PCIe/ECAM/MMIO/high + SYS IOMMU + ACPI/DT

- PCIe host bridge/ECAM/PIO/MMIO/high MMIO（RV64/RV32）、MSI-X/FLR/IOMMU；
- `riscv-iommu-sys`（可选/`iommu-sys`）平台设备；
- fw_cfg/Acpi/DT 生成：`etc/acpi/rsdp`/`etc/acpi/tables`、MADT/DSDT/
  MCFG/IORT 等按 QEMU virt 语义；`acpi=on|off|auto`；
- 验收：PCIe 枚举/MSI-X/FLR/IOMMU；ACPI/DT 表校验与配置变化。

### RV-VIRT-S5：OpenSBI → Linux SMP 启动集成

- OpenSBI + Linux SMP 经 DT/ACPI 启动到 userspace/workload；
- 验证 2-hart 默认、扩容 cpus/sockets、AIA 模式、PCIe 设备、ACPI/DT 路径；
- 验收：串口日志 OpenSBI/Linux SMP/userspace；SBI/关机/复位；配置生效。

### RV-VIRT-S6：完整 QEMU RISC-V virt 验收、回归与收口

- 自动化测试/脚本（例如 `./run.sh test riscv-virt`）覆盖 QEMU RISC-V virt
  规格对照逐项验收；
- 记录差异、已知限制、公开资产/证据；
- fmt、定向 clippy、workspace 测试与架构门禁；分批提交并 pin。

## 4. 验收标准

- `./run.sh create/build/start riscv-virt --batch` 可启动；
- QEMU RISC-V virt 规格对照表逐项通过（或明确记录差异）：
  - 地址布局/最大 512 CPU/4 sockets 配置；
  - CLINT/ACLINT、PLIC、AIA APLIC/IMSIC（none/aplic/aplic-imsic）、
    aia-guests；
  - 8 virtio-mmio、PCIe/ECAM/PIO/MMIO/high、fw_cfg、flash 2 banks、UART、
    RTC、SiFive Test、platform bus、SYS IOMMU；
  - ACPI（默认 on）/DT 生成、machine options；
- CPU type `rv64`（默认）、`rv32`、`max` 通过 profile/feature/ID 测试；
- OpenSBI + Linux SMP（DT/ACPI）到 userspace；harts/sockets/memory/AIA
  配置变化生效；
- 现有 `riscv-virt`/x86/ARM 回归全绿；无虚报 extension；证据归档。

## 5. 与自定义 Spinel / 其他计划的关系

- **`PLAN-RVSRV`（Step 2，`REL-M16` / v1.3.0 / `DEC-008`）**：在完整 QEMU RISC-V
  virt 基础上增加 Spinel 多域/多 socket 拓扑、域间互联/内存窗口、Spinel
  专属设备/执行语义与 evidence；复用 Step 1 AIA/IMSIC/PCIe/ACPI/DT/
  SYS IOMMU。
- **Leo-Linux**：OpenSBI/Linux 内核、rootfs/initramfs、驱动适配。
- **SimuCircle/RhetSim**：CPU/中断/AIA/PCIe/ACPI/DT/fw_cfg/证据底座；
  不引入平台层专有分支。

## 6. 风险与待确认

1. **完整 QEMU RISC-V virt 范围大**：AIA（APLIC/IMSIC）、PCIe/high MMIO、
   ACLINT、ACPI/DT、512 CPU/4 sockets、`riscv-iommu-sys` 等需分批实现；
   `REL-M9` / v0.8.0 估算按 `DEC-010` 执行。
2. **CPU 类型/扩展差距**：`rv64`/`rv32`/`max` 的扩展/CSR/H 扩展需逐项
   审计，不虚报；RV32 范围待 S0 明确。
3. **AIA 与 Linux/OpenSBI 兼容性**：APLIC/IMSIC 的 wired/MSI 路由与
   `aia-guests` 需与 Linux/OpenSBI 版本对齐。
4. **ACPI 与 DT 双路径**：QEMU RISC-V virt 默认 ACPI on；RhetSim 需生成
   RISC-V ACPI 表（MADT/DSDT/MCFG/IORT 等）并支持 DT。
5. **资源/性能**：512 CPU/大内存不能本机全量运行；配置/表展开验证 +
   可运行小配置；记录耗时预算。
6. **Server Platform 1.0 差距**：QEMU RISC-V virt 不等同完整 Server
   Platform 1.0（RAS/RERI、IOMMU/RIMT、PCIe RC/ACS/AER/DPC、BRS-I/TPM/
   Secure Boot/可管理性等）；S0 输出 gap 清单，Step 2 审计/补齐。

## 7. 排期与状态引用

- 对应 `REL-M9`（v0.8.0）；完整 QEMU RISC-V virt 范围大，按 `DEC-010` 执行；
  估算/依赖见 [`../master-plan.md`](../master-plan.md) §4。
- `PLAN-RVSRV`（Step 2）为 `REL-M16` / v1.3.0，不阻塞本计划与 v1.0.0。
- Live 状态只由 [`../../status/status.json`](../../status/status.json) 表达。
