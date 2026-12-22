---
name: arm-m6g-plan
plan_id: PLAN-ARM-M6G
description: M6g.metal 实例与 ARM64 Graviton2/Neoverse N1 参考平台：统一 QEMU_EFI.fd、OVMF + ACPI、fw_cfg MMIO、PSCI 与 AlmaLinux 10 aarch64 qcow2 启动的需求、方案与开发计划
status: planned
metadata:
  type: project
---

# M6g.metal：ARM64 + OVMF + ACPI + AlmaLinux distro 需求、方案与开发计划

> 发布归属：对应顶层 [`roadmap.md`](../roadmap.md) 的 `REL-M6`（ARM
> server，先作模板再带 RISC-V server）；本文（`PLAN-ARM-M6G`）维护阶段
> `ARM-S0`–`ARM-S6` 的实现与验收标准，发布时间线见
> [`master-plan.md`](../master-plan.md)。

## 背景与目标

在 `rhetsim-dev-platform` 创建一个名为 `M6g.metal` 的实例/工作区，并在
`rhetsim` 模拟器的 `platforms/cpu/` 下按 AWS Graviton2 / M6g.metal
画像新增参考平台：

- 实例：`M6g.metal` → `env/instances/M6g.metal/`，通过
  `./run.sh create M6g.metal` 生成 `workspace/instances/M6g.metal/`
- machine：`m6g-metal`
- SoC：`graviton2`
- CPU type：`neoverse-n1`
- 启动：ARM64 OVMF（统一 `QEMU_EFI.fd`）+ ACPI，Linux guest 不使用 DTB
- Linux 发行版：`/home/leo/leo/file/img/AlmaLinux-10-GenericCloud-latest.aarch64.qcow2`
- CPU 数与内存可配置：先在 `instance.toml` 中配置，首版用较小可运行配置
  跑通（例如 2 hart），后续可扩到 M6g.metal 规格（64 vCPU / 256 GiB，受
  当前 DRAM 全量分配限制，256 GiB 不能直接在本机启动）

## 一、需求

### 1. 实例与参考平台

- dev-platform 新增实例定义：
  - `env/instances/M6g.metal/instance.toml`
  - `env/instances/M6g.metal/README.md`
  - 必要的 `env.sh`
- 模拟器新增参考平台：
  - `platforms/cpu/server/m6g-metal/machine.toml`（`name = "m6g-metal"`）
  - `platforms/cpu/server/m6g-metal/board.toml`（DRAM、UART、fw_cfg、
    flash、PCIe/virtio 等板级资源，指向 `soc/graviton2.toml`）
  - `platforms/cpu/server/m6g-metal/soc/graviton2.toml`
    （`name = "graviton2"`，CPU、GICv3、memory bus 等）
- 平台 profile 名称为 `m6g-metal`。
- 平台声明 prerequisite：在模拟器
  `simulator/rhetsim-manifest/src/data/embedded_platforms.rs` 注册
  `m6g-metal` / `graviton2` 分层入口（machine/board/soc/profile），
  `arch = "aarch64"`；manifest 的 `normalize_arch` 与
  `supported_arches` 已接受 `aarch64`（别名 `arm64`/`arm64-v8a`/
  `armv8`），后续新增平台只需按表登记并由 `machine.toml` 声明
  `arch = "aarch64"`，不在 control 层复制拓扑或资产。

### 2. CPU type：Neoverse N1

在 `components/cpu/rhetsim-cpu-arm/src/isa/profile.rs` 中增加
`ArmCpuType::NeoverseN1`：

- 规范名：`neoverse-n1`
- vendor：`Arm`
- compatible：`arm,neoverse-n1`
- architecture：`armv8.2-a`
- aliases：`n1`、`arm,neoverse-n1`
- 同步加入 `ALL`、`parse()`、`profile()`、`aliases()`、
  `profile_descriptors()`、class profiles 元数据与测试

补齐 CPU 识别寄存器差异（按 profile 初始化，而非所有 profile 共用一组值）：

- `MIDR_EL1` / `REVIDR_EL1`：Neoverse N1 使用 N1 的 MIDR（implementer
  `0x41`，part `0xD0C`，具体 variant/revision 取公开值，例如
  `0x410FD0C0`）
- `ID_AA64PFR0/1`、`ID_AA64DFR0`、`ID_AA64ISAR0/1/2`、
  `ID_AA64MMFR0/1/2` 等 `MRS` 可读识别寄存器按 profile 区分
- 只宣告仿真器实际支持的 feature，不虚报未实现的 SVE/EL2/PAC 等扩展
- 默认 profile 保持现有行为，避免破坏既有 ARM DTB 测试和 Linux 启动
- CPU 配置解析出的 profile 需传入 `ArmCpu` 并初始化 `SysRegFile`

### 3. Graviton2 SoC 与可配置项

- SoC 为 `graviton2`，CPU 单元为 `rhetsim-cpu-arm`，CPU type
  `neoverse-n1`
- **CPU 数可配置**：
  - 首版默认 2 hart 跑通 ARM64 Linux
  - 后续通过配置扩到 64 hart（M6g.metal 目标规格）
  - 按配置生成 CPU units，并同步 GICv3 `num_cpus`/GICR 空间、
    memory bus initiators、ACPI MADT/GICC/GICR 以及 firmware 平台信息
- **内存可配置**：
  - 配置入口先在 `env/instances/M6g.metal/instance.toml`（例如
    `[platform] cpus = 2`、`memory_mb = 2048`，最终字段名按现有风格确定）
  - 构建/启动时同步修改 DRAM unit 与 memory bus target size，
    ACPI/firmware 信息使用同一配置
  - 当前 `rhetsim-mem-dram` 使用完整 `Vec<u8>` 分配，256 GiB 不能直接
    作为本机运行配置；首版用可运行的小值，保留规格参数扩展能力

### 4. 启动链：OVMF + ACPI，Linux 不用 DTB

- BIOS/固件使用**统一的 ARM64 OVMF 镜像 `QEMU_EFI.fd`**：
  - 从 `repos/edk2` 源码构建：
    - `ArmVirtPkg/ArmVirtQemu.dsc`
    - `AARCH64`
    - `RELEASE`
    - `GCC`
  - EDK2 `ArmVirtQemu` 的原生产物是单个 `QEMU_EFI.fd`（默认 FD 3 MiB，
    内含 firmware volume 与变量存储区；按 ArmVirtQemu/QEMU 约定处理
    flash 布局/变量区）
  - 不使用分体 `AAVMF_CODE.fd` + `AAVMF_VARS.fd`（后续如需持久化 UEFI
    变量/pflash 语义再扩展）
- 启动链：

```text
rhetsim 加载 QEMU_EFI.fd（flash）
  → OVMF UEFI 初始化
  → OVMF 通过 fw_cfg 读取 etc/acpi/tables + etc/table-loader
  → OVMF 安装 ACPI 表
  → OVMF 发现 virtio-blk 上的 AlmaLinux ESP
  → GRUB / EFI stub 加载 AlmaLinux ARM64 内核
  → Linux 通过 ACPI 获取 CPU/GICv3/GTDT/SPCR/内存信息（不接收 DTB）
  → 挂载 qcow2 根文件系统并启动 userspace
  → PSCI 执行关机/复位
```

- AlmaLinux qcow2 作为 virtio-blk 磁盘挂载；运行时使用 COW overlay，
  基础镜像保持只读。
- **关键约束（待确认）**：原版 EDK2 `ArmVirtQemu` 固件内部在 UEFI 初始化
  阶段仍依赖一份 firmware-facing 的 FDT（`PcdDeviceTreeInitialBaseAddress =
  0x40000000`，用于发现内存、GIC、timer、PL011、fw_cfg、flash 等）。
  即使 Linux 最终完全使用 ACPI，固件阶段通常需要一个 firmware-only 最小 DT
  （不传给 Linux，不进入平台 guest DTB 路径）。如果要求连固件内部也完全
  不使用 DT，需要修改/重编 EDK2 ArmVirtQemu，工作量和风险明显更大。建议
  先确认是否采用 firmware-only DT 方案。

### 5. 需要补齐的模拟器能力

#### 5.1 ARM ACPI 表生成与注入

- 复用 `foundation/rhetsim-acpi` 的通用容器、校验和、`firmware_layout()`
  与 QEMU fw_cfg linker/loader 协议。
- `SystemDescriber` 契约已有 `SystemDescFormat::ACPI`；ARM CPU 目前只实现
  DTB describer，需要新增 AArch64 ACPI describer，至少生成：
  - `FADT`（hardware-reduced ACPI、ARM boot architecture flags、PSCI
    compliant/HVC）
  - `MADT`（GICv3 GICD / GICR / GICC 与 Processor 条目，随 CPU 数变化）
  - `GTDT`（Generic Timer）
  - `SPCR`（串口控制台）
  - `DSDT`（最小设备描述；若使用 virtio-pci 还需 PCIe 根桥）
  - `RSDP`/`RSDT`/`XSDT` 由 `rhetsim-acpi` 容器生成
- 通过 `rhetsim-acpi::firmware_layout()` 生成：
  - `etc/acpi/tables`
  - `etc/table-loader`
  并注入平台 fw_cfg。

#### 5.2 fw_cfg 支持

当前 fw_cfg 仅是 x86 专用 PIO 实现
（`components/cpu/rhetsim-cpu-x86/src/fwcfg.rs`，端口 `0x510/0x511`）。
ARM/QEMU virt 使用 MMIO fw_cfg，需要新增通用支持：

- fw_cfg core：
  - selector/directory/signature/revision/file 读写
  - QEMU fw_cfg 整数大端格式
  - 文件至少包括 `etc/acpi/tables`、`etc/table-loader`；可选
    `etc/system-states`、`bootorder` 等
- MMIO transport（ARM QEMU virt 约定）：
  - 基址 `0x0902_0000`
  - data 寄存器 8 字节（偏移 `+0x0`）
  - selector 寄存器 16-bit 大端（偏移 `+0x8`）
  - 可选 DMA 寄存器在 `+0x10`；首版可以不宣告 DMA feature，OVMF 会回退
    到 selector/data MMIO 慢路径
  - 支持 OVMF `QemuFwCfgMmioPeiLib`/`QemuFwCfgMmioDxeLib` 的探测
    （selector 0 读 `"QEMU"` signature、selector 1 读 revision、
    selector `0x19` 读目录）
- 建议将其做成通用组件/foundation 模块（例如提取 fw_cfg core 到通用
  组件，x86 PIO 与 ARM MMIO 共用 core），并暴露启动阶段文件注入接口。
- 在平台启动准备阶段（vCPU 启动前）把 ACPI 文件写入 fw_cfg；注意架构
  门禁要求平台通用层不得出现 ARM 特定类型/kind 分支，应通过通用服务/
  描述契约接线。

#### 5.3 PSCI

- ACPI 下 ARM SMP、关机、复位依赖 PSCI，不能使用 DTB spin-table。
- 至少实现：
  - `PSCI_VERSION`
  - `CPU_ON`
  - `CPU_OFF`
  - `AFFINITY_INFO`
  - `SYSTEM_OFF`
  - `SYSTEM_RESET`
- 建议使用 HVC conduit，并在 FADT 的 ARM boot architecture flags 和
  firmware-only DT 的 `psci` 节点中保持一致。
- secondary hart 初始处于等待 PSCI `CPU_ON` 状态；由 OVMF/Linux 通过
  PSCI 启动，不再通过 spin-table mailbox 唤醒。
- `SYSTEM_OFF`/`SYSTEM_RESET` 接入平台 ShutdownSink/reboot 机制。
- 当前 ARM CPU 只实现 EL0/EL1、无 EL2/EL3；首版在 HVC 指令路径中仿真
  PSCI，不要求新增 EL2。

#### 5.4 OVMF 启动与平台设备

- ARM CPU `BootProtocol` 增加 firmware/OVMF 启动路径：
  - 加载 `QEMU_EFI.fd` 到 flash 区域（FD 起始地址按 `ArmVirtQemu` 约定）
  - 从固件复位向量开始执行（AArch64 FD 偏移 0 处跳转到 0x1000）
  - 支持无 guest DTB 的 ACPI 启动模式
  - firmware-only DT（如需）由启动路径提供，仅给 OVMF，不传给 Linux
- 固件 flash/变量区：
  - 统一 `QEMU_EFI.fd` 内含代码和变量区；需要映射 flash/可写变量存储
    （运行时副本，避免污染缓存资产）
- 平台设备补齐（按 OVMF 实际需求最小化实现）：
  - **PL011 UART**：ArmVirtQemu 默认 SerialPortLib 为 PL011
    （QEMU virt 典型地址 `0x0900_0000`）；当前平台只有 8250 UART，需要
    新增 PL011 模型或扩展 UART 组件支持 PL011
  - **GICv3**：与 ACPI MADT/固件 DT 中 GICD/GICR 地址、CPU 数一致
  - **Generic Timer**
  - **fw_cfg MMIO**（见 5.2）
  - **flash/变量区**（见上）
  - **PL031 RTC**（ArmVirtQemu 默认包含 RTC driver，按需提供）
  - **virtio-blk 启动盘传输**：`virtio-pci`（复用现有 PCIe host/
    virtio-blk-pci 能力）或 `virtio-mmio`（QEMU virt 常见），阶段 0
    结合 OVMF 与 AlmaLinux 镜像确认后选定
  - **PCIe 根桥/ECAM/DSDT/MCFG**（若选择 virtio-pci）

### 6. dev-platform 侧需要补齐的能力

- 新增 ARM64 OVMF 构建脚本（例如 `scripts/build-arm64-ovmf.sh`）：
  - 从 `repos/edk2` 构建 `ArmVirtPkg/ArmVirtQemu.dsc` 的 AARCH64
    RELEASE GCC 固件
  - 缓存到 `workspace/shared/firmware/ovmf-arm64/<build-id>/QEMU_EFI.fd`
  - 生成 `manifest.txt`（edk2 源码版本、构建参数、工具链、sha256）
  - 记录/检查依赖：EDK2 BaseTools、iasl、Python、AARCH64 交叉工具链
- 实例定义 `env/instances/M6g.metal/`：
  - `instance.toml` 配置 `[platform] profile = "m6g-metal"`、
    `cpus`、`memory_mb`，以及 `[distro] image`、`firmware` 等
  - `README.md` 说明启动方式、默认配置、镜像与固件路径
- `scripts/lib/common.sh`：
  - 注册 `m6g-metal` profile → `platforms/cpu/server/m6g-metal`
  - 让 ACPI/OVMF 平台的 DTB 为可选（不再强制解析
    `platform_reference_dtb`）
  - 读取实例 cpus/memory 配置
- `scripts/instance-build.sh` / `scripts/build-all.sh`：
  - 增加 ARM64 distro/OVMF 实例构建分支，不构建 OpenSBI/RISC-V 内核
  - 按 `instance.toml` 的 cpus/memory 生成/flatten `m6g-metal` 平台
    manifest（CPU units 数、GICv3 配置、memory bus、DRAM 大小）
  - 准备/缓存 ARM64 OVMF 固件
- `scripts/instance-run.sh`：
  - 增加 ARM64 distro 分支：
    - 使用 `instance_stage_distro_image` 为 qcow2 创建 COW overlay
    - 生成运行 manifest（firmware、virtio-blk disk、cpus、memory、
      ACPI/OVMF 启动配置）
    - 启动 `rhetsim`，支持 `--batch`、日志目录、run session 等现有机制
- 镜像与 cloud-init：
  - `[distro] image = "/home/leo/leo/file/img/AlmaLinux-10-GenericCloud-latest.aarch64.qcow2"`
  - 默认 cloud image 无默认密码；验收可优先通过串口日志，登录验收如需
    使用 cloud-init seed 另行配置

## 二、总体方案

### 1. 启动与数据流

```text
env/instances/M6g.metal/instance.toml
  ├─ profile = m6g-metal / cpus / memory_mb
  ├─ distro image = AlmaLinux-10-GenericCloud-latest.aarch64.qcow2
  └─ firmware = QEMU_EFI.fd
        ↓ instance-build/run
  按 cpus/memory 生成 m6g-metal/Graviton2 flat manifest
        ↓
  SystemDescriber::ACPI 生成 ACPI table set
        ↓ rhetsim-acpi::firmware_layout()
  etc/acpi/tables + etc/table-loader
        ↓
  注入 ARM fw_cfg MMIO (0x0902_0000)
        ↓
  加载 QEMU_EFI.fd + firmware-only DT + flash/vars
        ↓
  OVMF 启动 → AcpiPlatformDxe 读取 fw_cfg → 安装 ACPI
        ↓
  OVMF 发现 virtio-blk ESP → GRUB/EFI stub → AlmaLinux ARM64 kernel
        ↓
  Linux 使用 ACPI（无 DTB）→ userspace → PSCI SYSTEM_OFF
```

### 2. 模拟器分层改动

- `components/cpu/rhetsim-cpu-arm`：
  - `isa/profile.rs`：Neoverse N1 profile 与 MIDR/ID 寄存器配置
  - `system/acpi.rs`：AArch64 ACPI describer（FADT/MADT/GTDT/SPCR/DSDT）
  - `system/boot.rs`：OVMF firmware 启动、ACPI 模式、无 guest DTB
  - `machine/`：PSCI HVC 处理、CPU_ON 启动 secondary、SYSTEM_OFF/RESET
    接入平台 ShutdownSink/reboot
- `components/intc/rhetsim-intc-gicv3`：
  - 与 ACPI MADT / firmware DT 的 GICD/GICR/GICC 地址及 CPU 数一致
- 新增/通用组件：
  - fw_cfg core + MMIO transport 组件
  - 启动阶段 ACPI 文件注入接口（通用服务，避免平台层 ARM 特判）
  - PL011 UART 组件（或 UART 组件 PL011 模式）
  - 必要 flash/变量区、RTC、PCIe/virtio-blk 接线
- `platforms/cpu/server/m6g-metal/`：
  - machine `m6g-metal`、SoC `graviton2`、CPU `neoverse-n1`
  - machine 声明 ACPI/OVMF 启动，不要求 guest DTB

### 3. 配置与 manifest 生成

- `instance.toml` 作为首版权威配置入口（字段示意）：

```toml
[platform]
profile = "m6g-metal"
cpus = 2
memory_mb = 2048

[distro]
image = "/home/leo/leo/file/img/AlmaLinux-10-GenericCloud-latest.aarch64.qcow2"
firmware = "workspace/shared/firmware/ovmf-arm64/<build-id>/QEMU_EFI.fd"
```

- 生成运行 manifest 时按配置展开：
  - 生成 `cpu0..cpuN`（`cpu = "neoverse-n1"`）
  - 同步 GICv3 `num_cpus`、GICR 地址空间、memory bus initiators
  - 同步 DRAM unit 与内存 target size
  - ACPI MADT/GTDT/DSDT 与 firmware-only DT 使用同一配置值

## 三、开发计划

按可独立验证、可分批提交/pin 的批次推进：

### ARM-S0：前置确认与探针（阶段 0）

- 从 `repos/edk2` 试构建 `ArmVirtQemu.dsc` 的 `QEMU_EFI.fd`，确认：
  - 工具链依赖（AARCH64 GCC、iasl、Python/BaseTools）
  - FD 布局、大小、变量区位置、flash 映射方式
  - ArmVirtQemu 实际需要的 firmware DT 节点与 fw_cfg 文件
- 确认设计决策：
  1. firmware-only DT 方案（Linux 不使用 DTB）；如完全禁止固件 DT，
     评估修改 EDK2 ArmVirtQemu 的成本
  2. 启动盘传输选择 `virtio-pci` 或 `virtio-mmio`
  3. PSCI conduit 使用 HVC（与 FADT、firmware DT 一致）
  4. 默认 cpus/memory 配置值及 `instance.toml` 字段名
- 产出：构建命令记录、OVMF 依赖清单、启动设备与表结构清单。

### ARM-S1：OVMF 固件资产与实例骨架（阶段 1）

- 新增 `scripts/build-arm64-ovmf.sh`，构建并缓存统一 `QEMU_EFI.fd` +
  `manifest.txt`
- 创建 `env/instances/M6g.metal/` 定义（instance.toml、README、env.sh）
- `common.sh` 注册 `m6g-metal` profile；`instance-build/run` 添加实例
  分支骨架
- 验收：
  - `./run.sh create M6g.metal` 成功生成工作区
  - OVMF 构建/缓存可重复，`QEMU_EFI.fd` 来源与参数可追溯

### ARM-S2：Neoverse N1 CPU profile 与识别寄存器（阶段 2）

- 增加 `neoverse-n1` profile、MIDR/REVIDR、ID_AA64* 按 profile 初始化
- 补齐 profile/描述符/MIDR/ID 寄存器单元测试
- 验收：
  - 默认 profile 无回归
  - `rhetsim-cpu-arm` 相关测试与 workspace 全绿

### ARM-S3：ARM ACPI describer + fw_cfg MMIO（阶段 3）

- 实现 AArch64 ACPI 表生成（FADT/MADT/GTDT/SPCR/DSDT 等），内容随
  CPU 数/内存配置变化
- 实现通用 fw_cfg core + MMIO transport，支持 selector/directory/文件
  读写与 ACPI 文件注入
- 单元测试：
  - ACPI 表头/长度/校验和、MADT CPU/GICR 数量随配置变化
  - fw_cfg signature/revision/directory/selector 大端格式/文件读取
- 验收：
  - 模拟器可生成并读出 `etc/acpi/tables`、`etc/table-loader`
  - 静态门禁（layer/component/arch contracts）通过

### ARM-S4：ARM firmware boot + PSCI + 平台设备（阶段 4）

- ARM BootProtocol 支持 `QEMU_EFI.fd` flash 启动、firmware-only DT、
  ACPI 模式（无 guest DTB）
- 实现 PSCI HVC：`CPU_ON`/`CPU_OFF`/`AFFINITY_INFO`/`SYSTEM_OFF`/
  `SYSTEM_RESET`
- 补齐 PL011 UART、flash/变量区、必要的 RTC/PCIe/virtio-blk 设备
- 新增 `platforms/cpu/server/m6g-metal/`（machine `m6g-metal`、
  SoC `graviton2`、CPU `neoverse-n1`）
- 验收：
  - 平台 manifest flatten/validate 通过
  - 单元测试覆盖 PSCI、fw_cfg、ACPI 与 cpus/memory 配置展开

### ARM-S5：OVMF → AlmaLinux 启动打通（阶段 5）

- `instance-build/run` 完整支持 `M6g.metal`：qcow2 COW overlay、
  firmware/ACPI/磁盘启动、batch 模式与日志
- 启动调试迭代：
  - OVMF UEFI 初始化 → fw_cfg ACPI → virtio-blk ESP → GRUB →
    AlmaLinux 内核 → userspace
  - 补齐调试中暴露的 ARM ISA/系统寄存器/设备缺口
- 验收：
  - 串口日志出现 OVMF UEFI、GRUB、`Linux version`、`ACPI:`、AlmaLinux
    systemd/login
  - Linux 走 ACPI（guest 不接收 DTB）
  - 2-hart SMP 正常
  - 修改 `cpus` / `memory` 后启动结果反映新配置
  - PSCI/ShutdownSink 关机正常结束

### ARM-S6：回归、文档与收口（阶段 6）

- 增加自动化测试/脚本（例如 `./run.sh test m6g-metal` 或 batch 验收），
  覆盖 OVMF 启动、ACPI、配置变化
- 更新 `docs/ops/testing.md`、实例 README、平台 README 与相关
  `docs/memory/` 记录
- 运行：
  - `cargo fmt --all -- --check`
  - 定向 clippy
  - workspace 测试
  - `scripts/check-layer-deps.sh`
  - `scripts/check-component-deps.sh`
  - `scripts/check-arch-contracts.py`
  - `check_5a_invariants.py`
  - `./run.sh status check` / `verify-lock`
- 分批提交并 pin

## 四、验收标准汇总

- `./run.sh create M6g.metal` 生成工作区，`./run.sh build/start M6g.metal
  --batch` 能启动。
- OVMF 使用统一 `QEMU_EFI.fd`，从 `repos/edk2` 可重复构建并缓存。
- 固件通过 fw_cfg 获得 `etc/acpi/tables` / `etc/table-loader`，OVMF 安装
  ACPI。
- AlmaLinux 10 aarch64 qcow2 通过 ACPI 启动到 userspace；Linux 不接收
  DTB。
- CPU type 为 `neoverse-n1`，MIDR/ID 寄存器与 profile 一致。
- SoC 为 `graviton2`；machine 为 `m6g-metal`；CPU 数/内存可在
  `instance.toml` 配置并生效。
- 2-hart SMP、PSCI 关机/复位、ACPI MADT/GTDT/SPCR 路径验证通过。
- 现有 ARM64 DTB/spin-table 测试、RISC-V/x86 KVM 回归全绿。

## 五、风险与待确认项

1. **firmware-only DT**：原版 ArmVirtQemu 固件需要 firmware-facing DT 做
   平台发现；需要确认“Linux 不用 DTB、固件内部可用最小 firmware DT”的
   口径。若要求连固件也不使用 DT，需要修改/重编 EDK2，工作量显著增加。
2. **OVMF 设备与 ISA 覆盖**：OVMF + AlmaLinux 对 PL011、flash 变量区、
   fw_cfg、PCIe/virtio、PSCI、ISA/系统寄存器覆盖要求高，阶段 5 需预留
   bring-up 调试时间。
3. **启动传输选择**：`virtio-pci` 与 `virtio-mmio` 需结合 OVMF 驱动和
   AlmaLinux 镜像内核/initramfs 支持确认。
4. **内存/CPU 规格**：256 GiB/64 hart 暂不能作为本机默认运行配置；首版
   用较小可运行配置，保留规格参数和后续稀疏内存/性能扩展。
5. **性能**：OVMF + 完整发行版 Linux + 2 hart 在 TCG/调试构建下可能较慢，
   需要评估步数/超时/JIT 路径。
6. **镜像登录**：AlmaLinux cloud image 默认无密码；验收优先用串口日志，
   如需登录/SSH 需增加 cloud-init seed 配置。
7. **EDK2 来源与版本**：`repos/edk2` 当前是源码目录（非平台 git 组件
   pin）；OVMF 构建脚本需记录源码版本/构建参数，并考虑后续是否纳入
   可追溯的缓存 manifest。
