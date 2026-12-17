---
name: component-dependencies
description: Step 5 component dependency contracts, model-provider flow, foundation crates and dependency gate (2026-12-17)
metadata:
  type: project
---

# 组件依赖规则与模型 provider（step 5，rhetsim `6bbbbd6`）

## Foundation 契约与拆分

- `foundation/rhetsim-pci`：原 `rhetsim-bus-pci/src/legacy.rs` 整体迁入
  （`PciFunction`/`PciConfig`/`PciHost` root complex/slot/MsiSender/
  `PciEcamTarget`/`PciMmioTarget`/ECAM/ROOT_PORT 常量）；`rhetsim-bus-pci`
  保留 `PciHostUnit`/`PciHostConfig`/`pci_host_class` 和 legacy `Pcie*` 简单
  模型，依赖 component + pci。x86 CPU、virtio、DPU、control、CLI、tests 改用
  `rhetsim-pci`。
- `foundation/rhetsim-virtio-api`：`VirtioBackend`/`VirtioDesc`/`BackendStats`/
  `RxKicker`/`NullKicker`/常量、`host.rs` 的 `VirtioPciHost`/attach/
  `PcieEndpoint*`/`find_virtio_pci_host`、IOMMU 翻译合同
  (`IovaMap`/`IovaGuestMem`/`viot_endpoint`/`AccessPlatformBackend`/
  `VIRTIO_F_ACCESS_PLATFORM`)、`VirtioTransportOps` provider 注册。
  `rhetsim-virtio` 保留 `VirtioPci`/`VirtioMmio`/`VirtioIommu`/virtqueue 与
  unit/class 实现，并通过 `register_virtio_transport!`（linkme，API 内宏）注册
  ops；设备 crate（virtio-net/blk/console/rng）只依赖 API，用
  `mmio_unit`/`pci_unit`/`pci_unit_lazy` provider 函数构造 transport unit
  （dev-dep 链 `rhetsim-virtio` 使单测有 provider）。
  x86 KVM host 实现 `VirtioPciHost` 时不再依赖 `rhetsim-virtio`，改用 API
  `pci_function`/`iommu_function`（host 分配 bdf/gsi/iommu，API 调 provider
  在 component 内创建 transport 设备）。
- `foundation/rhetsim-riscv-isa`：RV64 `decode`/`decode_compressed`/
  `Instruction`（原 cpu-riscv `frontend/decode.rs`），cpu-riscv re-export
  `frontend::decode` 保持路径；GPGPU 依赖它而不是 cpu-riscv。
- `foundation/rhetsim-arm-intc-api`：`ArmGic` trait（pending_irq/read_icc_reg/
  write_icc_reg）；ARM CPU 持 `Option<Arc<dyn ArmGic>>`，gicv3 crate 实现 trait。
- 所有组件 crate 去掉普通依赖 `rhetsim-core`，统一经
  `rhetsim_kit::rhetsim_core`；`rhetsim-disk-image` 仍直接依赖 core，
  作为共享支持库（非 IP class crate）。

## Model-provider 合同

- `rhetsim-kit`：`ModelProvider { kind, entries: Vec<(ModelDesc,
  ComponentFactory)> }` + `register_model_provider!`（linkme
  `MODEL_PROVIDERS`）；`ComponentClass::add_model_provider` 校验重复 fidelity/
  factory 形状并按 FidelityLevel 顺序排序 fidelities/models；
  `ComponentCatalog::builtin()` 先收集 class 再合并 provider，引用未知 kind 报错。
- `components/accel/rhetsim-{kpu,ai2d}-model-api`：共享寄存器常量、metrics、
  config（`KpuConfig`/`Ai2dConfig`）、ISA/geometry/decode/measure/Ai2dWork 等
  模型语义。
- `rhetsim-accel-kpu`/`rhetsim-accel-ai2d`：拥有 class 元数据 + 功能模型 +
  `register_component!`，初始只有 `Functional` fidelity/model；config/metrics
  从 model API 取。
- `rhetsim-perf-kpu`/`rhetsim-perf-ai2d`：不再依赖 accel-crate，注册三个
  performance fidelity 的 `ModelProvider`（`performance-analytical`/
  `performance`/`performance-accurate`）；`rhetsim-builtin` 新增显式 link
  anchor `pub use rhetsim_accel_kpu/ai2d`（否则 provider 找不到 class）。
- 测试：perf conformance 用 `ComponentCatalog::builtin()` 取合并后的 class，
  并调用 `rhetsim_perf_*::*_model_provider()` 强制把 provider crate 链入；
  `builtin` 单测 `assert_model_family` 验证合并后 4 model/4 fidelity。

## Fixture 降级与 CLI hook

- `rhetsim-misc-hotplug-virtio-pci` 从 `components/misc/` 移到
  `tests/fixtures/hotplug-virtio-pci/`，删除 `register_component!` 与
  `rhetsim-builtin` 依赖/anchor；新增 `tests/fixtures/hotplug-fixture-cli`
  harness binary。
- CLI 增加通用嵌入 hook：`rhetsim_cli::register_extra_component_class(class)`
  （`composition/catalog.rs` 进程级 extra classes，在 base catalog 插入）和
  `run_cli_with_args(args)`（显式 argv，含 argv[0]）；harness 注册 fixture class
  后调用它。`tests/cli/hotplug.rs` 改 spawn harness，
  `tests/support::hotplug_fixture_cli_bin()` 构建/定位 binary。

## 源码 hygiene 清理（2026-12-18，step 9）

- 移除 20 个组件 + fixture 的空 `pub fn register() {}`；`rhetsim-builtin`
  只保留 `pub use` crate anchors（linkme registration 不需 per-crate
  `register()`），删除 virtio/net 的 `register as fn()` 与测试里的
  `::register()` 调用。
- 删除未使用的 `ComponentSource::Legacy`；`rhetsim-cache` 归档到
  `docs/archive/legacy/rhetsim-cache/`（从 workspace/components 移除）。
- `rhetsim-io-dma` ComponentClass 化：`dma_class()`（kind
  `rhetsim-io-dma`）注册进 builtin，`RealizeCtx.mem_bus` 在 realize 时注入
  bus（保留 `DmaEngine::new` 直接构造），新增 io-dma conformance 目标。
- `kpu-vm-run` 移到 `tools/rhetsim-kpu-vm-run/`（bin 名保持
  `kpu-vm-run`）；`rhetsim-manifest/src/realize/` 重命名为 `pipeline/`
  （包含 loader/expander/composite/validator，不是运行时 Realizer）。

## 门禁与剩余例外

- `scripts/check-component-deps.sh` 默认自动发现 `components/` 下所有包并按
  `class`/`model-api`/`model`（`rhetsim-perf-*`）/`support`
  （`rhetsim-disk-image`）分类检查；删除 `scripts/component-deps-migrated.txt`
  （`--migrated-file` 选项保留兼容但忽略）；`--all` 仍供外部 template 使用。
- 允许的 foundation allowlist：`rhetsim-tcg`、`rhetsim-cpu-profile`、
  `rhetsim-fdt`、`rhetsim-pci`、`rhetsim-virtio-api`、`rhetsim-riscv-isa`、
  `rhetsim-arm-intc-api`；class/model 还允许 `*-model-api`，class 允许
  `rhetsim-disk-image`。
- **例外已移除（step 6）**：DPU inner SoC 改为真实 child-domain units 后，
  `COMPOSITE_INNER_SOC_DEPS` 冻结表和 DPU 的 8 个 inner-SoC 兄弟依赖已在
  `cee365f` 删除；DPU 仅保留 `rhetsim-kit` + foundation 契约（pci/
  virtio-api/fdt）普通依赖，virtio/virtio-net 只在 dev-dependencies 供单测
  provider link。门禁无过渡例外；详见 [[dpu-child-domain]]。
- 验证（2026-12-17）：workspace `cargo check --all-targets`、`cargo fmt --all
  -- --check`、`./scripts/check-component-deps.sh`（37 crates ok）、template
  `--all` ok、workspace `cargo test --workspace --lib` 全绿、clippy 变更 crate
  `-D warnings` 全绿（含 x86 `--features kvm`；顺手修了 sdhci 两个旧 lint）、
  集成测试 cli-hotplug（harness）、perf-kpu/ai2d conformance、
  runtime-k3_accel_platform、cli-x86_kvm(16)、ARM/PCI/GPGPU/DPU、manifest/CLI
  batch 等通过。rhetsim 本地 dev 已快进 `6bbbbd6`，未推送；dev-platform pin
  仍在 `efd3b73`。
