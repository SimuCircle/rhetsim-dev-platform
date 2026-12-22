---
name: a7-plugin-abi
description: A7.1（2026-12-15）：动态插件 C ABI v1、dlopen loader/ComponentClass 桥、Rust Plugin API、Rust/C 模板、static/dynamic parity 与 --plugin 启动加载
metadata:
  type: project
---

# A7.1：动态插件 ABI v1（2026-12-15）

**范围：** A7 第一阶段（设备类组件动态插件）；A7.2 IP 包/本地 IP 库/控制面、
A7.3 动态拓扑与外部 Domain/CXL 不在本轮。实现分支 `a7-plugin-abi`（从 `dev`
`b086331` 创建）。

## 实现内容

- **`foundation/rhetsim-plugin-abi`**
  - ABI `1.0` 常量/错误码/category/role/caps/fidelity/concurrency 位定义，
    `#[repr(C)]` 类型：`RhStr`、`RhErrorV1`（host-owned bounded message
    buffer）、`RhHostApiV1`（log）、`RhHostUnitV1`（now_ns/trace/dma_read/
    dma_write/irq_set）、`RhUnitOpsV1`（create/destroy/validate_config/
    realize/reset/mmio_read/mmio_write/mmio_size）、`RhClassDescV1`、
    `RhPluginV1`；入口 `rh_plugin_entry_v1`（`RhPluginEntryV1`）。
  - C header `include/rhetsim_plugin.h` 与 Rust 布局/版本/错误 buffer 测试；
    静态 metadata 表类型 `Send+Sync` 允许 Rust plugin 放 static。
  - `abi_compatible`: major 必须相等、plugin minor <= host minor（当前 1.0）。
- **`foundation/rhetsim-plugin-host`**
  - libc `dlopen/dlsym/dlclose` 的 `PluginLibrary`；`load_plugin` 校验入口符号、
    struct_size、ABI 版本、plugin/class name/version、roles/caps/fidelity/
    concurrency 位、ADDRESSABLE 所需 MMIO ops、irq_ports；转换其 class 为
    `ComponentClass`（`source = External`），动态 config validator 走插件
    `validate_config`。
  - `PluginUnit` 包装 opaque handle：实现 `Unit`/`MemTarget`/IRQ source；
    host 回调绑定 `HostEnv`（clock/trace_sink/mem_bus/irq_lines），realize 时
    注入 `ctx.mem_bus` 与按端口解析的 IRQ lines；DMA 用 `MemBus::read_bytes/
    write_bytes(..., 0)`；错误码映射到 `OmniError`（`RH_ERR_PANIC` →
    “plugin panicked”）；drop 时调用插件 destroy 且保持 `Arc<PluginLibrary>`
    存活。
  - `ComponentClass` 新增 `ConfigValidator` 别名/`config_validator` 字段与
    `validate_config_value(&Value)` 方法（existing builtin `validate_config`
    fn 字段保持兼容）；manifest validator 和 conformance harness 改用该方法。
- **`foundation/rhetsim-plugin`（Rust Plugin API）**
  - `PluginError`/`guard_status`/`guard_create`/`guard_value`/`guard_destroy`/
    `guard_unit_status`/`guard_unit_value`：`catch_unwind` → `RH_ERR_PANIC`，
    统一写 host error buffer；`HostUnit` safe 回调封装；`plugin_entry` +
    `export_plugin_entry!` 宏封装 `rh_plugin_entry_v1` 与 host ABI 校验。
- **模板**
  - `templates/plugin-timer-rs`（独立 workspace，cdylib+rlib，同一个
    `TimerModel` 提供静态 `ComponentClass` 与动态插件类）。
  - `templates/plugin-timer-c`（纯 C ABI 模板，`-Wall -Wextra -Werror` 编译，
    手写最小 JSON config 校验）。
- **fixture 与测试**
  - `tests/fixtures/plugin-timer`：`TimerModel` 共享核心；静态 wrapper 与
    cdylib wrapper（timer + DMA 两个 class）做 static/dynamic conformance
    parity；DMA class 验证 `dma_read/dma_write` + trace 回调和 clock/IRQ。
  - `tests/plugin/abi.rs`（target `plugin-abi`）：加载/conformance parity/
    DMA/clock/trace、C 模板 conformance、缺符号/ABI 版本/非法 class/panic
    error code 负例。
  - `tests/cli/plugin.rs`（target `cli-plugin`）：`--plugin` 启动加载，
    `--list-units --json` 的 `source="external"`、validate 自定义 config
    validator 拒绝未知字段、inspect、run、缺失路径 `--error-json`。
  - `tests/support::build_workspace_cdylib` 构建 fixture `.so`。
- **CLI**
  - `options.toml` 新增 dev `--plugin <path>`（repeatable，binary both）；
    `composition/plugins.rs` 进程级 `OnceLock<Vec<LoadedPlugin>>`，在
    help/version 后、discovery/子命令分发前加载；`catalog_and_registry()`
    把 plugin classes 注入 every catalog（`--list-units`/`--print-models`/
    `inspect`/`validate`/`run`/`expand_document`/realize）。
  - 加载库由 class closure 与 realized `PluginUnit` 的 `Arc<PluginLibrary>`
    保持；CLI 进程 global set 保留到进程结束（无运行时 unload）。
- **平台门禁**
  - `scripts/tests/a7-plugin-abi.sh`，`./run.sh test a7-plugin-abi`：
    fmt/clippy、plugin crates tests、`plugin-abi`/`cli-plugin` tests、
    CLI 构建、fixture/Rust/C 模板构建并通过 CLI 加载校验；日志在
    `workspace/instances/riscv-virt/logs/a7-plugin-abi/`。

## 已验证（实现工作树）

```bash
cargo fmt --all -- --check
cargo clippy -p rhetsim-plugin-abi -p rhetsim-plugin-host -p rhetsim-plugin \
  -p rhetsim-plugin-timer-fixture -p rhetsim-kit -p rhetsim-component-conformance \
  -p rhetsim-manifest -p rhetsim-cli -p rhetsim-tests --all-targets --no-deps -- -D warnings
cargo test -p rhetsim-plugin-abi -p rhetsim-plugin -p rhetsim-plugin-host -p rhetsim-plugin-timer-fixture
cargo test -p rhetsim-tests --test plugin-abi --test cli-plugin
./run.sh test sim --instance riscv-virt
./run.sh test a7-plugin-abi
```

工作树阶段均通过。

- 2026-12-15 clean 门禁：`./run.sh test a7-plugin-abi` 在 clean worktree
  通过（fmt/clippy/plugin crates tests/`plugin-abi`/`cli-plugin`/fixture、
  Rust 模板与 C 模板构建及 CLI `--plugin` 加载，日志
  `workspace/instances/riscv-virt/logs/a7-plugin-abi/`）；rhetsim
  `6f44d211ece865d9cd3b8f37fbf0a5ae935f3aee`，platform
  `9587d53a1cdcbf01d7a4650042d11f3214c6993c`。
- CLI-UX 回归：clean `./run.sh test cli-ux-closeout` `result=passed`，digest
  `fnv1a64:56b256067bb915d1`（23 步全部通过、14 criteria，`platform_dirty=0`）。
- A6 回归：clean `./run.sh test a6-closeout` `result=passed`，digest
  `fnv1a64:98784c1300206cf1`（23 步全部通过、11 criteria，`platform_dirty=0`）。
- 环境注意：`x86_smoke` 需要 `HETERO_CC=/tmp/gcc12/root/usr/bin/gcc-12`。

## 提交与分支

- rhetsim：`a7-plugin-abi`（= 本地 `dev`，未推送）`6f44d21`
  `feat(plugin): add dynamic plugin ABI v1 and loader`。
- platform `main`：`f2418d1` `test(a7): add dynamic plugin ABI v1 gate`；
  `9587d53` `build: pin rhetsim after the A7.1 plugin ABI closeout`；本文件
  记录 clean digest 的收口提交随后。

## ABI v1 边界 / 后续

- 仅 `Unit` factory：MMIO、IRQ source（默认端口 `irq`）、DMA initiator、clock、
  trace/log、JSON config+schema/validator、realize/reset；`MemoryFactory`/
  `HostMemory`、metrics/models 跨 ABI、snapshot、CPU/executable/boundary/
  composite/PCIe 不在 ABI v1；并发声明仅接受 `THREAD_SAFE`/`HOST_LOCKED`。
- 运行期 `plugin load/unload`、`component add/del`、外部模拟器 Domain、
  CXL/chiplet 留 A7.3；`ip.toml` 包/本地库/conformance-gated install、Session
  `ip` 命令/evidence 审计已在 A7.2 落地（见 [[a7-ip-package]]）。

相关：[[cli-options-table]]、[[test-layout]]、[[a7-guest-hotplug]]（后续收口）。
