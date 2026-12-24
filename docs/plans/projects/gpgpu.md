---
name: gpgpu-plan
plan_id: PLAN-GPGPU
description: "Sagora GPGPU 子项目计划：PCIe EP 化、驱动/运行时/编译器、70B 级开源大模型多卡推理与 GPUDirect VRAM 导出（对应 REL-M6/REL-M7/REL-M20）"
status: planned
metadata:
  type: project
---

# Sagora GPGPU 子项目计划（PLAN-GPGPU）

> 状态：**planned（草案）· 2026-12-25（按 `DEC-003` 更新）**。依据
> [`../roadmap.md`](../roadmap.md)（`PLAN-REL`）与
> [`../master-plan.md`](../master-plan.md)（`PLAN-MASTER`）派生；对应
> `REL-M6`（v0.6.0，场景 6.1/6.2）、`REL-M7`（v0.6.1，场景 6.3 的 VRAM 导出/多卡）与 `REL-M20`（v1.7.0，Sagora v2）。
>
> **前置决策：** [`DEC-003`](../decisions.md) 已 `decided`（2026-12-25）：
> 采用方案 B，Sagora v1 基于 RVV + 自定义扩展指令（RISC-V hart 阵列 +
> 自定义指令阵列），Sagora v2 为自有 Sagora PTX-like + Sagora SASS-like
> 的完整 GPGPU 架构；CUDA 兼容为 API/运行时语义 + 源码重新编译，不做
> NVIDIA PTX/SASS 二进制兼容；LLM 目标为 **70B 级开源大模型推理**（多卡、
> 短上下文短输出、仅推理）。具体 ISA/ABI/LLM 细节在 `GPGPU-M0` 冻结。
>
> 相关：`PLAN-GPGPU-ISA`（[`../../memory/plans/rvv-gpgpu-isa-draft.md`](../../memory/plans/rvv-gpgpu-isa-draft.md)）、
> `PLAN-RDMA`（[`rdma.md`](rdma.md)）、`PLAN-DPU`（[`dpu.md`](dpu.md)）、
> [`../decisions.md`](../decisions.md)、[`../README.md`](../README.md)。

## 1. 目标与范围

把 `rhetsim-gpgpu-sagora` 从 host 侧功能/解析模型升级为可跑真实软件栈的
**Sagora GPGPU PCIe 设备模型**，对应场景 6 的三个阶段：

- **6.1（`REL-M6` / v0.6.0）**：单卡 PCIe EP 功能闭环——PCIe function、BAR/寄存器、
  队列/命令、DMA、MSI-X、FLR、IOMMU，guest 驱动 probe + 最小 kernel 结果校验。
- **6.2（`REL-M6` / v0.6.0）**：完整软硬件栈——编译器/运行时/算子/模型加载，
  **70B 级开源大模型推理**（多卡、短上下文短输出、仅推理；结果与 CPU/参考
  实现对齐、无 host fallback）。
- **6.3（`REL-M7` / v0.6.1）**：VRAM peer memory / GPUDirect 导出——经
  `TranslationDomain`/`DmaPort` 暴露给 `PLAN-RDMA` 的原生 PCIe RDMA 网络 PF
  引擎，支持 1:1 与多卡场景验收（先 2 对：2 GPGPU + 2 DPU）。
- **vfio-user x86-kvm GPGPU（`REL-M14` / v1.1.1，`DEC-009`）**：提供一版
  GPGPU 的 vfio-user 设备形式（Sagora GPGPU 经 vfio-user 接入 x86-kvm
  guest），要求 `Supported`；不扩展其他 vfio-user 设备类型。

**当前不做（non-goals）**：NVIDIA PTX/SASS 二进制兼容、训练、完整
PyTorch/框架兼容、cycle-accurate/性能签核、RISC-V+GPGPU 融合 CPU（HetArch）、
多卡集合通信库。CUDA 兼容目标为 API/运行时语义 + 源码重新编译（名称独立/
兼容 shim），不是 NVIDIA 二进制兼容。

## 2. 现状与源码落点

- `repos/rhetsim/components/accel/rhetsim-gpgpu-sagora/`：约 1.4k 行，host 侧
  功能/解析模型；MMIO 控制寄存器（doorbell/status/op/len/src/dst/kern_addr/
  grid/block）；`GpgpuVram` 为 `MemTarget`；SIMT warp（4 线程、2 SM、RV64I
  整数子集，无 FP/向量/共享内存/barrier/原子）；上限 65536 线程、
  1,000,000 warp steps；无 PCIe function、无 guest driver、无 snapshot。
- `env/instances/x86-kvm-gpgpu/`：宿主 x86 KVM 启动，`gpgpu0` 目前 realized
  在 root domain，尚未作为 PCIe function 挂到宿主。
- 可复用底座：`foundation/rhetsim-pci`（PciHost/PciFunction/MSI-X/FLR）、
  `foundation/rhetsim-virtio-api`（PCIe endpoint attach、DmaPort/IOMMU）、
  `DmaPortGuestMem`、`rhetsim-riscv-isa`（指令解码）、evidence/checker、
  `x86-kvm` 宿主实例与 OVMF/ACPI/PCIe root complex。
- 设计输入：`PLAN-GPGPU-ISA`（RVV + Xgpu 草案）—— `DEC-003` 已决定作为
  Sagora v1 ISA 起点，在 `GPGPU-M0` 冻结最小 ISA/ABI/编码子集。

## 3. 技术路线与契约

**按 `DEC-003` 冻结（`GPGPU-M0`）：**

- **ISA/执行模型**：Sagora v1 基于 **RVV + 自定义扩展指令**，采用
  RISC-V hart 阵列 + 自定义指令阵列实现 GPGPU 抽象；`PLAN-GPGPU-ISA`
  （RVV + Xgpu 草案）作为起点，在 `GPGPU-M0` 冻结最小 ISA/ABI/编码子集；
  功能执行器在 GPGPU 组件内实现（不得 host fallback），保留现有 RV64I
  路径做 conformance；自定义指令/执行器需提供面向大模型的粗粒度矩阵/张量
  原语。长期 Sagora v2 为自有 Sagora PTX-like + Sagora SASS-like 的双层 ISA
  完整 GPGPU 架构（架构/语义对标 NVIDIA，名称/编码/实现独立；`REL-M20` /
  v1.7.0，不阻塞当前交付）。
- **CUDA 兼容边界**：API/运行时语义 1:1 对标（名称独立，必要时兼容头文件/
  shim 支持源码迁移）；支持 CUDA 源码重新编译到 Sagora v1/v2 后端；不做
  NVIDIA PTX/SASS 二进制兼容或指令编码逐条复刻；合规按 `DEC-011`。
- **LLM 目标**：**70B 级开源大模型推理**；**多卡**（先单实例 2 对：
  2 GPGPU + 2 DPU）；**短上下文、短输出**用于功能对齐与可复现（不限制真实
  上下文能力）；**只做推理，不做训练**；输出与 CPU/参考实现对齐、无 host
  fallback、记录仿真耗时。小模型仅作 bring-up/smoke/CI，不作为能力上限；
  具体模型族、量化方式、精确上下文/输出 token 数、卡数/仿真耗时预算在
  `GPGPU-M0` 冻结。
- **Kernel/驱动 ABI**：kernel 入口/参数/内存空间（global VRAM/shared）、
  命令队列/doorbell/completion/MSI-X 布局、UAPI 版本；guest 驱动与用户态
  运行时边界。
- **编译器/运行时路线**：优先复用开源推理栈后端适配（如 ggml/llama.cpp
  或等价路径）并补齐 transformer 必需算子（GEMM、Attention、RoPE、
  RMSNorm、Softmax、采样、tokenizer/模型加载），或最小自有编译器/算子集。

**设备与内存模型：**

- PCIe EP：config space/BAR（控制寄存器 + VRAM 窗口/映射）、DMA H2D/D2H
  经 `DmaPort`/IOMMU、MSI-X/mask/PBA、FLR/reset、错误路径。
- 执行：多 SM、warp/SIMT 语义、共享内存/同步、确定性功能执行；异步命令
  提交/完成；不做周期级时序（性能模型后置）。
- 6.3 导出：把 VRAM 作为可受 `TranslationDomain`/`DmaPort` 访问的 peer
  memory 暴露，供 `PLAN-RDMA` 做 MR 注册与 RDMA READ/WRITE；访问受 MR
  边界/IOMMU/权限检查约束。

## 4. 里程碑与工作包

| 里程碑 | 对应 REL | 主要工作包 | 出口 |
|---|---|---|---|
| `GPGPU-M0` 契约冻结 | `REL-M0` | `DEC-003` 落档；ISA/ABI、寄存器/队列/UAPI、内存空间、LLM 验收矩阵、驱动/运行时切分 | 契约评审通过；测试向量/参考输入就绪 |
| `GPGPU-M1` 6.1 单卡 EP 闭环 | `REL-M6`（v0.6.0） | 执行引擎升级（多 SM/SIMT/向量原语/共享内存/原子/异步队列）；PCIe function；guest 驱动 + 最小运行时 | `lspci`/驱动 probe、`dmesg` 干净；最小 kernel 结果与参考一致；evidence+CI |
| `GPGPU-M2` 6.2 软件栈 + LLM | `REL-M6`（v0.6.0） | 编译器/运行时/算子/模型加载；70B 级开源大模型（多卡、短上下文短输出、仅推理）端到端；对齐与耗时记录 | 一条命令可复现；输出与 CPU/参考实现对 align；证明无 host fallback；模型/配置 hash+evidence |
| `GPGPU-M3` 6.3 VRAM peer/GPUDirect | `REL-M7`（v0.6.1） | VRAM 导出/peer memory 契约；`TranslationDomain`/`DmaPort` 绑定；与 `PLAN-RDMA` 原生 PCIe RDMA 网络 PF 1:1/多卡联调（先 2 对） | 与 DPU RDMA 的 1:1/多卡读写测试通过；证据归档 |
| `GPGPU-M4` 发布硬化 | `REL-M12`（v1.0.0） | 公开资产/模型获取方式、CI、支持矩阵、已知限制 | 场景 6 标为 Supported/Preview 的验收包 |

## 5. 验收标准与证据

- **6.1**：`lspci -nn` 枚举 GPGPU function；驱动 probe 成功、`dmesg` 无错误；
  队列/DMA/MSI-X/FLR/IOMMU 基础回归通过；最小 kernel 输出与参考一致。
- **6.2**：固定 70B 级模型/量化/提示与短输出可复现；多卡路径功能正确；
  输出与 CPU/参考实现在容差内；日志证明计算在建模 GPGPU 上执行（无 host
  fallback）；记录仿真耗时。
- **6.3**：与 `PLAN-RDMA` 联调时 VRAM MR 可注册，RDMA READ/WRITE 直读/写
  VRAM 数据一致，越界/权限错误按契约拒绝。
- **证据**：命令输出、驱动/固件日志、模型/配置 hash、对齐报告、CI 记录、
  已知限制与 `Supported / Preview / Planned` 分级。

## 6. 跨项目接口与依赖

- `PLAN-RDMA`（[`rdma.md`](rdma.md)）：GPUDirect VRAM peer memory、MR/
  IOMMU/`DmaPort` 契约；6.3 验收需 `REL-M7` 与 RDMA 侧同步。
- `PLAN-DPU`（[`dpu.md`](dpu.md)）：DPU **Gen2**（BlueField-2 strict）的
  原生 PCIe RDMA 网络 PF + GPUDirect RDMA 作为配对设备；先 1:1，再多卡
  （先 2 对：2 GPGPU + 2 DPU）。
- Leo-Linux：guest 内核驱动、发行版/initramfs、工具链适配。
- 模拟器公共底座：`rhetsim-pci`、`rhetsim-virtio-api`、DMA/IOMMU、
  evidence/checker；`x86-kvm-gpgpu` 实例。
- `PLAN-GPGPU-ISA`：ISA 设计输入，结论并入 `DEC-003`。

## 7. 风险与缓解

| 风险 | 缓解 |
|---|---|
| ISA/编译器/算子/模型适配范围膨胀 | `GPGPU-M0` 先冻结最小 ISA/ABI 与 LLM 口径（`DEC-003`）；优先复用开源推理栈；固定 70B 级模型/量化/短 token 数；Sagora v2 规划后置 |
| 功能模拟器跑 70B 大模型过慢 | 向量/矩阵原语粗粒度执行；短上下文/短输出功能验收；多卡分片与 2 对先行；记录并公开耗时预算，不做性能签核 |
| PCIe/DMA/IOMMU/FLR 与驱动契约不一致 | 复用 `rhetsim-pci`/`DmaPortGuestMem`；先最小 kernel 再全栈；把 FLR/DMA/IOMMU 纳入回归 |
| 与 RDMA 侧 peer memory 语义分歧 | `GPGPU-M0`/`RDMA-M0` 共同冻结 MR/IOMMU/`DmaPort` 契约，1:1 先行 |
| 公开资产/模型许可证或获取问题 | 固定可公开获取的 70B 级模型/量化与 hash；脚本化下载/校验；标注手动支持驱动 |

## 8. 排期与状态引用

- 里程碑映射：`GPGPU-M0`→`REL-M0`；`GPGPU-M1`/`M2`→`REL-M6`（v0.6.0）；
  `GPGPU-M3`→`REL-M7`（v0.6.1）；`GPGPU-M4`→`REL-M12`（v1.0.0）；Sagora v2→`REL-M20`（v1.7.0）。
- 估算与关键路径见 [`../master-plan.md`](../master-plan.md) §4；本计划不
  重复 live 状态，执行状态只由
  [`../../status/status.json`](../../status/status.json) 表达。

## 9. 附录：`rhetsim-gpgpu-hetero` → `rhetsim-gpgpu-sagora` 命名与兼容性影响清单（DEC-003 输入）

> 状态：**已实施** · 2026-12-23 · 方案 A（全量重命名，不保留兼容别名）。
> 本清单记录重命名前的现状与决策输入；`DEC-003` 的 ISA/执行粒度/LLM
> 目标部分已于 2026-12-25 决策（方案 B / Sagora v1 RVV+Xgpu、v2 自有双层
> ISA、70B 级多卡推理）。

### 9.1 结论摘要

- **方向合理**：`rhetsim-gpgpu-sagora` 与 `PLAN-GPGPU` 的 Sagora GPGPU
  产品名称一致；`hetero` 在 DPU/异构 SoC 命名中已大量复用，容易混淆。
- **不能只改目录名**：`rhetsim-gpgpu-hetero` 同时是 Rust crate 名、
  manifest 公开 **component kind**、平台 device project/SoC 名和实例
  `devices = ["hetero"]` 引用；必须成套决定。
- **建议在 `DEC-003` 中二选一**：
  - **方案 A（现有模型即 Sagora 参考模型）**：完整重命名 crate、kind、
    platform device project、实例/测试/文档；旧 kind/旧 device 名是否保留
    迁移期别名单独决定（见 §9.3）。
  - **方案 B（旧模型保留为 legacy/conformance 组件）**：保留
    `rhetsim-gpgpu-hetero`；另建 `rhetsim-gpgpu-sagora` 作为正式 Sagora
    模型（共享/新增 model API 由 `DEC-003` 定）。
- **不建议**：只把目录/包名改成 `rhetsim-gpgpu-sagora` 而保留 kind
  `rhetsim-gpgpu-hetero` 或 platform project `hetero`，收益有限且代码名与
  公开契约不一致。

### 9.2 影响面清单

当前模拟器仓中共有 **26 个文件、41 处** `rhetsim-gpgpu-hetero` /
`rhetsim_gpgpu_hetero` 引用（不含 `target/`），分布如下：

| 范围 | 现状落点 | 重命名时动作 | 兼容/验证注意 |
|---|---|---|---|
| Rust crate/package | `Cargo.toml`（member/workspace dep）、`Cargo.lock`、`components/accel/rhetsim-gpgpu-hetero/`（`Cargo.toml`、`src/{lib,class,cmd_proc,sm,vram_ctrl}.rs`） | 目录/包改为 `components/accel/rhetsim-gpgpu-sagora`；import `rhetsim_gpgpu_hetero` → `rhetsim_gpgpu_sagora` | 需同步 `cargo metadata`、workspace 依赖、lock 与所有 `use` |
| 聚合/link anchor | `entry/rhetsim-builtin/Cargo.toml`、`entry/rhetsim-builtin/src/lib.rs` | 依赖路径与 `pub use rhetsim_gpgpu_sagora;` | 保留 link anchor，否则 `register_component!` 丢失 |
| Component kind/元数据 | `components/.../src/class.rs` 的 `KIND = "rhetsim-gpgpu-hetero"` 与 model evidence 路径字符串 `components/.../cmd_proc.rs`；`platforms/device/gpgpu/hetero/soc/hetero.toml` 的 `kind` | `KIND` 改 `rhetsim-gpgpu-sagora`（若选方案 A）；同步 evidence 路径 | kind 是 manifest/evidence 公开标识；旧 manifest 会因未知 kind 失败，需明确 breaking 或兼容别名 |
| Platform device project | `platforms/device/gpgpu/hetero/{board.toml,soc/hetero.toml}`（`name = "hetero"/"hetero-board"`）；`simulator/rhetsim-manifest/src/data/embedded_platforms.rs` 的 `EMBEDDED_DEVICES` 条目（name/aliases/board_name/soc_name/include_str 路径） | 若统一改名：`platforms/device/gpgpu/sagora/`、layer 名 `sagora`/`sagora-board`/`sagora-soc`，embedded table 与 `include_str!` 路径同步 | 若不想破坏既有 `devices = ["hetero"]`，可在 `EMBEDDED_DEVICES` 保留 `hetero` 为过渡 alias；需新增旧/新 manifest 加载测试 |
| 实例定义 | `env/instances/x86-kvm-gpgpu/machine.toml`（`devices = ["hetero"]` 及注释）、`instance.toml`（描述/注释）、`README.md`（示例与 `rhetsim-gpgpu-hetero`） | 按平台命名决定改 `devices`/文字；实例名 `x86-kvm-gpgpu` 建议保持不变 | 实例名、scenario 名不改；`machine.toml` 是用户可见组合契约 |
| 模拟器测试 | `tests/Cargo.toml`（依赖 + `unit-rhetsim-gpgpu-hetero-tests`/`-sm-tests` 目标/路径）；`tests/unit/rhetsim-gpgpu-hetero/`；`tests/components/accel-gpgpu/conformance.rs`；`tests/components/guest-harden.rs`；`tests/runtime/{composition,gpgpu_kernel_dispatch,hetero_arm_rv_gpgpu,hetero_cpu_gpgpu,transaction_completion,vertical_slice}.rs`；`tests/unit/rhetsim-builtin/tests.rs`；`tests/unit/rhetsim-manifest/pipeline/validator/tests.rs` | 更新 import、kind 字面量、model-family 断言与 fixture；测试目录/target 可一致改名（`unit-rhetsim-gpgpu-sagora-*`） | `tests/runtime/hetero_arm_*`/`hetero_cpu_gpgpu.rs` 的 `hetero` 文件名指异构平台，不一定改文件名，只改 GPGPU import/kind |
| Conformance inventory | `tests/conformance_coverage.toml`（`kind = "rhetsim-gpgpu-hetero"`，suite `components/accel-gpgpu/conformance.rs`） | kind 与 catalog 一致更新；suite 是否重命名按测试命名决定 | `conformance-inventory` 门禁会把 catalog 与清单逐项比对，漏改即失败 |
| 架构/依赖门禁 | `scripts/check-component-deps.sh`（`ARCH_DEP_ALLOWLIST` 的 `rhetsim-gpgpu-hetero -> rhetsim-riscv-isa`）；`scripts/check-arch-contracts.py` self-test fixture 中 kind 字符串；`scripts/lib/check_cpu_mod_invariants.py` fixture 路径；dev-platform `scripts/tests/a4-closeout.sh`（`-p rhetsim-gpgpu-hetero` 与 descriptor grep） | 包名/路径/kind 同步更新；fixture 期望串更新 | 自测（`--self-test`）与 closeout 脚本都要跑；`rhetsim-riscv-isa` 的架构耦合 allowlist 不能漏 |
| 模拟器 live 文档 | `README.md`、`README.zh-CN.md`、`platforms/README.md`、`docs/architecture/layering.md`、`docs/guides/use-case-handbook.md`、`docs/guides/use-case-handbook.zh-CN.md` | 更新 crate/kind/project 名与路径 | 保持中英文对照一致；`check-doc-crates.py` 校验 workspace crate 列表 |
| dev-platform live 文档 | `docs/plans/projects/gpgpu.md`、`docs/plans/master-plan.md`（§1 场景 6、源码落点、`REL-M6`）、`docs/plans/decisions.md`（DEC-003 背景）、`docs/project-map.md` | 更新名称、源码落点与里程碑描述 | 本附录在决策后保留为历史输入；不要重写其他无关计划 |
| 历史/收口资料 | `docs/reviews/2026-12-21-simulator-review.md`、`docs/reviews/2026-12-22-pluggability-architecture-review.md`、`docs/memory/archive/sim-legacy/cli-ux-plan-2026-12.md`、`docs/memory/membus-spec.md` 等 | 建议保留原记录作为时间快照；如需检索，可在发布/迁移说明中注明旧名映射 | 不要批量改写历史证据中的旧名称 |

### 9.3 兼容性决策点（需 `DEC-003` 明确）

1. **组件身份**：现有 RV64I host 侧模型是直接升级为 Sagora 参考模型，还是
   保留为独立的 legacy/conformance 组件？若是后者，不重命名现有 crate，
   新增 `rhetsim-gpgpu-sagora`。
2. **公开 kind**：是否将 `rhetsim-gpgpu-hetero` 正式改为
   `rhetsim-gpgpu-sagora`？若改，是否提供过渡期兼容（例如 manifest/
   catalog alias `rhetsim-gpgpu-hetero -> rhetsim-gpgpu-sagora` + deprecation
   诊断），还是按 pre-1.0 breaking change 一次性迁移。
3. **平台 project 名**：`platforms/device/gpgpu/hetero`、SoC 名 `hetero`、
   `devices = ["hetero"]` 是否同步改为 `sagora`；若改，是否保留
   `hetero` 为 `EMBEDDED_DEVICES` 别名。
4. **实例名**：`x86-kvm-gpgpu` 保持不变（仅改其中的 device 引用/文字）；
   不建议顺带改实例名，避免扩大迁移面。
5. **外部仓影响**：发布前需 grep `rhetsim-software-dev-platform`、场景
   模板和外部 manifest 是否直接写死 `rhetsim-gpgpu-hetero` 或
   `devices = ["hetero"]`，并纳入迁移说明。

### 9.4 明确不随本次改名变更的 `hetero` 命名

以下 `hetero` 属于 **DPU Sapphire / RISC-V 异构 SoC / 测试平台**语义，
不是 GPGPU 组件名，不应随本重命名修改：

- `software/hetero/{guest/hetero_pci.c,firmware/hetero.bin}`、
  `hetero_uapi.h`、DPU endpoint 文档与测试；
- `tests/runtime/hetero_arm_riscv.rs`、`hetero_arm_rv_gpgpu.rs`、
  `hetero_cpu_gpgpu.rs` 等异构平台测试的 `hetero` 文件名/语义（其中只有
  对 GPGPU crate 的 import 需随 crate 改名）；
- `hetero-riscv-soc`、`x86-kvm-dpu`、dev-platform `test hetero-soc` 等
  DPU/异构 SoC 名称。

### 9.5 若 `DEC-003` 选择方案 A（完整重命名）的实施顺序与验收

1. 先落档 `DEC-003`：明确 kind 是否改名、兼容别名策略、platform project
   是否同步改名。
2. 单批次提交（或拆为 crate/kind 与 platform/docs 两个 commit）：
   - 重命名 crate/package/import、workspace/builtin/lock、kind、evidence
     路径、platform device project/embedded table、instance machine、
     tests/conformance inventory、gates/closeout 脚本；
   - 更新 live docs 与 `DEC-003`/计划引用；历史文档保留。
3. 验证：
   - `cargo fmt --check`、受影响 crate clippy `-D warnings`、全 workspace
     `cargo test --workspace --no-fail-fast`；
   - `check-arch-contracts.py`（含 `--self-test`）、`check-component-deps.sh`、
     `check-layer-deps.sh`、`check-doc-crates.py`、conformance inventory；
   - dev-platform `./run.sh test` 相关 GPGPU/`x86-kvm-gpgpu` 回归及
     `scripts/tests/a4-closeout.sh` 相关断言；
   - 若提供兼容别名：增加旧 kind/旧 `devices = ["hetero"]` 的正向加载
     测试与冲突/错误诊断测试；
   - 全仓 grep 旧 token，除历史文档、显式 alias 与迁移说明外应为零。
