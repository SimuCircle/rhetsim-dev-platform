---
name: arm-virt-plan
plan_id: PLAN-ARM-VIRT
description: "ARM aarch64-virt 完整 QEMU ARM virt 功能平台计划（Step 1，REL-M8 / v0.7.0）：完整地址布局/设备/machine options + CPU cortex-a72/neoverse-n1/neoverse-n2/max + ArmVirtQemu OVMF/ACPI + GICv2/v3/v4/ITS/LPI + PCIe/ECAM/highmem + SMMUv3 + CXL/DIMM hotplug + 512 CPU"
status: active
metadata:
  type: project
---

# aarch64-virt：完整 QEMU ARM virt 功能平台计划（PLAN-ARM-VIRT）

> 状态：**active（前期工作，2026-12-25 起；按 `DEC-005` 修订为完整 QEMU ARM
> virt）**。ARM server 两步走之 **Step 1**：完整实现 QEMU ARM `virt` 虚拟板
> 功能规格；Step 2 [`PLAN-ARM-M6G`](arm-m6g.md)（M6g.metal 完整对标，
> `REL-M15` / v1.2.0）依赖本计划。当前先执行前期工作：`ARM-VIRT-S0` 规格
> 冻结与探针，并细化 S2/S4 的 ARM 完整 MTTCG / 跨核内存序工作包（此前按
> D2-A 后置）。
>
> **前置决策：** [`DEC-005`](../decisions.md) 已 `decided`（2026-12-25）：
> `aarch64-virt` 对齐完整 QEMU ARM `virt` 功能规格，CPU 类型限定
> `cortex-a72` / `neoverse-n1`（N1） / `neoverse-n2`（N2） / `max`
> （RhetSim max）。M6g.metal 完整对标由 [`DEC-006`](../decisions.md)
> 另行决策（`REL-M15` / v1.2.0）。
>
> 依据 [`../roadmap.md`](../roadmap.md)（`PLAN-REL`）与
> [`../master-plan.md`](../master-plan.md)（`PLAN-MASTER`）派生；对应
> `REL-M8` / v0.7.0（ARM server 基础）。相关：`PLAN-ARM-M6G`
> （[`arm-m6g.md`](arm-m6g.md)）、[`../decisions.md`](../decisions.md)、
> [`../README.md`](../README.md)。

## 1. 目标与范围

在 RhetSim 上实现 **`aarch64-virt`**：完整对齐 QEMU ARM `virt` 虚拟板的
功能规格（以 `ARM-VIRT-S0` 冻结的 QEMU 版本为准，建议当前 stable），包括
地址布局、CPU/内存/highmem、GIC、PCIe/ECAM/MMIO、virtio-mmio、fw_cfg、
ACPI/DT、PSCI、机器选项与外设，并跑通 AlmaLinux 10 aarch64 到 userspace。
**不是**只做最小启动子集，也不是移植 QEMU 源码。

**Step 1 范围：**

- **CPU 类型（仅四种 AArch64 CPU）**：
  - `cortex-a72`（复用现有 ARM profile，默认）；
  - `neoverse-n1`（N1；按 QEMU `neoverse-n1` 模型 feature 集对齐，
    Armv8.2-A、MIDR/ID 寄存器等；M6g/Graviton2 在 Step 2 复用）；
  - `neoverse-n2`（N2；按 QEMU `neoverse-n2` 模型 feature 集对齐，
    Armv9.0-A、SVE/SVE2、MTE/BTI/PAuth/RAS、48-bit PA 等，`ARM-VIRT-S0`
    逐项审计 RhetSim 实现/补齐，不虚报未实现 feature）；
  - `max`：**RhetSim max** = RhetSim ARM CPU 在构建时实现/验证的全部 feature
    集合（无固定 MIDR/固定核心语义；`ARM-VIRT-S0` 冻结 feature 清单/ID
    寄存器/版本化行为；不承诺与 QEMU `max` 的 feature 完全一致，除非完成
    逐项审计）；
  - **不提供** QEMU 默认 32-bit `cortex-a15`；AArch64 guest 必须使用上述
    AArch64 CPU type（`instance.toml` 可显式指定，缺省推荐
    `cortex-a72`，绝不回退 32-bit）；
  - 不纳入 `cortex-a710`/`a64fx`/`host` 等其他 QEMU CPU type；
- **内存/地址布局（完整 QEMU ARM virt 约定）**：
  - flash `0x0000_0000`、RAM `0x4000_0000`；
  - **highmem**（RAM/ECAM/MMIO/redistributor 高地址区，`highmem`、
    `highmem-ecam`、`highmem-mmio`、`highmem-redists`、`compact-highmem`
    等 machine options 语义）；支持 >255 GB 与最高 **512 CPU**（GICv3 +
    highmem）；
  - GICv3 distributor `0x0800_0000`/redistributor `0x080a_0000`（及
    highmem redistributor 区）；
  - PL011 `0x0900_0000`、PL031 `0x0901_0000`、fw_cfg `0x0902_0000`
    （size `0x18`）、GPIO `0x0903_0000`；
  - **32 个 virtio-mmio transport**：`0x0a00_0000` 起，stride `0x200`；
  - platform bus `0x0c00_0000`（32 MB）；
  - PCIe root complex/ECAM/MMIO/PIO：legacy ECAM `0x3f00_0000`（16 MB）+
    highmem ECAM、PCIe MMIO `0x1000_0000` 起、PCIe PIO `0x3eff_0000`、
    highmem PCIe MMIO（默认 512 GB 窗口）；
  - CXL fixed memory windows/root bridges（按 QEMU virt 语义）；
  - hotpluggable DIMM/NVDIMM、可选 SMMUv3 IOMMU；
  - Generic Timer、PMU、flash/pflash、变量区。
- **中断控制器**：
  - GICv2（最多 8 CPU，GICv2M MSI controller）；
  - GICv3（ITS/LPI，PCIe MSI-X 需要；最多 512 CPU + highmem）；
  - GICv4（需 `virtualization=on`/EL2，最多 317 CPU）；
  - `gic-version=2|3|4`、`secure`、`mte`、`ras`、`virtualization` 等
    machine options 语义；
- **机器选项/配置**：cpus、memory、highmem、GIC 版本、CPU 类型、
  `secure`/`mte`/`ras`、DIMM/NVDIMM 热插拔、SMMUv3、CXL 等按 QEMU virt
  约定表达与展开；
- **启动/固件**：
  - EDK2 `ArmVirtQemu` 的 `QEMU_EFI.fd` + ACPI（fw_cfg MMIO 注入）；
  - 支持 QEMU virt 的 DT/ACPI 生成；guest Linux 可走 ACPI（firmware-only
    DT 允许仅给 OVMF，不传给 Linux）；
  - PSCI（HVC）启动/关机/复位；AlmaLinux 10 aarch64 qcow2 经 virtio-blk
    （virtio-mmio 或 virtio-pci 按 QEMU virt 语义均支持）。

**Step 1 明确不做：**

- 32-bit AArch32/`cortex-a15` 默认；KVM/HVF `host` CPU/硬件加速；QEMU
  源码移植；
- M6g.metal/Graviton2/Neoverse N1 专用 profile、64 核/256 GiB 规格验证、
  NVMe/EBS、ENA、AWS Nitro 固件/行为（Step 2 `PLAN-ARM-M6G` / `DEC-006`）；
- 性能/周期/物理层签核（功能模拟器口径，但完整提供 QEMU virt 的地址/
  设备/选项/ACPI/DT/中断/PCIe/SMMU/热插拔等功能语义）。

## 2. 需求

### 2.1 平台与实例

- 新增实例目录 `env/instances/aarch64-virt/`：`instance.toml`、
  `README.md`、必要的 `env.sh`；
- 模拟器新增 `platforms/cpu/server/aarch64-virt/`（machine/board/soc，
  名称在 `ARM-VIRT-S0` 冻结）；在
  `simulator/rhetsim-manifest/src/data/embedded_platforms.rs` 登记分层入口，
  `arch = "aarch64"`；
- CPU type 仅 `cortex-a72`、`neoverse-n1`、`neoverse-n2`、`max`
  （RhetSim max）；`cortex-a72` 复用现有 profile，`neoverse-n1` 新增
  Armv8.2-A profile/MIDR/ID 寄存器（供 M6g/Graviton2 复用），
  `neoverse-n2` 新增 Armv9.0-A profile/MIDR/ID 寄存器与 feature 实现，
  `max` 启用 RhetSim 已实现/验证的全部 feature（feature 清单版本化）；
  默认 profile 行为不回归。

### 2.2 CPU 与系统寄存器

- `cortex-a72`：补齐 profile/MIDR/ID 寄存器与所需 Armv8 功能，作为默认
  AArch64 CPU；
- `neoverse-n1`：按 QEMU `neoverse-n1` 模型实现 Armv8.2-A profile、
  MIDR/REVIDR/ID_AA64* 与所需 feature；作为 Step 2 M6g/Graviton2 的 CPU
  profile 基础；
- `neoverse-n2`：实现/Audit QEMU `neoverse-n2` 模型的 feature 集：
  - Armv9.0-A、MIDR/REVIDR/ID_AA64*；
  - SVE/SVE2、FP16/BF16/INT8 点积等（按 QEMU 模型对齐，S0 冻结实现边界）；
  - MTE/BTI/PAuth/RAS/48-bit PA 等；
  - EL2/EL3（GICv4/virtualization、PSCI、secure 等路径所需）；
  - 只宣告 RhetSim 实际实现并验证的 feature，偏差在 S0 对照表列明；
- `max`：定义/实现为 RhetSim max——启用 RhetSim ARM CPU 已实现并验证的
  全部 feature（feature 集合按构建/版本快照，ID 寄存器/DT/ACPI 如实反映）；
  它不是一个独立硬件核，不承诺与 QEMU `max` feature 完全一致，除非 S0
  逐项审计通过；
- 按 cpus 配置展开 CPU units、CPU affinity/MPIDR、GICR/GICC、ACPI MADT
  Processor/GIC 条目与 firmware 信息。

### 2.3 ACPI/DT、fw_cfg 与启动

- 复用 `foundation/rhetsim-acpi` 的容器/校验和/`firmware_layout()`；
  新增/扩展 AArch64 ACPI describer：
  - `FADT`、`MADT`（GICv2/v3/v4、ITS、GICC/GICD/GICR）、`GTDT`、`SPCR`、
    `DSDT`、`MCFG`（PCIe）、`IORT`（SMMUv3）等；
- 支持 QEMU virt 的 DT 生成（含 highmem/PCIe/GIC/ITS/SMMU/CXL/DIMM 节点）
  与 ACPI 模式；guest Linux 默认 ACPI（firmware-only DT 仅给 OVMF）；
- fw_cfg core + MMIO transport：selector/directory/signature/revision/file
  读写、大端格式；MMIO 基址 `0x0902_0000`、size `0x18`、data `+0x0`、
  selector `+0x8`；支持 QEMU fw_cfg 文件与 ACPI/DT 注入；
- OVMF：从 `repos/edk2` 构建 `ArmVirtPkg/ArmVirtQemu.dsc`（AARCH64 /
  RELEASE / GCC）的 `QEMU_EFI.fd`，缓存到
  `workspace/shared/firmware/ovmf-arm64/<build-id>/` 并生成 `manifest.txt`；
  flash/变量区映射按 ArmVirtQemu 约定。

### 2.4 中断/设备/总线

- GICv2/GICv3/GICv4；GICv3 distributor/redistributor legacy/highmem；
  ITS/LPI（MSI/MSI-X 路由）、GICv2M；`gic-version`/`secure`/
  `virtualization` 语义；
- PL011 UART `0x0900_0000`、PL031 RTC `0x0901_0000`、GPIO `0x0903_0000`、
  Generic Timer、PMU、platform bus `0x0c00_0000`；
- **32 个 virtio-mmio transport**（`0x0a00_0000` 起，stride `0x200`），
  支持 virtio-blk/net/console 等；
- PCIe root complex/ECAM/MMIO/PIO：
  - legacy ECAM `0x3f00_0000`（16 MB）+ highmem ECAM；
  - PCIe MMIO `0x1000_0000` 起、PCIe PIO `0x3eff_0000`；
  - highmem PCIe MMIO 窗口（默认 512 GB）；
  - PCIe config/BAR/MSI-X/MSI/INTx/FLR/IOMMU 语义；
- SMMUv3 IOMMU（可选/按 QEMU virt 选项）；CXL fixed memory windows/root
  bridges；hotpluggable DIMM/NVDIMM；flash/pflash 与变量区；
- PSCI（HVC）：`PSCI_VERSION`/`CPU_ON`/`CPU_OFF`/`AFFINITY_INFO`/
  `SYSTEM_OFF`/`SYSTEM_RESET` 等；按 EL2/EL3 支持情况实现虚拟化路径；
- 静态门禁：平台通用层不得出现 ARM 特定分支，通过通用服务/描述契约接线。

### 2.5 dev-platform 侧

- `scripts/build-arm64-ovmf.sh`：构建/缓存 `QEMU_EFI.fd` + `manifest.txt`；
- `env/instances/aarch64-virt/` 实例定义；
- `scripts/lib/common.sh` 注册 `aarch64-virt` profile；ACPI/OVMF 平台允许
  DTB 可选（不再强制 `platform_reference_dtb`）；
- `scripts/instance-build.sh` / `scripts/build-all.sh` 增加 ARM64
  distro/OVMF 构建分支；按 cpus/memory/highmem 等展开 manifest；
- `scripts/instance-run.sh` 支持 ARM64 distro 分支（qcow2 COW overlay、
  firmware/ACPI/磁盘启动、batch、logs）；
- 镜像：`AlmaLinux-10-GenericCloud-latest.aarch64.qcow2`；验收优先串口
  日志，需要登录时另配 cloud-init seed。

## 3. 开发计划（`ARM-VIRT-S0`–`ARM-VIRT-S6`）

### ARM-VIRT-S0：QEMU virt 规格冻结与探针

- 确定参照 QEMU 版本（建议当前 stable）与 `virt` machine 选项清单，
  输出完整对照表：地址布局、GICv2/v3/v4+ITS/LPI/GICv2M、PCIe/ECAM/MMIO/
  highmem/PIO、32 virtio-mmio、platform bus、fw_cfg、flash、SMMUv3、CXL、
  DIMM/NVDIFF 热插拔、512 CPU/highmem、`secure`/`mte`/`ras` 等；
- 冻结 CPU 类型策略：仅 `cortex-a72`、`neoverse-n1`、`neoverse-n2`、`max`
  （RhetSim max）；默认 `cortex-a72`，不提供 32-bit `cortex-a15`；
  `neoverse-n1`/`neoverse-n2` 与 `max` 的 feature 清单/RhetSim 实现差距与
  版本化规则；
- 试构建 `QEMU_EFI.fd`，确认 FD 布局/变量区/fw_cfg 文件/ACPI 注入；
- 产出：QEMU virt 规格对照表、CPU feature 缺口清单、M6g.metal 差异对照表
  （供 `PLAN-ARM-M6G`）、构建命令/依赖/表结构清单；冻结参考 QEMU 的多
  hart/MTTCG 相关 machine options/feature 与差异，作为 S2/S4 ARM 完整
  MTTCG 工作包输入。

### ARM-VIRT-S1：OVMF 固件资产与实例骨架

- 新增 `scripts/build-arm64-ovmf.sh`；构建/缓存 `QEMU_EFI.fd` + `manifest.txt`；
- 创建 `env/instances/aarch64-virt/`；`common.sh` 注册 profile；
  `instance-build/run` 添加骨架；
- 验收：`./run.sh create aarch64-virt` 成功；固件构建可重复、来源可追溯。

### ARM-VIRT-S2：CPU（cortex-a72 / neoverse-n1 / neoverse-n2 / max）与配置展开

- 补齐 `cortex-a72` profile/MIDR/ID；新增 `neoverse-n1`（Armv8.2-A
  profile/MIDR/ID，供 M6g 复用）；新增 `neoverse-n2`（Armv9.0-A、
  SVE/SVE2、MTE/BTI/PAuth/RAS、48-bit PA、EL2/EL3 等按 S0 清单）；实现
  `max`（RhetSim max feature 集合/版本化与 ID 寄存器行为）；
- 实现 `instance.toml`/manifest 的 cpus/memory/highmem/CPU type 配置展开；
- 支持 2-hart 默认、可配置至 QEMU virt 能力范围（GICv2 8 / GICv3 512 /
  GICv4 317；highmem 语义）；
- **ARM 完整 MTTCG / 跨核内存序工作包**（随本任务支持，D2-A defer 的
  backlog）：共享 `AtomicMonitor`/`fence_epoch`（monitor 提升到 foundation，
  RISC-V 保持 re-export 兼容）、解释器 store/LSE/CAS/独占 monitor 串行化与
  acquire/release 顺序、远端 icache 失效、JIT 内存序对齐、恢复
  `ArmMttcgHart`/`mttcg_hart` 能力、跨 hart litmus/stress 回归；完成并验证
  后解除 ARM CLI boot 执行测试 defer。建议提交拆分：shared monitor →
  interpreter memory ordering → JIT ordering → capability adapter →
  tests/CLI execution coverage（另加 platform closeout/pin）；
- 验收：profile/feature/MIDR/ID/配置展开单测；默认行为无回归；ARM MTTCG
  工作包按上述提交与 litmus/stress 门禁验收。

### ARM-VIRT-S3：ACPI/DT describer + fw_cfg MMIO

- 实现 AArch64 ACPI（FADT/MADT/GTDT/SPCR/DSDT/MCFG/IORT 等）与 QEMU virt
  DT 生成，随 cpus/memory/highmem/GIC/PCIe/ITS/SMMU/CXL 配置变化；
- 实现 fw_cfg core + MMIO transport（`0x0902_0000`）及 ACPI/DT 注入；
- 验收：表格校验/条目数/配置变化单测；fw_cfg signature/directory/文件读写；
  静态门禁通过。

### ARM-VIRT-S4：firmware boot + PSCI + GIC/平台设备

- ARM `BootProtocol` 支持 `QEMU_EFI.fd` flash 启动、firmware-only DT、
  ACPI/DT 启动模式；
- PSCI HVC（含 EL2/EL3/virtualization 所需路径）；
- 平台设备：PL011、PL031、GPIO、Generic Timer、PMU、flash/变量区、
  platform bus、32 virtio-mmio、GICv2/v3/v4 + ITS/LPI/GICv2M、highmem
  redistributor；
- 多 hart firmware boot/PSCI 与 ARM CLI 通用 boot 执行依赖 S2 的 ARM MTTCG
  工作包（`mttcg_hart` 恢复后解除 `tests/cli/arm_boot.rs` /
  `tests/cli/arm_linux_boot.rs` 的执行 defer）；
- 验收：PSCI/fw_cfg/GIC/ITS/LPI/highmem 单测；平台 manifest flatten/validate；
  多 hart MTTCG 启动与 CLI ARM boot 执行测试通过。

### ARM-VIRT-S5：PCIe/ECAM/highmem + SMMUv3 + CXL/DIMM + 启动集成

- PCIe root complex/ECAM/MMIO/PIO/highmem ECAM/MMIO、MSI-X/MSI/INTx、FLR、
  IOMMU 语义；CXL fixed memory windows/root bridges；hotpluggable
  DIMM/NVDIFF；SMMUv3；
- ACPI MCFG/IORT/DSDT 与 DT 节点随配置生成；
- `instance-build/run` 完整支持 `aarch64-virt`；AlmaLinux 10 aarch64 经
  OVMF+ACPI 启动到 userspace（virtio-blk，virtio-mmio/virtio-pci 均验证）；
  4/8/更大 CPU 配置及 highmem 配置测试（按本机资源选择可运行规模）；
- 验收：PCIe/ITS/MSI-X/SMMU/highmem/CXL/DIMM 回归；启动日志 OVMF/GRUB/
  Linux/ACPI/systemd；2-hart 及扩容配置通过；PSCI 关机/复位。

### ARM-VIRT-S6：完整 QEMU virt 验收、回归与收口

- 增加自动化测试/脚本（例如 `./run.sh test aarch64-virt` 或 batch 验收），
  覆盖 CPU（a72/N2）、GIC 版本、PCIe/ECAM/highmem/ITS/SMMU/CXL/DIMM、
  32 virtio-mmio、ACPI/DT、配置变化；
- 对照 QEMU ARM virt 规格逐项验收并记录差异；
- 更新 `docs/ops/testing.md`、实例/平台 README 与 `docs/memory/`；
- 运行 fmt、定向 clippy、workspace 测试与架构门禁；分批提交并 pin。

## 4. 验收标准

- `./run.sh create/build/start aarch64-virt --batch` 可启动；
- QEMU ARM virt 规格对照表逐项通过（或明确记录差异）：
  - 地址布局/高内存/32 virtio-mmio/platform bus；
  - GICv2/v3/v4、ITS/LPI、GICv2M、512 CPU 配置；
  - PCIe root complex/ECAM/MMIO/PIO/highmem、MSI-X/FLR/IOMMU；
  - SMMUv3、CXL fixed windows/root bridges、DIMM/NVDIFF 热插拔；
  - fw_cfg、flash/变量区、PL011/PL031/GPIO/Timer/PMU、PSCI；
- CPU `cortex-a72`（默认）、`neoverse-n1`、`neoverse-n2` 与 `max`
  （RhetSim max feature 集合）均通过 profile/feature/MIDR/ID 测试；不提供
  32-bit `cortex-a15` 默认；
- OVMF+ACPI 启动 AlmaLinux 10 aarch64 到 userspace；guest 走 ACPI（无
  guest DTB）；2-hart 与扩容/highmem 配置生效；
- 现有 ARM64 DTB 与 x86/RISC-V 回归全绿；公开资产/证据/已知偏差归档。

## 5. 与 M6g.metal / 其他计划的关系

- **`PLAN-ARM-M6G`（Step 2，`REL-M15` / v1.2.0）**：在完整 QEMU virt 的
  CPU/PCIe/ITS/LPI/highmem/512 CPU 能力之上增加 Neoverse N1/Graviton2、
  M6g.metal 规格与设备（NVMe/EBS、ENA、M6g UEFI/ACPI 拓扑、64 核/256 GiB
  规格验证等）；`DEC-006` 决策。
- **`PLAN-RVSRV`**：复用 ARM server 的 OVMF/ACPI/PCIe/ITS/启动经验，独立
  决策（`DEC-007`）。
- **Leo-Linux**：AlmaLinux/内核/OVMF/ACPI 适配。
- **SimuCircle/RhetSim**：ACPI/fw_cfg/PSCI/GIC/ITS/PCIe/SMMU/CXL/DIMM/
  virtio/evidence 底座；不引入平台层 ARM 特判。

## 6. 风险与待确认

1. **完整 QEMU virt 范围极大**：GICv4/EL2、SVE2/MTE/RAS、SMMUv3、CXL、
   DIMM 热插拔等都会显著增加工作量；`REL-M8` 6–10 周估算可能需要按
   `DEC-010` 重新评估。
2. **`neoverse-n1`/`neoverse-n2`/`max` feature 差距**：QEMU `neoverse-n1`
   为 Armv8.2-A，`neoverse-n2` 为 Armv9.0-A（SVE2/MTE/BTI/PAuth/RAS 等）；
   RhetSim 可能需补齐/如实列偏差，不能只换 MIDR。`max` 定义/版本化 RhetSim
   支持的全部 feature，与 QEMU `max` 的差异需在 S0 对照表说明。
3. **QEMU 版本差异**：highmem/ECAM/redistributor 布局随版本/选项变化；
   `ARM-VIRT-S0` 必须冻结参考 QEMU 版本与 machine options。
4. **资源/性能**：512 CPU/highmem/大内存不能本机全量运行；需配置/ACPI/
   DT 规模验证 + 可运行小配置。
5. **32-bit 默认移除**：QEMU `virt` 默认 `cortex-a15` 是 32-bit；本计划
   仅支持 `cortex-a72`/`neoverse-n1`/`neoverse-n2`/`max` AArch64，文档与
   配置校验需显式拒绝 32-bit。
6. **EDK2/镜像**：OVMF 构建依赖和 AlmaLinux cloud image 无密码登录需预留
   调试/验收方式。

## 7. 排期与状态引用

- 对应 `REL-M8`（v0.7.0）；完整 QEMU virt 范围较大，按 `DEC-010` 执行；
  估算/依赖见 [`../master-plan.md`](../master-plan.md) §4。
- `PLAN-ARM-M6G`（Step 2）为 `REL-M15` / v1.2.0，不阻塞本计划与 v1.0.0。
- Live 状态只由 [`../../status/status.json`](../../status/status.json) 表达。
