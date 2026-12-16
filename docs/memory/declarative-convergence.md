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
4. ◐ 第 4 步（启动统一），已完成：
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

## 剩余工作（按序）

**4c-4 删除 `DocumentRoute::FirmwareBoot` 双路径**：非 MTTCG 顺序启动循环、
`ChildMachine` 运行循环、`CliBootBackend`、`boot/arch` 分发器全部拆除；active child
走 realizer 域 + free-running scope（子域并发需给 Scheduler 增加跨 scope 的 stop
传播/线程化引擎调用）；monitor/QMP 统一到 `SchedulerRuntime`；**DTB 补丁（bootargs/
initrd/virtio/boundary 节点）迁入平台**——当前 CLI 在 realize 后覆写补丁 DTB，realizer
读到的是原始文件；`RootConfig`/`BootAssets` 遗留字段随循环删除。

**4d**：KPU/AI2D 通用 hook（`ProfileDesc` 驱动，删除 `KpuUnit`/`Ai2dUnit` 具体包装，
报告格式走 component/profile 接口）；quick.rs 去架构特判（删除 CLI 对
`rhetsim-cpu-x86` 的直接依赖，bzImage 判定由 x86 BootProtocol/provider 负责）。

**5 组件依赖规则**：IP class crate 只依赖 `rhetsim-component` façade + allowlist
foundation（架构基础如 tcg/cpu-profile/fdt 可放行），不得直接依赖 core 或兄弟组件；
新增 foundation 契约 crate `rhetsim-pci`、`rhetsim-virtio-api`（host/transport 实现留组件）；
**模型 crate 保持独立**（性能模型将来可能用 SystemC/SystemVerilog），只依赖
foundation/模型 API/自有技术栈，经 model-provider 契约接入；`rhetsim-disk-image` =
共享支持库；`rhetsim-misc-hotplug-virtio-pci` 降级为测试 fixture（移出 components/
与 `rhetsim-builtin`，只由 hotplug 测试注册）；门禁全量覆盖所有 class/model crate。

**6 DPU 子域真实单元**：`rhetsim-accel-dpu` 子域含真实单元（cpu0..3、DRAM、CLINT、
PLIC、UART、virtio SRAM、service/bridge），FreeRunning scope 由统一 Scheduler 驱动；
composite 展开 API 允许组件生成子域（DpuConfig 的 Rust 回调/factory，不只静态 JSON）；
`DpuRunGate` 退休或并入 Scope/Platform 电源；电源语义 Off 丢状态、On 冷启动重载资产；
kind/边界命名保持兼容（DC-1 断言/日志同步）。

**7 DMA/IOMMU/安全**：设备边界不得有裸 `GuestMem`/私有 `IovaMap`；初始用
`DmaPortGuestMem` 实现 `GuestMem` 走 `DmaPort`；`TranslationState`/core `Iommu` 归
`TranslationDomain` boundary，virtio-iommu 组件经运行时编程 API 操作共享状态；expanded
manifest 必须显式含 `TranslationDomain`+`DmaPort`（`iommu` 作者糖可合成）；`DmaPort`
目标泛化支持 `MemBus` 与 KVM `HostMemory`；允许 requester/target 同域（root/root）。

**8 x86 内建设备真实 Unit**：foundation 增加 I/O port 契约（PioBus/IoPortDevice）+ KVM
host attach（I/O exit 分发）；COM1/CMOS/RTC/PM timer/SMI/S5/reset/fw_cfg/PCI host 全部
ComponentClass Unit；KVM 内核 PIC/IOAPIC/LAPIC/PIT 作为 KVM service unit；guest RAM/
firmware flash 是域内存资源不是 Unit；无 `builtin_devices` 旁路。

**9 KVM pause/resume**：普通 pause 在 step 边界冻结，in-flight 立即中断走 force/cancel；
deterministic CPU `supports_pause()=true` + no-op pause/resume（契约统一）；scope/backend
状态统一到单一 `ExecutionScope` 权威（删 Scheduler 私有 scope map 与 `SchedulerRuntime`
paused bool）；flat payload 走有界 host slice 尊重 `exec(budget_ns)`（deadline checker/
SIGUSR1/worker 中断阻塞的 `KVM_RUN`，保留 `VcpuFd`、`max_exits` 跨 slice 持久）；x86 KVM
flat 默认 run_time 调 10s，同步测试与文档。

**10 entry/control 清层**：manifest 自持 slot 声明 schema（删 manifest→hotplug 依赖，
hotplug 保留运行时 controller，foundation 只放纯值契约）；mock CPU 与 hotplug fixture
移出生产 catalog；CLI 生产依赖只留 foundation/simulator/`rhetsim-builtin`。

**11 门禁+文档收敛**：layer 依赖检查（foundation 不依赖 simulator/components/entry；
simulator 不依赖具体组件；CLI 不直接依赖组件/测试 fixture；manifest 不依赖 realizer）；
layering.md 的 realizer 不再是 future；quick-mode/x86-kvm/覆盖矩阵口径更新。

## 会话起点（供下一会话）

- 分支 `declarative-convergence`；本地 dev = `8a8f3bd`（未推送）；origin/dev 落后两个
  提交（`5cd77ee`、`8a8f3bd`）；dev-platform pin 仍在 `efd3b73`（origin/main = `39ac0d2`）。
  下一批完成后按用户指示 pin/推送。
- 构建/测试用私有 `CARGO_TARGET_DIR=/tmp/rhetsim-build-target`（重建较慢，别用管道 grep
  包 cargo test，直接 `| grep -E "test result|FAILED"` 输出会在 EOF 落盘）。
- 与 [[component-platform-vision]]、[[mttcg]]、[[boot-sequencer]] 相关。
