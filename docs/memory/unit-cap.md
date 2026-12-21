---
name: unit-cap
description: UNIT-CAP 收口（2026-12-21）：Unit trait 收窄为身份+生命周期，横切能力经 capability<T> 注册表查询，UnitCaps 从注册视图派生，吸收 into_any/shared_handle/into_mttcg_hart 逃生口，UNIT-001 棘轮门禁与死代码清理
metadata:
  type: project
---

# UNIT-CAP 收口：Unit 能力注册表、派生 UnitCaps 与棘轮门禁（2026-12-21）

**范围：** 2026-12-20 模拟器评审 simulator-closeout track 第 14 项：
`Unit` trait 只保留身份与生命周期，横切能力改走类型化 capability
注册表；`UnitCaps` 从已注册视图派生；吸收 `into_any`/`shared_handle`/
`into_mttcg_hart` 逃生口；新增“Unit 方法数不增长”棘轮门禁；迁移全部
Unit impl 与调用点，保持插件 ABI v1 不变；随路清理死代码
（SimClock/vm_exit/unit_thread/bus-pci 旧模型/MemSpace）。

## 实施

- **能力注册表（`foundation/rhetsim-core/src/capability.rs`）**：
  - `Unit` trait 收窄为身份+生命周期 9 个方法：`id`、`kind`、`realize`、
    `unrealize`、`reset`、`quiesce`、`reset_on_domain_lifecycle`、
    `set_power`、`shutdown`；supertrait 为 `Send + Sync + Any +
    UnitCapabilities`。
  - `UnitCapabilities`（对象安全）返回每类型静态 `CapabilityTable`；
    `unit_capabilities!` 宏生成静态表，字段覆盖 mem_target/irq_source_descs/
    irq_sink/console_io/console_writer/shutdown_sink/host_memory/run_gate/
    execution_backend/debug_backend/boot_protocol/machine_control/
    irq_provider/irq_controller/timer_source/transaction_engine/timing_model/
    metrics_source/profile_hook/slot_endpoint/snapshot/properties/host_poll/
    stream_control/boot_limit/composite/mttcg_hart/shared<T>。
  - 查询接口：`RefCapability`/`MutCapability`/`OwnedCapability`/
    `IntoCapability` 与 `impl dyn Unit` 的 `capability::<T>()`/
    `capability_mut::<T>()`/`capability_owned::<T>()`/
    `into_capability::<T>()`/`caps()`/`shared::<T>()`；`UnitExt` 为具体
    `Unit` 类型提供同构查询。新增能力 trait `SnapshotStore`、
    `UnitProperties`、`HostPoll`。
  - `UnitCaps` 由 `CapabilityTable::caps()` 从实际注册视图派生：
    `ADDRESSABLE`（mem_target 返回 Some）、`EXECUTABLE`（execution_backend
    或 mttcg_hart）、`IRQ_SOURCE`（irq_source_descs 返回非空）、`IRQ_SINK`、
    `COMPOSITE`、`DEBUGGABLE`、`SNAPSHOTTABLE`、`TRANSACTIONAL`、`TIMED`、
    `IRQ_PROVIDER`。旧 `fn caps(&self)` 手写实现全部删除；无对应视图的旧
    声明不再虚报（如 Dram/Gddr/Sram 的 SNAPSHOTTABLE、Gpgpu 的
    ADDRESSABLE、VirtualCpu 的 DEBUGGABLE 等）。
  - 吸收逃生口：删除 `Unit::into_any`（`MttcgHart::into_any` 保留）、
    `Unit::shared_handle` 改为类型化 `shared::<T>()` 注册/查询（含
    `VirtioPciHostHandle`、`Mutex<PciHost>`、`Plic`/`Clint`、K230 media
    inner、DPU `VirtioService`）；`Unit::into_mttcg_hart` 改为消耗式
    `MttcgHartCapability`（input 为 `(hart, Arc<dyn MttcgPlatform>)`）。
  - 插件 ABI 不变：`foundation/rhetsim-plugin-abi` 零改动；
    `PluginUnit` 仍按 ABI 声明的 `caps`（ADDRESSABLE/IRQ_SOURCE）通过条件
    getter 暴露能力并派生 `UnitCaps`。
  - 迁移全部 Unit 实现与调用点（101 处 `unit_capabilities!` 注册，含
    components/simulator/foundation/tests/fixtures/templates）；CPU 的
    debug/snapshot/mttcg、x86 属性与 VirtioPciHost shared handle、host poll、
    property/迁移调用点均改为 capability 查询。两个模板同步迁移注册，并修复
    `templates/plugin-timer-rs` 既有的 `RhStr` borrow 编译错误。
- **棘轮门禁与文档**：
  - `rhetsim/scripts/check-arch-contracts.py` 新增 `UNIT-001`：解析
    `foundation/rhetsim-core/src/unit.rs` 的 `pub trait Unit` 方法集合，
    方法数超过 9 或出现生命周期基线之外的方法即失败；`--self-test` 增加
    第 10 个方法 `timeout_hint` 的负例与干净夹具。
  - 更新 `docs/architecture/layering.md`、`docs/guides/component-dev-guide(.zh-CN).md`、
    `docs/design/cpu.md`、`docs/design/x86-kvm.md`，记录能力注册表、
    派生 `UnitCaps`、`UNIT-001` 与插件 ABI 兼容约束。
  - dev-platform 门禁同步：`scripts/lib/check_5a_invariants.py` 识别
    `ExecutionBackendCapability`；`scripts/lib/check_cpu_mod_invariants.py`
    校验 capability 注册表导出与 CLI `MachineCoreControlCapability` 查询
    （`--self-test` 夹具同步）。
- **死代码清理**：
  - 删除 `MemSpace`/`Mapping`/`MemAccess` 与 `RealizeCtx.mem_space` 字段，
    所有 `RealizeCtx` 构造点与 prelude 导出同步清理。
  - 删除 `rhetsim-bus-pci` 旧模型 `PcieRootComplex`/`PcieEndpoint`/
    `PcieDevice`/`PcieConfigSpace`/`PcieBar`/`Bdf`；`tests/unit/rhetsim-bus-pci/tests.rs`
    改为 `PciHostUnit`+`PciFunction` ECAM/MMIO 覆盖，`tests/runtime/pcie_device_access.rs`
    与 `tests/runtime/arm_soc.rs` 迁移到 `PciHostUnit`/`PciHost` 新模型。
  - `SimClock` 保留（scheduler/control 活跃使用）；`vm_exit.rs`/
    `unit_thread.rs` 已不存在（仅历史归档文档提及）；`overlap_policy`
    保留（MemBus 活跃使用）。

## 测试与验证

- 新增/更新测试：
  - `foundation/rhetsim-core/src/capability.rs` 单测：`caps()` 从注册视图
    派生、动态条件 getter（OptionalMemUnit）、consume/mttcg_hart 派生
    EXECUTABLE、composite 标记、属性能力、类型化 shared handle 按类型
    查询与缺失返回 None。
  - `tests/unit/rhetsim-bus-pci/tests.rs`：新模型 ECAM 读写、未知 BDF
    全 1、BAR MMIO 路由；runtime PCIe 测试改用 `PciHostUnit` 后保持原覆盖。
  - 模板 `templates/timer` cargo test（conformance + manifest）、
    `templates/plugin-timer-rs` cargo check 通过；插件 ABI diff 为 0。
- 验证门禁：`cargo fmt --all -- --check`、`cargo test --workspace
  --no-fail-fast`（417 result ok）、`cargo clippy --workspace --all-targets
  -- -D warnings`、`scripts/check-arch-contracts.py --self-test` 与正式检查、
  `scripts/check-layer-deps.sh`、`scripts/check-component-deps.sh`、
  `scripts/check-doc-crates.py`、dev-platform `check_5a_invariants.py` 与
  `check_cpu_mod_invariants.py` 自测+正式检查、`./run.sh verify-lock`、
  `./run.sh status check` 全部通过。

## 提交（上一轮，已撤销）

- rhetsim `unit-cap` / `dev`：`734dbb71` `feat(core): close Unit capability
  registry`；`main` 合并 `dev`（`6e9bf6f0`）。
- dev-platform pin rhetsim `734dbb71`。

## 细化方案与实施（2026-12-21）

> 说明：上一轮收口的 commit/push 曾撤销；下文细化方案已实施并重新提交。前文“提交（上一轮，已撤销）”为历史记录。

**目标。** 设备能力声明收敛为单一来源：Unit 类型通过
`rhetsim_kit::unit::unit_capabilities!` 注册视图，宏同时生成运行时
`UnitCapabilities` 与静态 `UnitCapsSchema::declared_caps()`；
`ComponentClass` 通过 `.unit_caps::<T>()` 从同一 schema 派生 caps，
插件/动态 class 保留 `.explicit_caps(...)`。

### 实施

- **Schema 与宏命名空间**：
  - `rhetsim-core::unit` re-export `unit_capabilities!`，kit 根级
    `rhetsim_kit::unit_capabilities!` re-export 删除；调用点改为从
    `rhetsim_kit::unit` 导入/全路径调用（templates 同步）。
  - 新增非对象安全的 `UnitCapsSchema: Sized`：静态 `capability_table()` 与
    默认 `declared_caps()`；`unit_capabilities!` 同时实现
    `UnitCapsSchema` 与对象安全 `UnitCapabilities`，共享同一静态表。
  - `CapabilityTable::declared_caps()` 按注册条目派生静态 `UnitCaps`；
    运行时 `CapabilityTable::caps(unit)` 从 declared 出发，仅按动态
    `mem_target`/`irq_source_descs` getter 收窄，保证运行时 ⊂ 声明。
- **Class caps 派生与显式入口**：
  - `ComponentClassBuilder::unit_caps::<T>()` / `unit_caps_from(fn)` 设置
    `caps = declared_caps()` 并保存 `caps_schema: Option<fn() -> UnitCaps>`；
    `ComponentClass::schema_declared_caps()` 供 conformance 比对。
  - 内置组件 class 全部从 `.caps(...)` 迁到 `.unit_caps::<T>()`；DPU
    bridge helper 改为泛型 schema；virtio-net/blk 传输类经
    `VirtioTransportOps::{mmio_unit_caps,pci_unit_caps}` 从
    `VirtioMmioUnit`/`VirtioPciUnit` schema 派生；
    `rhetsim-plugin-host` 插件 class 用 `.explicit_caps(caps)`；x86 fallback
    class 与测试/fixture 使用 `explicit_caps`；templates 使用 `.unit_caps`。
  - 同步修正陈旧声明：Gpgpu class 去掉无视图的 `ADDRESSABLE` 及
    `Memory`/`TimingModel` roles；Sram 等不再虚报 `SNAPSHOTTABLE` 等。
- **运行时 caps 单一入口**：
  - 新增 `UnitCaps::of(&dyn Unit)`；删除 `impl dyn Unit::caps()` 与
    `UnitExt::caps()`；迁移平台与测试调用点（`registry`、`execute/build`、
    `free_running`、`attach/lifecycle`、`attach/root`、CPU contract tests）。
- **Conformance 与 role 校验**：
  - `check_realize` 校验：schema caps 与 class caps 相等、运行时 caps ⊂
    class caps、每个声明的 UnitCaps 位有对应实际视图/能力、role↔能力一致
    （Executable/IrqSource/IrqSink/IrqProvider/TimerSource/Memory/MainMemory/
    Console/ShutdownSink/BootProtocol/Debuggable/Composite/TimingModel/
    SystemDescriber；MmioDevice/DmaInitiator 为 advisory）。
  - 新增 role 不匹配负例测试与 builtin catalog schema caps 一致性测试。
- **棘轮门禁**：
  - `check-arch-contracts.py` 新增 `UNIT-002`：扫描 `impl ... Unit for ...`
    块，禁止 `fn caps(` 与 `fn as_*` 旧能力方法回归；基线为 0（当前工作区
    已无存量），`--self-test` 增加负例。
  - `UNIT-001` 保持 `Unit` trait 9 方法锁定；dev-platform
    `check_cpu_mod_invariants.py` 增加 `UnitCapsSchema` 导出检查。
- **其他**：`OmniError → RhetError` 不并入本批，已作为独立
  `error-rename` 轮完成（`a9536b15`，见 `docs/memory/error-rename.md`）；
  capability `extra` 逃生口暂不提供（10 个位均有视图）；
  wrapper Unit 手工转发保持现状。

### 验证

- `cargo fmt --all -- --check`
- `cargo test --workspace --no-fail-fast`（417 result ok）
- `cargo clippy --workspace --all-targets -- -D warnings`
- `templates/timer` cargo test、`templates/plugin-timer-rs` cargo check
- `scripts/check-arch-contracts.py --self-test` + 正式检查（含 UNIT-002）
- `scripts/check-layer-deps.sh` / `check-component-deps.sh` / `check-doc-crates.py`
- dev-platform `check_5a_invariants.py` / `check_cpu_mod_invariants.py`
  自测 + 正式检查

### 提交

- rhetsim `unit-cap` / `dev`：`10272616` `feat(core): unify capability schema
  and class caps`；`main` 合并 `dev`（`5a06ef12`）。
- dev-platform pin rhetsim `10272616`。
