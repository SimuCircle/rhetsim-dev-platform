---
name: declarative-convergence
description: 声明式收敛序列（审计修复 1–11 步）的进度、已定决策与下一会话起点
metadata:
  type: project
---

# 声明式收敛序列（审计修复）

承接 [[rhetsim-framework-review]] 的审计结论，按讨论确认的 11 步把模拟器收敛到
声明式架构。任务分支 `declarative-convergence`（从 dev 265e21a 起），每批提交后
快进本地 dev；pin/推送由用户按批指示。

## 完成状态（本会话）

1. ✅ docs 批次 0：quick-mode/x86-kvm/execute 注释纯表述修复。
2. ✅ `rhetsim-realizer` 拆分：Realizer/Platform/plans/boundary 运行时/PowerManager/
   DmaPort runtime 全部迁入；manifest 只留声明层；legacy `ComponentRegistry`/`compat`/
   `UnitBuildCtx`/PCIe sidecar 与 `BusDesc::Pcie` schema、`core::bus::pcie_bus` 全部删除；
   `Platform::hot_add/hot_remove/snapshot/restore` stub 与 `PlatformSnapshot` 删除；
   component 收敛为作者/契约 API。
3. ✅ 公共 boot 层：`core::BootContext`/`LoadedBootAsset`（路径解析+SHA-256+DRAM 相对地址）；
   realizer `boot` 模块（`load_boot_context`/`write_asset_to_bus`/`patch_chosen`/
   `timebase_from_dtb`）；`BootProtocol` 契约 + `ComponentRole::BootProtocol` +
   `Unit::as_boot_protocol`；realizer 统一在 factory 后调 `prepare_boot`；x86 组件零文件 I/O；
   RISC-V/x86/CLI 全部走公共加载器。
4. ✅ 第 4 步（启动统一）：
   - 4a：Scheduler 支持 free-running scope（MTTCG 引擎改为 `Box<dyn MttcgHart>`+
     `Arc<dyn MttcgPlatform>`，`MttcgHart::into_any(self: Box<Self>)` 归还具体 hart）。
   - 4b：`RealizeCtx.hart_id`（realizer 按域内可执行单元声明序编号）；
     `RiscvCpu::realize` 自设 hartid/initiator。
   - 4c-1：`RunOptions.steps`（firmware 文档解析 `--steps`，交互=u64::MAX，批处理默认 1e8）。
   - 4c-2：`HartIrqProvider` foundation 契约（CLINT 供 timer/soft/supervisor 线+mtime，
     PLIC 供外部 context；`RiscvCpu::realize` 经 registry 自接线，**必须跳过自己的 registry
     条目**——realizer 持锁调用 realize，`Arc::ptr_eq` 判定，否则不可重入死锁）；
     `RiscvCpu::prepare_boot` 物化固件/内核（ELF/raw，entry 取 ELF 头）/DTB/initrd，
     realize 应用 a0=hartid/a1=DTB/pc=entry；machine.rs/child.rs 冗余接线删除。
   - 4c-3：根机器 MTTCG 启动改走 Scheduler free-running scope（`attach_free_running`+
     `take_free_running`+`FreeRunningScope.last_stats`），CLI 只做 hart/platform 构建与
     'static 轮询钩子（poll_units 克隆、TimingCoordinator 改 `Arc`）。
   - 4c-4（rhetsim `a83ff41`）：删除 `DocumentRoute::FirmwareBoot` 双路径、非 MTTCG
     顺序启动循环、`ChildMachine` 运行循环、`CliBootBackend`、`boot/arch` 分发器；
     root 与 active child 都走 Realizer 域 + Scheduler free-running scopes，由
     `PlatformHooks` 在 quantum 间服务 console/脚本输入/slots/power/boot sequence/
     profile hooks/dump；monitor/QMP/replay 统一到 `RunPreparation`+
     `SchedulerRuntime`；DTB 补丁（bootargs/initrd/memory/virtio/boundary/PCI/test
     finisher 与 child DTB 生成）迁入 realizer `boot_prepare`；删除 `RootConfig`/
     `BootAssets`/重复 DTB/旧 helper 与 dead-code warnings。
     关键修复：engine free-running slice 100k 指令并加 `MttcgStats.paused`（idle/hook
     deadline 返回下一 quantum，不被当作机器结束）；root 的 hook deadline 合入
     `device_next_event`；idle slice cap 与脚本输入按 guest tick 推进；child 输入使用
     child CLINT 时钟；无可用唤醒源的 WFI 按 NOP 继续执行；halt/结束时最终 UART drain；
     SiFive test finisher 可选（boot-sequence 最小 manifest）；realizer `apply_power`
     在 `power.finish` 之后才 publish boundary POWER_STATE（修复 off/on/reset 后 guest
     读到 Transitioning）；child cold boot 重载资产并记录 entry 日志、child halt 日志。
     验证：boot-matrix（custom/u74/c908-full/advanced）、active-child / -irq /
     -linux / -linux-smp、power-control、boot-sequence、集成测试 90 项、单测
     （cli 74、realizer 57、control 66、runtime 4、cpu-riscv 208）、fmt 与变更 crate
     clippy `-D warnings` 全通过。
     guest NPU KMD lost-wakeup 竞态同步修复在 dev-platform main `b6e4a05`
     （`software/npu/kmd/npu.c`：`atomic_t pending`；SUBMIT 置位、IRQ 清零、
     WAIT 等 `pending == 0`），并用重建 overlay 的 initramfs 验证 NPU 标记。
   - 4d（rhetsim `f67ba81`）：`rhetsim-core::profile` 定义 `ProfileHook`/
     `ProfileComposer`；KPU/AI2D 功能与性能模型实现 hook（自身 summary 字段、
     stage 报告写盘、detached snapshot），经 `Unit::profile_hook` 暴露；CLI
     通过 `ProfileDevice` 通用发现 hook 并注册 timing，删除 `KpuUnit`/
     `Ai2dUnit` 包装；`ProfilePerfDesc` 改为 `labels` map（`ProfileDesc` 驱动
     任意 hook/composer key）；pipeline 报告 composer 移入 `rhetsim-builtin`，
     CLI 删除对 `rhetsim-accel-kpu/ai2d`、`rhetsim-perf-kpu/ai2d` 的直接依赖。
     quick.rs 去掉 RISC-V/x86 架构特判：provider 增加 `prepares_dtb`/
     `validate_quick_boot`，x86 provider 读取 payload 分类 bzImage 并决定
     memory/vcpus/flat 默认值（缺失文件返回 `OmniError::Io` 以保持 runtime
     退出码）；`ComponentClass::boots_linux` 分类器由 x86 class 注册，CLI
     `document_boots_linux` 经 catalog 查询，CLI 删除对 `rhetsim-cpu-x86`
     的直接依赖（`kvm` feature 挂在 `rhetsim-builtin`）。
     验证：workspace `cargo check --all-targets`、fmt、变更 crate clippy
     `-D warnings`、单测（core/component/manifest/builtin 22/control 67/
     accel-kpu/ai2d/perf-kpu/ai2d/realizer/cli 67 等）与集成测试
     （manifest-profile/boot_plan/expanded/expanded_load、cli-cli_ux/
     subcommands/domains/test_driver/run/test/x86_kvm、runtime-k3_accel_platform/
     boot_sequence/hello_riscv/scoped_scheduling、perf-kpu/ai2d conformance）
     全通过；用 debug 二进制跑 canmv-k230 短 boot（1e6 steps，perf 双模型）
     端到端验证 banner 顺序、`k230-kpu`/`k230-ai2d`/`k230-pipeline` 日志字段
     与三份报告文件生成。workspace `canmv-k230/bin/platform.toml` 仍是旧构建
     产物（含已删除的 `handler`/旧 `initrd_addr`），重跑 `./run.sh build
     canmv-k230` 生成新 manifest。

5. ✅ 第 5 步（组件依赖规则，rhetsim `6bbbbd6`）：新增 foundation
   `rhetsim-pci`（PCI 契约/root complex 机制；bus-pci 保留 class/unit）、
   `rhetsim-virtio-api`（virtio backend/host/IOMMU 契约 + transport provider
   注册；virtio 组件保留 transport、设备 crate 仅依赖 API）、
   `rhetsim-riscv-isa`（cpu-riscv 与 gpgpu 共用解码器）、
   `rhetsim-arm-intc-api`（GIC trait）；所有组件去直接 core/兄弟依赖（DPU
   inner-SoC 依赖冻结在门禁例外表，留待 step 6）。KPU/AI2D 共享语义迁入
   `*-model-api`，类/功能模型留在 accel class crate；perf crate 独立，经
   `register_model_provider!` 接入（`ComponentCatalog::builtin()` 合并）。
   `rhetsim-misc-hotplug-virtio-pci` 移到 `tests/fixtures/`，只由
   `hotplug-fixture-cli` harness 通过 CLI 新增的 `register_extra_component_class`
   hook 注册；`scripts/check-component-deps.sh` 自动覆盖全部 class/model crate
   （删 `component-deps-migrated.txt`）。详见
   [[component-dependencies]]；验证：fmt/check、门禁、clippy `-D warnings`、
   workspace lib 测试与相关集成测试（hotplug/perf conformance/x86-kvm/
   ARM/PCI/GPGPU/DPU/CLI）全通过；本地 dev 已快进 `6bbbbd6`（未推送）。

6. ✅ 第 6 步（DPU 子域真实单元，rhetsim `cee365f`）：`rhetsim-kit` 增加 Rust
   composite child-domain factory API（`CompositeExpandCtx`/
   `CompositeChildDomainFactory`/`ComponentClassBuilder::composite_factory`），
   `expand_composites` 按实例 config 调用；`rhetsim-accel-dpu` factory 从 `DpuConfig`
   生成真实 units（`cpu0..3`、`dram0`、`clint0`、`plic0`、`uart0`、`virtio_sram0`、
   `service0`、`doorbell0`/`hostwin0` 与 `soc0` bridge），保留 `rhetsim-accel-dpu`、
   `rhetsim-accel-dpu-soc`、`dpu.pf`、`dpu/soc0` 命名。新增
   `rhetsim-core::service::SharedServices`（`ComponentBuildCtx.services`）连接 root
   endpoint 与 child bridge；通用 MTTCG 契约（`Unit::into_mttcg_hart`/
   `console_writer`、`HartIrqProvider` 时钟/唤醒/claim 方法、`MttcgHart::reset_state`/
   `reload_boot`、`MttcgPlatform::hart_timer_deadline`）与 `rhetsim-control::free_running`
   把任意 FreeRunning 域组装成 Scheduler scope；Scheduler 增加
   `FreeRunningLifecycle`，Off 丢弃子域状态、On 冷启动重载资产。删除 `DpuRunGate`
   （generic `RunGate` 契约仍保留给其他 adapter），删除门禁
   `COMPOSITE_INNER_SOC_DEPS` 与 DPU 的 8 个 inner-SoC 兄弟依赖；virtio API 增补
   `VirtioPciFunction` 与 net backend provider，DPU 自带 SRAM virtio-blk backend。
   `prepare_child_context` 保留显式 DTB bootargs；boot_plan/CLI active-child 正确处理
   FreeRunning child。验证：workspace check/fmt、deps gate 37 crates、clippy 变更 crate、
   workspace lib、manifest/CLI/runtime 集成测试（含新增 `runtime-dpu_child`：真实
   firmware 经 scheduler 与 host doorbell/PLIC；Off/On 状态丢弃与重载）全通过；
   本地 dev 已快进 `cee365f`（未推送）。详见 [[dpu-child-domain]]。

7. ✅ 第 7 步（DMA/IOMMU/安全，rhetsim `a9d1f09`）：`rhetsim-core::dma_port` 新增
   `DmaPortGuestMem`（实现 `GuestMem`，经 `DmaPortLookup` 执行翻译/权限/安全；
   `set_stream` 支持运行时 VIOT endpoint 绑定），realizer `DmaPort` 目标泛化为
   `MemBus` 与 host `HostMemory`（KVM `GuestMemory` 实现 `HostMemory`，经
   `Unit::host_memory` 收集并绑定），允许 requester/target 同域 root/root。
   `TranslationState`/core `Iommu` 归 `TranslationDomain` boundary（
   `IommuProgram`/`TranslationDomainLookup`，`RealizeCtx.translation_domains`），
   virtio-iommu 组件经编程 API 操作共享状态，删除 `rhetsim-virtio-api` 的
   `IovaMap`/`IovaGuestMem` 与 KVM/DPU 私有 IOVA 表；设备边界统一接收
   `DmaPortGuestMem`。expander 将作者 `config.iommu` 糖合成为显式
   `TranslationDomain` boundary + `<unit>.dma` DmaPort（standalone iommu 也生成
   boundary），validator 要求 unit `iommu` 在 expanded manifest 中有显式
   boundary+DmaPort。验证：workspace check/fmt、deps gate 37 crates、变更 crate
   clippy（含 cpu-x86 kvm/control/builtin/cli）、workspace lib、manifest/CLI/
   runtime 集成测试（含新 HostMemory 同域端口和 iommu sugar 测试、cli-x86_kvm 16
   项真 KVM iommu manifest 启动）全通过；本地 dev 已快进 `a9d1f09`（未推送）。
   详见 [[dma-iommu-security]]。

8. ✅ 第 8 步（x86 内建设备真实 Unit，rhetsim `24e9caa`，基于 `a9d1f09`）：
   `rhetsim-core::pio` 增加 `IoPortDevice`/`PioBus`/`PioHost`/
   `PioPowerAction` 契约；KVM host 持 PIO bus 并把 `IoIn`/`IoOut` 分发到设备，
   S5/reset 经共享 `KvmSharedState` power request 收敛。COM1、CMOS/RTC、
   PM timer、SMI、S5、reset、fw_cfg、KVM service 为 `rhetsim-cpu-x86` 内的
   ComponentClass Unit；PCI host 继续用 `rhetsim-bus-pci`，经 `rhetsim-pci`
   的 `pci.host:<id>` 服务共享 `PciHost` 并挂 legacy CF8/CFC decoder（0xCF9
   单字节写让给 reset）。`rhetsim-x86-kvm-service` 发布 `irqchip`/`pit`
   service config 并暴露 IRQ sink；flat payload 强制关闭 irqchip/pit 以得到
   架构 HLT exit。guest RAM/firmware flash 仍是域内存/boot 资源不是 Unit。
   platform/manifest 路径不再安装 `builtin_devices`；author expander
   `synthesize_x86_machine_units` 补齐默认显式单元，reference SoC TOML 显式
   声明；新增 expanded 无 COM1 无输出测试证明无旁路。验证：workspace check/
   fmt、workspace lib、x86 component 7 套件、manifest/CLI（`cli-x86_kvm` 17
   项）、选定 runtime 套件、deps gate 37 crates、变更 crate clippy 全通过；
   本地 dev 已快进并推送 `origin/dev`，dev-platform pin 更新为 `24e9caa` 并随
   本批推送。详见 [[x86-builtin-units]]。

9. ✅ 第 9 步（KVM pause/resume，rhetsim `2e8f7f1`，基于 `24e9caa`）：
   `ExecutionScope` 状态改为共享 clone 权威；Scheduler 删私有 scope map、
   `SchedulerRuntime` 删 `paused` bool；作用域 pause/resume 统一驱动
   `ExecutionBackend`（deterministic CPU supports_pause=true + no-op，KVM 真实
   pause/resume）；flat payload 走 deadline checker + SIGUSR1 有界 host slice，
   `VcpuFd` 与累计 `max_exits` 跨 slice 持久；KVM flat 默认 run_time 改 10s，
   测试/文档同步。附带修复 `--monitor-json` 初始输入模式（step 8 COM1 console
   暴露后）；本地 dev 已快进并推送 `origin/dev`，dev-platform pin 更新为
   `2e8f7f1` 并随本批推送。详见 [[kvm-pause-resume]]。

## 全部步骤

10. ✅ 第 10 步（entry/control 清层，rhetsim `c7d8241`，基于 `2e8f7f1`）：纯值 slot schema（SlotBdf/SlotWindow/SlotPowerState/SlotSpec）
   迁入 `rhetsim-core::slot`，manifest 删除 hotplug 依赖并 re-export schema，
   hotplug 保留运行时 controller；CLI 生产依赖收敛为 foundation/simulator/
   `rhetsim-builtin`，RISC-V boot adapter 经 `rhetsim-builtin::boot` façade；
   mock CPU 与 hotplug fixture 不再进入生产 catalog（builtin/CLI 测试覆盖），
   文档同步；本地 dev 已快进并推送 `origin/dev`，dev-platform pin 更新为
   `c7d8241` 并随本批推送。详见 [[entry-control-layering]]。

11. ✅ 第 11 步（门禁+文档收敛，rhetsim `4d02f3d`，基于 `c7d8241`）：
  新增 `scripts/check-layer-deps.sh` 校验 foundation/simulator/CLI/manifest
  依赖方向并接入 CI 与 dev-platform `sim.sh`；`docs/architecture/layering.md`
  明确依赖规则与门禁、realizer 表述为当前已落地实现；quick-mode 中英文、
  `docs/design/x86-kvm.md`、dev-platform `docs/status/coverage.md` 口径更新
  （MachineProvider/统一 execute、显式 x86 units/PIO/KVM service/pause、
  DPU 真实 child-domain units/FreeRunning lifecycle、无 `DpuRunGate`）。验证：
  layer gate、component deps gate 37 crates、fmt、status check、a6-coverage
  通过；本地 dev 已快进并推送 `origin/dev`，dev-platform pin 更新为 `4d02f3d`
  并随本批推送。详见 [[layer-gate-docs]]。

## 会话起点（供下一会话）

- 当前分支 `dev`；本地 dev = `e7ea136`（component-kit crate 改名：
  `rhetsim-kit` / `rhetsim-kit-macros` / `rhetsim-component-conformance`，
  并把 `templates/component-timer` 改为 `templates/timer`、修复模板 manifest
  测试），已推送 `origin/dev`；dev-platform pin 更新为 `e7ea136` 并随本批推送。
- 11 步序列已全部完成。
- 构建/测试用私有 `CARGO_TARGET_DIR=/tmp/rhetsim-build-target`（重建较慢，别用管道 grep
  包 cargo test，直接 `| grep -E "test result|FAILED"` 输出会在 EOF 落盘）。
- 与 [[component-platform-vision]]、[[mttcg]]、[[boot-sequencer]] 相关。
