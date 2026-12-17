---
name: dma-iommu-security
description: Step 7 DMA/IOMMU/security — DmaPortGuestMem, TranslationDomain programming API, HostMemory targets, iommu author sugar (rhetsim a9d1f09)
metadata:
  type: project
---

# DMA/IOMMU/安全收敛（step 7，rhetsim `a9d1f09`）

## 设备边界：DmaPortGuestMem

- `rhetsim-core::dma_port::DmaPortGuestMem` 实现 `GuestMem`，默认 backing 为
  `DmaPortLookup` + port id + `SecurityWorld`：`read_guest`/`write_guest` 调
  `dma_read`/`dma_write`；`DmaFault` 映射为 `OmniError`（Translation→
  AddressNotMapped、Permission→PermissionDenied、Target/NotReady/Reset→
  InvalidState、UnknownPort/NotSupported→InvalidConfig）。
- 构造：`new(lookup, port, world)`、`from_ctx`、`from_guest_mem`（test host
  身份视图）、`from_host_memory`（KVM 无 iommu 身份视图）、`from_mem_bus`
  （域内 mmio/fallback）、`empty`（slot factory 无 bus 占位）；`set_stream`
  重绑边界 port 的 requester stream。
- `DmaPortLookup::dma_set_stream`（默认 NotSupported）由 realizer
  `DmaPortRegistry` 实现；`DmaPort` 保存 effective stream（初始化自
  `requester.stream`），translate/security/completion 用 effective stream，
  `requester()` 仍返回声明身份。`DmaPortClient::guest_mem()` / `set_stream`
  供组件使用。
- `rhetsim-component` 根与 prelude 导出 `DmaPortGuestMem`；`PcieEndpointContext`
  的 `guest_mem` 改为 `Arc<DmaPortGuestMem>`，`endpoint_memory(bdf)` 返回
  `Arc<DmaPortGuestMem>`；`VirtioPciAttach`/`PcieEndpointAttach` 增加
  `dma_port: Option<DmaPortGuestMem>`。
- 传输层 `rhetsim-virtio-api` 删除 `IovaMap`/`IovaGuestMem`；
  `rhetsim-virtio` 删除 `BusGuestMem`，fallback 使用
  `DmaPortGuestMem::from_mem_bus`；hotplug fixture 用
  `from_mem_bus`/`empty`；生产代码无私有 IovaMap/裸 GuestMem 实现。

## TranslationDomain boundary 与编程 API

- `TranslationState`（Iommu + stream→domain 表）从 realizer `boundary_ext`
  移到 `rhetsim-core::iommu`；`realizer::TranslationState` 仍重导出。
  新增 core trait `IommuProgram`（attach/detach/map/unmap/translate/
  reset_stream/clear，按 `DomainId` 编程）与 `TranslationDomainLookup`；
  `TranslationState` 增加 `detach`/`map_in_domain`/`unmap_in_domain`/
  `translate_domain`/`with_checker`。
- realizer `BoundarySet` 持有 `TranslationDomainRegistry`（boundary id →
  `Arc<TranslationState>`），提供 `translation_registry()`；每个
  `RealizeCtx` 注入 `translation_domains: Option<Arc<dyn TranslationDomainLookup>>`
  （并有 `translation_domain(id)` helper）。
- `BoundarySet::publish_services` 把 `boundary.dma_ports` /
  `boundary.translation_domains` 打包为 `DmaPortService` /
  `TranslationDomainService` 放进 `SharedServices`（core 提供 key 常量）。
- `rhetsim-virtio::iommu::VirtioIommu` 改为持有 `Arc<dyn IommuProgram>`，
  ATTACH/DETACH/MAP/UNMAP 直接编程共享状态；`VirtioIommuConfig` 增加可选
  `translation_domain`（默认 boundary id = unit id）；`VirtioIommuUnit::realize`
  从 `ctx.translation_domain(boundary)` 取编程句柄。`VirtioPciHost::
  attach_virtio_iommu` 与 transport `iommu_function` 改为接收 program。
  KVM `HostIommuRoute` 保存 program 而非 IovaMap。
- 设备映射：virtio-pci/blk/net/console/rng/DPU 的 config.iommu 单位在 realize
  时从 `ctx.dma_ports` 解析 `<id>.dma` 端口并传入 attach；KVM
  `attach_backend` 要求 iommu 设备有 `dma_port`，按 `viot_endpoint(bdf,
  start_bus)` 调 `set_stream`，并包装 `AccessPlatformBackend`；无 iommu 设备
  用 KVM host memory 的 identity `DmaPortGuestMem`。DPU `InnerVirtioBlk`
  通过 `context.translation`（program + endpoint）翻译描述符，不再持有
  `IovaMap`；`endpoint_memory` 通过 `PcieEndpointTranslation` 绑定端口 stream。

## DmaPort 目标泛化与同域端口

- realizer `DmaPort` 目标枚举 `MemBus(Arc<MemBus>)` 或
  `HostMemory(Arc<dyn HostMemory>)`；新增 `attach_host_memory`。HostMemory
  分支用 base/size 边界检查后 `read_bytes`/`write_bytes`（无 visible_to/
  security 元数据，跳过 security check）；MemBus 分支保持 stream initiator
  `visible_to` + `check_security`。
- `Unit::host_memory()` 默认 None；KVM `GuestMemory` 实现 `HostMemory`，
  `KvmCpu`/`X86MachineUnit::host_memory` 暴露 guest RAM；realizer 在 realize
  后从 unit_reg 收集 host_memory 到 `DomainRuntime.host_memory`。
- `BoundarySet::bind_dma_buses`：target_bus 指定或唯一 mem bus → MemBus；
  target_bus 省略且无 mem bus 且仅一个 host_memory → HostMemory；否则告警
  NotReady。
- validator 允许 `TranslationDomain` 两侧同域（root/root），DMA port 不再
  强制 requester_side != target_side；target_bus 校验在域内无 mem bus 时
  接受省略（HostMemory 目标）。
- `tests/manifest/dma_port.rs` 新增 `same_domain_root_root_port_targets_host_memory`
  （root/root TranslationDomain + DmaPort 绑定 DRAM HostMemory + DmaPortGuestMem
  读写）与 `author_iommu_sugar_synthesizes_translation_domain_and_dma_ports`。

## expanded manifest 与 author sugar

- `Expander::expand` 调用 `synthesize_iommu_boundaries`：扫描 unit config
  `iommu = "<iommu unit>"`，按 iommu 分组生成
  `BoundaryKind::TranslationDomain` boundary（id = iommu unit id，sides =
  [iommu 所在域, requester 域]，`translation` 空块）以及每个 requester 的
  `DmaPortDesc`：id `<unit>.dma`、requester side B、target side A、stream_id
  组内从 1 递增、translation = iommu id、target_bus None。`virtio-iommu`
  单元即使无 requester 也合成空 boundary。`expand_with_catalog` 在 composite
  展开后再跑一次幂等 sugar。
- validator `check_iommu_bindings`（对所有 expanded manifest，即使 boundaries
  为空也执行）：任何 unit config.iommu 必须存在对应 TranslationDomain
  boundary（支持 virtio-iommu unit config `translation_domain` override）且
  boundary 有至少一个 DmaPort；expanded manifest 缺 boundary/port 报错。
- 作者糖命名约定：boundary id = iommu unit id；DmaPort id = `<requester
  unit id>.dma`；显式 expanded manifest 需遵循或配置 `translation_domain`。
- 文档更新：`docs/design/memory-dma-iommu.md`、`docs/design/x86-kvm.md`、
  `docs/architecture/layering.md`、`docs/architecture/domain-execution-boundary-contract.md`、
  `docs/guides/quick-mode{,.zh-CN}.md`。

## 测试与验证

- `cargo check --workspace --all-targets`、`cargo fmt --all -- --check` 通过；
  `scripts/check-component-deps.sh` 37 crate(s) ok。
- clippy `-D warnings`：变更 foundation/simulator/组件 crate（core/component/
  virtio-api/virtio/console/rng/manifest/realizer/accel-dpu）、cpu-x86
  `--features kvm`、control/builtin/cli 全通过。
- `cargo test --workspace --lib` 全通过（含新增
  `cpu_x86 kvm::tests::guest_memory_host_view_round_trips`、virtio-iommu
  共享 TranslationState 测试）；`rhetsim-misc-hotplug-virtio-pci` lib 测试通过。
- 集成测试通过：`manifest-dma_port`(6)、`manifest-expanded`(8)、
  `manifest-expanded_load`(9)、`manifest-expanded_validation`(21)、
  `manifest-boundaries`(19)、`manifest-cross_cutting`(7)、`manifest-realize`(12)、
  `manifest-composite`(4)、`manifest-domains`(12)、`manifest-boot_plan`(15)、
  `manifest-child_domains`(8)、`manifest-power_runtime`(12)、
  `manifest-boundary_runtime`(9)、`manifest-boot_sequence`(7)、`cli-domains`(37)、
  `cli-hotplug`(1)、`cli-x86_kvm`(16，含 iommu manifest 真 KVM 启动)、
  `runtime-dpu_child`(4)、`runtime-dpu_benchmark`(1)、`runtime-composition`(3)、
  `runtime-boot_sequence`(4)、`runtime-scoped_scheduling`(8)、
  `runtime-vertical_slice`(2)、`runtime-checker_v1`(1)、
  `components-accel-npu-dma_port`(1)。
- rhetsim 分支 `declarative-convergence` 提交 `a9d1f09`，本地 dev 已快进并
  推送 `origin/dev`；dev-platform pin 更新为 `a9d1f09` 并随本批推送。后续
  step 8（x86 内建设备真实 Unit）见 [[x86-builtin-units]]。
