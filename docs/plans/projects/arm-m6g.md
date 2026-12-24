---
name: arm-m6g-plan
plan_id: PLAN-ARM-M6G
description: "M6g.metal 完整对标计划（Step 2，REL-M15 / v1.2.0）：在完整 QEMU virt 的 PLAN-ARM-VIRT 之上对齐 Neoverse N1/Graviton2、64 核/256 GiB、NVMe/EBS、ENA 与 M6g.metal 设备/启动形态"
status: planned
metadata:
  type: project
---

# M6g.metal 完整对标计划（PLAN-ARM-M6G，Step 2 / REL-M15 / v1.2.0）

> 状态：**planned（草案）· 2026-12-25**。ARM server 两步走之 **Step 2**：
> 在 [`PLAN-ARM-VIRT`](arm-virt.md)（完整 QEMU ARM virt 平台 `aarch64-virt`，
> Step 1 / `REL-M8`）之上完整对标 AWS **M6g.metal / Graviton2**；Step 1 已
> 提供 PCIe/ECAM/MMIO/highmem、GICv2/v3/v4 + ITS/LPI、SMMUv3、CXL/DIMM
> 与 512 CPU/highmem 能力，Step 2 复用。
>
> **定位：** **`REL-M15` / v1.2.0**，不阻塞 v1.0 / `REL-M12`；前置为
> `PLAN-ARM-VIRT` 完成，前置决策为 [`DEC-006`](../decisions.md) 已
> `decided`（2026-12-25）。
> 发布/排期见 [`../roadmap.md`](../roadmap.md) 与
> [`../master-plan.md`](../master-plan.md)。
>
> 相关：`PLAN-ARM-VIRT`（[`arm-virt.md`](arm-virt.md)）、
> [`../decisions.md`](../decisions.md)、[`../README.md`](../README.md)。

## 1. 目标与范围

在 `aarch64-virt` 已完成完整 QEMU ARM virt 功能底座（OVMF + ACPI/DT +
fw_cfg + PSCI + GICv2/v3/v4 + ITS/LPI + PCIe/ECAM/highmem + SMMUv3 +
CXL/DIMM + 512 CPU/highmem + PL011/PL031/GPIO/virtio-mmio + AlmaLinux）之上，
补齐 M6g.metal / Graviton2 的功能形态，使 RhetSim `m6g-metal` 平台/实例与
真实 AWS M6g.metal 在**功能级**对齐：

- **Neoverse N1 / Graviton2 CPU profile**：复用 Step 1 的 `neoverse-n1`
  CPU profile（Armv8.2-A、MIDR/REVIDR/ID_AA64*）；Step 2 核对/补齐
  Graviton2/M6g 规格与 profile 差异；只宣告实际支持的 feature；
- **M6g.metal 平台与实例**：machine `m6g-metal`、SoC `graviton2`、CPU
  `neoverse-n1`；实例定义 `env/instances/M6g.metal/`；
- **64 核 / 256 GiB 规格**：复用 Step 1 highmem/512 CPU 能力，配置可表达
  并通过 manifest/ACPI MADT/GICR/内存布局验证；本机运行采用可运行小配置
  （例如 2 hart / 2 GiB），256 GiB 全量 `Vec<u8>` 分配限制需评估稀疏内存
  或保留规格参数；
- **复用 Step 1 完整 QEMU virt 能力**：PCIe root complex/ECAM/MMIO/PIO/
  highmem、GICv2/v3/v4 + ITS/LPI/GICv2M、SMMUv3、CXL fixed windows/root
  bridges、DIMM/NVDIFF 热插拔等；Step 2 仅在发现 M6g 特定缺口时补齐；
- **NVMe/EBS 功能存储路径**：标准 `nvme` 驱动；EBS-only 的 NVMe 语义
  （无本地 NVMe）；SPDK-like/内部存储后端；
- **ENA 功能网络模型**：最小 ENA 设备/驱动路径（范围在 S0 冻结）；
- **M6g ACPI/UEFI/设备拓扑**：在 ArmVirtQemu OVMF+ACPI 基础上扩展 M6g
  设备描述/拓扑与启动路径；guest Linux 使用 ACPI、不接收 DTB。

**明确不做/偏差（需在 S0 对照表固化）：**

- 不复制 AWS Nitro 系统固件、专有 ENA/EBS 实现、Nitro Enclaves/TPM/安全
  启动等 AWS 专有行为；
- 不建模真实 2.5 GHz 频率、CMN-600 mesh、L2/L3/DRAM 通道性能、64 lanes
  PCIe Gen4 物理通道/线速、Nitro 加密/压缩硬件加速等性能/时序细节；
- 不与 AWS 固件/驱动二进制兼容，不使用 AWS/NVIDIA 商标或专有固件；
- 不要求本机直接以 64 核/256 GiB 满配启动（配置/ACPI/布局验证 + 可运行
  小配置运行）。

## 2. 与真实 M6g.metal 的对照

| 项目 | 真实 M6g.metal / Graviton2 | Step 1 `aarch64-virt`（完整 QEMU virt） | Step 2 增量 |
|---|---|---|---|
| CPU | 64× Neoverse N1（Armv8.2-A，无 SMT） | `cortex-a72`/`neoverse-n1`/`neoverse-n2`/`max`（AArch64 CPU type） | 复用 Step 1 `neoverse-n1` profile；Graviton2/M6g 规格/平台与 64 核配置验证 |
| 内存 | 256 GiB DDR4，8 通道 | 完整 highmem/512 CPU 能力（QEMU virt 语义） | 64 核/256 GiB M6g 规格配置/ACPI/布局验证；稀疏内存评估 |
| 固件/启动 | UEFI-only，AWS Nitro 固件 + ACPI | ArmVirtQemu `QEMU_EFI.fd` + ACPI/DT + firmware-only DT | M6g UEFI/ACPI/设备拓扑扩展；不复制 Nitro 固件 |
| 存储 | EBS-only，NVMe 接口（无本地 NVMe） | virtio-blk/virtio-pci（完整 QEMU virt 设备） | NVMe/EBS 功能路径（标准 `nvme` 驱动） |
| 网络 | ENA 25 Gbps | 完整 QEMU virt 设备/PCIe 底座 | 最小 ENA 功能模型/驱动路径（S0 冻结范围） |
| PCIe | 64 lanes PCIe Gen4 | PCIe root complex/ECAM/MMIO/PIO/highmem + SMMUv3（Step 1 提供） | M6g 设备拓扑/规格对齐；复用 Step 1 PCIe/ITS |
| 中断 | GICv3 + ITS/LPI | GICv2/v3/v4 + ITS/LPI/GICv2M（Step 1 提供） | 复用 Step 1 GIC/ITS；M6g ACPI/DT 对齐 |
| 特权级 | HVM/Nitro，EL2/EL3 等 | 按 QEMU virt 提供 `neoverse-n2`/EL2/EL3/virtualization 所需路径 | 仍为功能抽象；Nitro 专有行为不复制，偏差需声明 |

## 3. 开发计划（`ARM-S0`–`ARM-S6`）

### ARM-S0：M6g.metal 对照与契约冻结（`REL-M15` 启动）

- 输出并评审 **M6g.metal 对照矩阵/偏差清单**（CPU/内存/固件/存储/网络/
  Nitro/性能）；核对 Step 1 完整 QEMU virt 能力中 M6g 需要复用的
  PCIe/ITS/LPI/highmem/SMMUv3/DIMM/CXL 缺口；
- 冻结：
  1. Neoverse N1/Graviton2/M6g.metal 命名与平台 manifest 字段；
  2. 64 核/256 GiB 配置验证口径（manifest/ACPI/GICR/内存布局；本机可运行
     配置）；
  3. M6g ACPI/UEFI/设备拓扑与需要从 Step 1 复用的 PCIe/ITS/LPI 部分；
  4. NVMe/EBS 与 ENA 功能模型边界（是否都在 S3/S4 纳入）；
  5. 明确 non-goals/偏差与合规口径（`DEC-011`）；
- 产出：M6g 契约文档、测试计划与验收矩阵。

### ARM-S1：Graviton2 / M6g 平台与实例（复用 Step 1 N1 profile）

- 复用 Step 1 `neoverse-n1` CPU profile（规范名/aliases/compatible/
  armv8.2-a/MIDR/ID 寄存器）；核对/补齐 Graviton2/M6g 规格差异；
- 新增 `platforms/cpu/server/m6g-metal/`（machine `m6g-metal`、board、
  SoC `graviton2`）与 `env/instances/M6g.metal/`；
- cpus/memory 配置展开：CPU units、GICv3 num_cpus/GICR、memory bus
  initiators、DRAM target size；至少验证小配置运行与 64 核配置的
  manifest/ACPI/GICR 展开；
- 验收：profile/描述符/MIDR/ID 单测；manifest flatten/validate；默认 profile
  与已有 ARM DTB 测试无回归。

### ARM-S2：M6g 设备/ACPI/DT 拓扑与 Step 1 PCIe/ITS 复用对齐

- 复用 Step 1 的 PCIe root complex/ECAM/MMIO/PIO/highmem、GICv2/v3/v4 +
  ITS/LPI/GICv2M、SMMUv3 等能力，核对 M6g 设备拓扑/ACPI MCFG/DSDT/DT
  描述差异并补齐 M6g 特定项；
- 如 Step 1 存在 M6g 所需缺口，列明并回补 `PLAN-ARM-VIRT`，不在 Step 2
  重复实现通用 PCIe/ITS；
- 验收：M6g PCIe 枚举/配置空间/BAR/MSI-X/FLR/IOMMU 回归；ACPI/DT 表随
  M6g 配置变化；静态门禁通过。

### ARM-S3：NVMe/EBS 与 ENA 功能模型

- NVMe emulation PF：标准 NVMe controller 类设备与 `nvme` 驱动；队列/
  命令/读写/错误路径/FLR；EBS-only（无本地 NVMe）语义；
- ENA 最小功能模型：设备发现、队列/DMA/中断与基本收发；按 S0 范围裁剪，
  不建模 AWS 专有性能/卸载细节；
- 验收：宿主驱动枚举与功能读写/收发测试；错误/边界/IOMMU 测试；evidence。

### ARM-S4：M6g.metal 启动/设备路径集成

- 在 OVMF + ACPI 路径下集成 M6g 设备拓扑、NVMe/ENA 与 Step 1 的
  PCIe/ITS/virtio 设备；
- 支持 AlmaLinux 10 aarch64 经 ACPI 启动到 userspace（guest 不接收 DTB）；
- 验证 2-hart 可运行配置、配置扩容（至少 64 核配置 manifest/ACPI/GICR
  展开；若本机可行则做更大 hart 启动）；PSCI 关机/复位；
- 验收：串口日志 OVMF/GRUB/Linux/ACPI/systemd；`lspci`/驱动 probe/`dmesg`
  干净；NVMe/ENA 功能测试；配置变化生效。

### ARM-S5：M6g.metal 验收与回归

- 自动化脚本（例如 `./run.sh test m6g-metal`）覆盖：
  - Neoverse N1/HW profile 与 MIDR/ID；
  - OVMF + ACPI + M6g 设备拓扑（复用 Step 1 PCIe/ITS/LPI/highmem）；
  - NVMe/EBS、ENA 功能路径；
  - 64 核/256 GiB 配置/布局验证与可运行小配置；
  - PSCI 关机/复位、IOMMU/DMA 隔离；
- 记录公开资产/镜像/模型/固件来源与 hash；证据包、已知限制与偏差清单；
- 验收作为 `REL-M15` / v1.2.0 M6g.metal 完整对标收口。

### ARM-S6：文档、合规与收口

- 更新平台/实例 README、`docs/ops/testing.md`、`docs/memory/` 收口记录；
- 复核命名/品牌/洁净室与资产来源（`DEC-011`）；
- 分批提交/pin，运行 fmt/clippy/workspace tests/架构门禁。

## 4. 验收标准汇总

- `PLAN-ARM-VIRT` 基础验收已通过（OVMF+ACPI+AlmaLinux+PSCI+GICv3）；
- `m6g-metal` 平台/实例可创建、构建、启动；CPU type `neoverse-n1`，
  MIDR/ID 与 profile 一致；SoC `graviton2`；
- 64 核/256 GiB 配置可在 manifest/ACPI/MADT/GICR/内存布局中正确展开；
  本机可运行配置启动到 AlmaLinux userspace（ACPI，无 guest DTB）；
- 复用 Step 1 的 PCIe root complex/ECAM/MMIO/highmem + GICv3 ITS/LPI +
  MSI-X 路由回归通过，M6g 设备拓扑/ACPI/DT 对齐；
- NVMe/EBS 与 ENA 功能路径按 S0 范围通过驱动 probe/功能测试；
- 2-hart/扩容配置、PSCI 关机/复位、IOMMU/DMA 隔离、回归绿；
- 明确记录与真实 M6g.metal/AWS Nitro 的偏差及不复制项。

## 5. 风险与待确认

1. **AWS Nitro 不可复刻**：固件/ENA/EBS 专有行为、安全启动/TPM 等不纳入；
   需在对外文档明确偏差，不宣称 AWS 兼容。
2. **64 核/256 GiB 资源**：全量 DRAM 分配限制；需稀疏内存/规格验证策略，
   避免本机不可运行配置阻塞验收。
3. **Step 1 能力复用缺口**：PCIe/ITS/LPI/SMMU/highmem 已由完整 QEMU virt
   Step 1 提供；Step 2 需在 S0 核对 M6g 设备拓扑/ACPI/DT 差异并回补 Step 1，
   避免重复实现与语义分歧。
4. **ENA/NVMe 范围**：需 S0 冻结最小功能子集，避免膨胀为专有驱动复刻。
5. **合规/命名**：M6g.metal/Amazon/Graviton 名称仅作参考画像；不使用 AWS/
   NVIDIA 商标或专有固件，按 `DEC-011` 复核。

## 6. 排期与依赖

- 前置：`PLAN-ARM-VIRT`（Step 1 / `REL-M8`）完成；`DEC-006` 决策。
- 本计划定位 **`REL-M15` / v1.2.0**，不阻塞 v1.0 / `REL-M12`。
- 跨项目：`PLAN-RVSRV` 共享非 x86 PCIe/ITS/endpoint attach 经验；Leo-Linux
  负责内核/镜像/驱动适配；RhetSim 提供 PCIe/ACPI/ITS/NVMe/ENA 组件底座。
