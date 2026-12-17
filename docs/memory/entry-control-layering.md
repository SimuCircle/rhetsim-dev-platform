---
name: entry-control-layering
description: step 10 entry/control 清层：slot schema 归 manifest+foundation 纯值、CLI 生产依赖收敛与 fixture 移出生产 catalog
metadata:
  type: project
---

# Entry / control 清层（声明式收敛第 10 步）

rhetsim `c7d8241`（基于 `2e8f7f1`），本地 dev 已快进并推送 `origin/dev`；
dev-platform pin 更新为 `c7d8241` 并随本批推送。

## slot 声明 schema 与 foundation 纯值

- 将纯值 slot 声明契约 `SlotBdf`/`SlotWindow`/`SlotPowerState`/`SlotSpec`
  迁入 foundation `rhetsim-core::slot`（serde 由 core `serde` feature 控制）。
- `rhetsim-manifest` 删除 `rhetsim-hotplug` 普通依赖；data 模块与 crate root
  重新导出 slot schema（`rhetsim_manifest::SlotSpec` 等），manifest 自持声明
  schema。
- `rhetsim-hotplug` 删除 `SlotSpec` 等声明定义，改为 re-export foundation
  纯值；保留 `SlotPresence`/`SlotAttention`/`SlotLifecycle`/`SlotAction`/
  `HotplugController` 等运行时 controller/状态机并启用 core serde feature。
- control/CLI 现有 `rhetsim_hotplug::SlotSpec` 路径保留兼容（同一类型）。

## CLI 依赖清层

- `entry/rhetsim-cli/Cargo.toml` 普通依赖只保留 foundation
  （core/component/fdt/pci/virtio-api/plugin-host/cpu-profile）、simulator
  （manifest/realizer/control/hotplug/runtime/dtb/ip/qemu-adapter）与
  `rhetsim-builtin`；删除 20+ 直接组件依赖与 fixture 依赖，新增
  `rhetsim-virtio-api` 替代 `rhetsim-virtio`/`rhetsim-virtio-net` 的常量与
  `NetBackendKind` 引用。
- `rhetsim-builtin` 增加 `boot` façade（`src/boot.rs`）：
  仅向 CLI 转出 RISC-V boot adapter 需要的具体类型（`RiscvCpu`/`Clint`/
  `Plic`/`SiFiveTest`/`ResetRequest`/`AtomicMonitor`/`csr`）；CLI
  `mttcg.rs`、`boot/platform.rs`、`lib.rs` 改为经 `rhetsim_builtin::boot`
  引用，源码不再直接依赖组件 crate。
- 清理 CLI logging 中已被 `rhetsim` 前缀覆盖的旧模块 target 字符串；删除
  workspace 中不再被引用的 `rhetsim-io-i2c-dw`/`rhetsim-io-k230-media`/
  `rhetsim-misc-k230` workspace dependency 条目。

## fixture 移出生产 catalog

- `entry/rhetsim-cli/src/composition/catalog.rs` 移除 mock CPU 注入；
  `catalog()` 只听 `rhetsim-builtin::builtin_catalog()` + extra hook + plugins。
- `rhetsim-builtin` 与 CLI 新增 `production_catalog_excludes_test_fixtures`
  测试：生产 catalog 不含 `rhetsim-cpu-mock` 与
  `rhetsim-misc-hotplug-virtio-pci`，保留 `rhetsim-cpu-riscv`。
- CLI 单元测试与 `tests/cli/domains.rs` 的 scope fixture 改用生产
  `rhetsim-cpu-riscv` kind；hotplug fixture 仍只经
  `register_extra_component_class` harness 注册，不进入生产 catalog。
- 文档更新 `docs/architecture/layering.md`（slot 纯值/foundation 规则与 CLI
  生产依赖边界）。

## 验证

`cargo check --workspace --all-targets --features rhetsim-cpu-x86/kvm`、
`cargo fmt --all -- --check`、workspace lib、deps gate 37 crates、变更 crate
clippy `-D warnings`；集成测试 manifest-slots/expanded/expanded_load/
expanded_validation/power_runtime、cli-domains/hotplug/x86_kvm/monitor/qmp/
run/cli_ux/subcommands、runtime-hello_riscv/composition/boot_sequence 全通过。

相关：[[declarative-convergence]]、[[component-dependencies]]、[[kvm-pause-resume]]。
