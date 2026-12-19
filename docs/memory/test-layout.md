---
name: test-layout
description: 测试布局（2026-12-19 更新）：全部测试外置到根 tests/ 包（rhetsim-tests），源码不含 cfg(test)；所有测试经 rhetsim-test 启动；target 命名、CLI 二进制定位与平台脚本映射
metadata:
  type: project
---

# 测试布局：根 tests/ 包（2026-12-10，2026-12-19 修订）

**决策（2026-12-19）：** 源码不引用 test：业务 crate 的 `src/` 不含任何
`#[cfg(test)]`、测试模块或测试 helper。所有测试代码都在根 `tests/` 包
（workspace 成员 `rhetsim-tests`）下：
- 原内联单元测试迁移到 `tests/unit/<package>/<module>/<tests>.rs`（target
  `unit-<package>-<module>-<tests>`），作为普通测试 crate 通过公开 API 访问
  被测 crate（必要内部项提升为 `pub`）；
- 测试专用 CLI 选项元数据在 `tools/rhetsim-test/src/test_options.rs`，
  `entry/rhetsim-cli/options.toml` 只保留用户 CLI 选项；
- 所有测试统一经 `rhetsim-test test [--suite unit|integration|<prefix>]
  [--filter ...]` 启动（构建 workspace 测试二进制并直接执行，汇总确定性
  JSON/Markdown 报告），`./run.sh test sim` 也改走 `rhetsim-test test`。

2026-12-10 的旧决策（集成测试在根 tests/，单元测试内联在 src）作废。
```text
tests/
├── Cargo.toml          # rhetsim-tests；autotests = false，显式 [[test]]
├── support/            # repo_root()、cli_bin()
├── manifest/           # 19 个 target
├── runtime/            # 25 个 target
├── fdt/
├── cli/
└── components/         # 按组件分组
```

## target 命名

路径相对 `tests/`，`/` 换成 `-`：

```text
manifest-cross_cutting
runtime-boot_sequence
components-cpu-riscv-isa_compliance
components-accel-npu-dma_port
cli-x86_kvm
```

## 命令

- 全部集成测试：`cargo test -p rhetsim-tests`
- 单个 target：`cargo test -p rhetsim-tests --test manifest-profile`
- 全 workspace（含单元测试）：`rhetsim-test test` / `./run.sh test sim`
- 注意：`cargo test -p rhetsim-manifest` 现在只跑该 crate 的单元测试；
  集成测试统一在 `rhetsim-tests`。

## CLI e2e 的二进制定位

`CARGO_BIN_EXE_rhetsim` 只对 CLI 自己的 tests 生效。`tests/support::cli_bin()`：

1. `RHETSIM_CLI_BIN` 环境变量；
2. `target/{debug,release}/rhetsim-cli`；
3. 都没有时在测试内执行一次 `cargo build -p rhetsim-cli --bin rhetsim-cli`。

`tests/support::test_bin()` 同理用于 `rhetsim-test`（`RHETSIM_TEST_BIN` 或
`cargo build -p rhetsim-test --bin rhetsim-test`）。

CLI-UX P2.A 拆分：
- `tests/cli/test.rs` → target `cli-test`：用户 CLI 边界（拒绝全部 test-driver
  flag、help/topic 不暴露 Test hooks）。
- `tests/cli/test_driver.rs` → target `cli-test_driver`：`rhetsim-test` 的
  binary 选项过滤、退出码、报告与 replay。

CLI-UX P2.B 新增：
- `tests/cli/subcommands.rs` → target `cli-subcommands`：`inspect`/`validate`/
  `evidence show` 与 `--error-json`（含 `rhetsim-test` usage 错误）。
- CLI-UX P2.C 扩展 `cli-subcommands`（completion/component/conformance），
  `cli-monitor`（JSON schema/生命周期事件/纯 JSON 输出），并新增
  `tests/cli/qmp.rs` → target `cli-qmp`（本地 QMP 会话接线）。

A7.1 插件测试：
- `tests/plugin/abi.rs` → target `plugin-abi`：ABI 装载/版本/缺符号/panic、
  static/dynamic conformance parity（fixture `tests/fixtures/plugin-timer`）、
  DMA/trace 回调和 C 模板 conformance；
- `tests/cli/plugin.rs` → target `cli-plugin`：`--plugin` 的 list-units/
  validate/inspect/run 端到端；
- `tests/support::build_workspace_cdylib(package, lib_stem)` 构建 fixture
  cdylib 并返回 `.so` 路径；模板 `templates/plugin-timer-rs`（独立 workspace）
  与 `templates/plugin-timer-c` 由 `./run.sh test a7-plugin-abi` 构建/加载。

A7.2 IP 包测试：
- `tests/ip/package.rs` → target `ip-package`：IP 包 install/list/load/
  remove、conformance 报告、幂等、篡改/路径/class 拒绝、session
  load/unload/busy/冲突/evidence；
- `tests/cli/ip.rs` → target `cli-ip`：CLI `ip install/list/remove`、
  `--ip` 启动加载、dev monitor `ip list|install|remove|load|unload`
  事件/evidence 与预加载 live busy 拒绝；
- 门禁 `./run.sh test a7-ip-package`。

A7.3a 动态拓扑测试：
- `tests/manifest/slots.rs` → target `manifest-slots`：slot/template 展开、
  资源冲突/BDF/INTx/window/初始电源/模板 kind+config 校验；
- `tests/cli/slots.rs` → target `cli-slots`：validate/expanded slots 展示、
  dev monitor `slot`/`component add|del` 全流程与 events/evidence/timeline；
- 门禁 `./run.sh test a7-dynamic-topology`。

A7.3b 互操作边界测试：
- `tests/manifest/interop.rs` → target `manifest-interop`：DC-3/chiplet
  参考 manifest 校验与 caps、external/cxl/chiplet 负例、Realizer test
  double 实例化；
- `tests/cli/interop.rs` → target `cli-interop`：validate/inspect
  `--list-boundaries`/`--json` 与坏 manifest 拒绝；
- 门禁 `./run.sh test a7-external-boundaries`。

A7.4a slot 资源测试：
- `rhetsim-core`/`rhetsim-hotplug`/`rhetsim-bus-pci`/`rhetsim-virtio`/
  `rhetsim-misc-hotplug-virtio-pci` 单测：动态 MemBus 映射、slot endpoint
  生命周期 hook、PCIe slot 寄存器/门控/guest request、virtio-pci attach/
  power reset；
- `tests/manifest/slots.rs` 增补 slot domain 引用与单 mem bus 校验；
- `tests/cli/hotplug.rs` → target `cli-hotplug`：domain-bound virtio-pci
  slot 经 dev monitor 的 plug/power/attention/unplug 全流程；
- 门禁 `./run.sh test a7-slot-resources`。

A7.4b guest 热插拔测试：
- `rhetsim-cli` lib 单测：`--slot-action-at` 解析/校验与 binary-scoped
  拒绝；
- `rhetsim-hotplug`/`rhetsim-bus-pci` 单测补充 root-port Slot Implemented/
  INTB 分离、link status 随 presence/power 门控、slot endpoint IRQ sink；
- `tests/cli/hotplug.rs` 保持 A7.4a monitor 流程；
- 平台 `scripts/tests/a7-guest-hotplug.sh`：构建 `riscv-virt`（内核 fragment
  启用 PCIe/pciehp），通过 `rhetsim-test` 的 `--slot-action-at` 驱动
  plug/unplug/replug，guest 脚本验证 `pciehp` 枚举、virtio-pci/virtio-blk
  绑定/移除/重绑定与 guest sysfs power off/on 重枚举；双跑确定性对比，
  负例覆盖未知 slot/非法 action/test-only 选项越界/未知 domain；
- 门禁 `./run.sh test a7-guest-hotplug`。

`manifest_mode_enumerates_riscv_soc` 仍需要
`RHETSIM_RISCV_SOC_FIRMWARE=<platform>/software/hetero/firmware/hetero.bin`；
平台 closeout 脚本会导出。

## 平台脚本映射

`a3/a4/a5-closeout`、`evidence`、`dpu-bench`、`npu-bench`、`isa`、`difftest`
里的 `-p <crate> --test <name>` 已改为
`-p rhetsim-tests --test <area>-<name>`。新增/改名测试时同步更新这些脚本。

## 取舍

- 根级测试包让 `cargo test -p <crate>` 不再覆盖该 crate 的集成测试；这是
  单根测试布局的代价，已用 `cargo test -p rhetsim-tests` 和
  `cargo test --workspace` 覆盖。
- `rhetsim-component-conformance` 仍是测试支撑库，不是测试目录。
- x86/KVM 测试用测试包的默认 `kvm` feature + x86_64 target 依赖；
  其他平台编译为空测试。

## 提交

- rhetsim `de358c8`：集成测试迁移到根 `tests/`，新增 `rhetsim-tests` 包。
- dev-platform：pin `de358c8`，同步 closeout/bench/isa/difftest 脚本与文档。

相关：[[machine-profile]]、[[x86-kvm]]、[[mttcg]]、[[architecture-work-plan]]。
