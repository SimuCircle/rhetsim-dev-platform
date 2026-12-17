---
name: dpu-child-domain
description: Step 6 DPU child-domain real units, composite factory, shared services, scheduler free-running lifecycle (rhetsim cee365f)
metadata:
  type: project
---

# DPU 子域真实单元与 composite factory（step 6，rhetsim `cee365f`）

## Composite factory API

- `rhetsim-component::class` 新增 `CompositeExpandCtx`（parent_domain/unit_id/kind/config）、
  `CompositeChildDomainFactory`（闭包 blanket impl）及
  `CompositeClassDesc.child_domain_factory: Option<Arc<dyn ...>>`；
  `ComponentClassBuilder::composite_factory(ports, factory)`；
  `static child_domain` JSON 仍保留给旧组件。
- `rhetsim-manifest::composite::expand_composites` 对每个实例调用 factory 生成 child domain
  template；错误带 kind/unit id。DPU `composite_desc()` 只设置 factory 和 `pf` port
  （child_view `soc0`）。
- DPU factory `dpu_child_domain` 从 `DpuConfig` 生成：
  - `soc0`（`rhetsim-accel-dpu-soc` 真实 bridge/anchor）、`service0`
    （`rhetsim-accel-dpu-service`）、`doorbell0`（`rhetsim-accel-dpu-doorbell`）、
    `dram0`（`rhetsim-mem-dram`，16/64 MiB @0x80000000）、`clint0`
    （`rhetsim-intc-clint` 4 harts @0x90000000）、`plic0`
    （`rhetsim-intc-plic` 64 sources/8 contexts @0x92000000）、`uart0`
    （`rhetsim-io-uart` @0x93000000）、`virtio_sram0`（`rhetsim-mem-sram` 16 MiB
    @0x94000000）、`cpu0..3`（`rhetsim-cpu-riscv`），inner virtio 时再加
    `hostwin0`（`rhetsim-accel-dpu-hostwin` @0x98000000）；
  - mem bus `soc-bus`（initiators cpu0..3，targets 覆盖所有内存/设备）与 irq bus
    `soc-irq`（uart0 -> plic0 irq 10）；
  - `execution = { local = "free_running" }`；
  - `inner_os` 生成固定地址 boot 资产（fw_jump/0x80000000、Image/0x80200000、
    inner.dtb/0x82200000、initramfs/0x83000000），`firmware` 或环境变量 fallback 生成
    bare-metal firmware boot。component factory 不再读 `inner_os`/固件文件，boot 层统一加载；
    `prepare_child_context` 在显式 DTB 且未给 `append` 时保留原 `/chosen/bootargs`。
  - `rhetsim-mem-sram` 实现 `HostMemory`，factory 暴露 host view，供 bridge 绑定。
- 兼容命名保持：`rhetsim-accel-dpu`、`rhetsim-accel-dpu-soc`、`dpu.pf`
  boundary side b `dpu/soc0`。

## SharedServices 与桥接

- `rhetsim-core::service::SharedServices`（type-erased `BTreeMap<String, Arc<dyn Any +
  Send + Sync>>`，带 `HostMemoryService`/`MemTargetService` 包装）；
  `ComponentBuildCtx.services` 传入组件 factory。
- Realizer 每次 realize 创建 `SharedServices`，内存 factory 完成后发布
  `mem_target:<qid>` / `host_memory:<qid>`；DPU root factory 发布
  `dpu.bridge:<child_domain>`（`DpuBridge`）。
- root `RiscvSocDevice` 保留 PCIe config/MSI-X/SR-IOV/DMA/virtio functions（DMA/共享窗口/
  virtio service 经 `DpuMemory` deferred handle，child 绑定后生效；独立单测使用本地 `DpuMemory`）。
- child `soc0::realize` 从 services 取 `dram0`/`virtio_sram0` HostMemory 绑定 bridge，
  扫描 registry 绑定 PLIC `IrqSink`、CLINT `time_source`、UART `ConsoleIo`；启动 UART
  input FIFO 线程并暴露 `console_writer`（`DpuUartSink`，log 或 stdout）；`service0` 暴露
  `VirtioService`；`doorbell0` 读写共享 root `State.host_doorbell`、发 MSI-X、lower PLIC；
  `hostwin0` 映射 outer guest RAM；`soc0` 仍为 PCIe boundary side b view。

## 统一 Scheduler FreeRunning 与电源语义

- 通用契约：`Unit::into_mttcg_hart(self, hart, platform)`、`Unit::console_writer()`
  （`rhetsim-core`）；`HartIrqProvider` 增加 `tick`/`shared_clock`/`hart_timer_deadline`/
  `set_wake_hook`/`set_smp_claim`（CLINT/PLIC provider 实现）；
  `MttcgPlatform::hart_timer_deadline`；`MttcgHart::reset_state`/`reload_boot`。
- `rhetsim-cpu-riscv::mttcg::RiscvMttcgHart` 实现 `MttcgHart`（wake_deadline 合并
  platform CLINT deadline + stimecmp；reset/reload_boot）；CPU `Unit::into_mttcg_hart`
  返回该 adapter；CLI 原有 root/active-child adapter 保留。
- `rhetsim-control::free_running` 通用扫描 `ExecutionScopeKind::FreeRunning` 域 scope：
  构造 `DomainMttcgPlatform`（providers/console）、消耗 executable CPU units 为 harts、
  生成 `FreeRunningScope`（Safe/Div/10MHz tuning、console_out 来自 `console_writer`）与
  `DomainScopeLifecycle`，放入 `BuiltPlatform.free_running` /
  `free_running_lifecycles`；不再需要组件特判。
- `rhetsim-runtime::scheduler` 增加 `FreeRunningLifecycle` trait、`attach_lifecycle`、
  `has_lifecycle`；`stop_scope` 触发 `power_off`（丢弃状态），`restart_scope` 从 Stopped
  触发 `cold_boot`（重置+重载 boot 资产）；`stop_scope_preserving_state` 供 `execute`
  收尾不触发断电语义。`DomainScopeLifecycle::discard` 重置非 CPU units、clear 所有域
  host_memory、reset harts；`cold_boot` 对每 hart `reload_boot(BootContext)`。
- `DpuRunGate`、`RiscvSocOptions.run_gate` 与 DPU `run_gate()` 全部删除；generic
  `RunGate`/`Platform::bind_domain_run_gate` 保留给其他 adapter 与既有 power_runtime
  测试，但 DPU 不再绑定 gate。
- CLI boot active-child 列表过滤 FreeRunning scope 域（由 generic builder 驱动）；
  `BootDomainOps::reset_domain` 对 `scheduler.has_lifecycle(scope)` 域直接 no-op，由
  scheduler lifecycle 完成 Off/On。`boot_plan` active-child 策略允许 `rhetsim-accel-dpu-*`
  与 `rhetsim-mem-sram` child units。

## virtio API 契约补齐与 DPU 依赖收缩

- `rhetsim-virtio-api`：`VirtioPciFunction` trait（set_multifunction/set_interrupt_line/
  reset_vf/backend_stats），transport ops 增加 `virtio_function`；`net` 模块把
  `NetBackendKind` 移入 API，增加 `VirtioNetOps` linkme provider、
  `register_virtio_net_provider!`、`net_backend`。`rhetsim-virtio` 实现新 transport op；
  `rhetsim-virtio-net` re-export `NetBackendKind`、注册 provider 并提供 `register()` anchor。
- DPU 不再普通依赖 8 个 inner-SoC 兄弟 crate（cpu-riscv/intc-clint/intc-plic/io-uart/
  mem-dram/virtio/virtio-net/virtio-blk）；dev-dependencies 仅 virtio/virtio-net 用于单测
  provider link。DPU 自带 `SramVirtioBlk`；X86 KVM `VirtioPciHost`/tests 正常。
- `scripts/check-component-deps.sh` 删除 `COMPOSITE_INNER_SOC_DEPS` 冻结表，37 crates
  全部通过严格规则。
- `entry/rhetsim-builtin::builtin_catalog()` 显式引用 `rhetsim_virtio::register` 与
  `rhetsim_virtio_net::register` anchor，防止 linkme provider 被链接器裁剪（tests
  `dpu_benchmark` 也调用 anchor）。

## 测试与验证

- 新增 `tests/runtime/dpu_child.rs`：真实 child units、generic free-running scope（4 harts）、
  Off 清空 DRAM/harts、On 重新加载 firmware、真实 `hetero.bin` firmware 经 scheduler 运行并
  通过 host doorbell/PLIC 完成 legacy ring ADD；可选 `RHETSIM_INNER_OS_DIR` 测试 OpenSBI
  S-mode handoff（`Next Address 0x80200000`）与 `virtio_inner` bridge build（默认 skip；
  本地另验证 `service0`/`hostwin0` 与 multifunction virtio-blk 函数创建，未作为门禁）。
- 恢复并适配 DPU crate 21 个低层单测（PCI/DMA/IOMMU/SR-IOV/FLR/virtio VF/service/OS 镜像
  校验）；composite NPU 静态模板回归通过。
- 已通过：workspace `cargo check --all-targets`、`cargo fmt --check`、deps gate 37 ok、
  变更 crate clippy `-D warnings`、workspace lib 测试、集成测试 manifest-composite/
  boot_plan/child_domains/power_runtime/boundary/expanded/realize、cli-domains(37)、
  cli-x86_kvm(16)、runtime-dpu_child/benchmark/checker_v1、runtime-composition/
  hello_riscv/boot_sequence/scoped_scheduling/vertical_slice、cli-hotplug 等。
- rhetsim branch `declarative-convergence` 提交 `cee365f`，本地 dev 已快进 `cee365f`
  （未推送）；dev-platform pin 仍未变（`efd3b73`）。下一步 7（DMA/IOMMU/安全）。
