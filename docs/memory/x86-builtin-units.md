---
name: x86-builtin-units
description: step 8 x86 内建设备真实 Unit：PIO 契约、显式 ComponentClass 单元、KVM service 与无 builtin_devices 旁路
metadata:
  type: project
---

# x86 内建设备真实 Unit（声明式收敛第 8 步）

rhetsim 分支 `declarative-convergence` 的 step 8，rhetsim 提交 `24e9caa`（基于
`a9d1f09`），本地 dev 已快进并推送 `origin/dev`；dev-platform pin 更新为
`24e9caa` 并随本批推送。目标：把 x86 machine core 的内建设备从 CPU 内部硬编码
改为显式 ComponentClass Unit，同时保持 KVM host-driven 路径和既有启动行为。

## 已落地的契约与结构

- **foundation PIO 契约**（`rhetsim-core::pio`）：`IoPortDevice`
  （`pio_read`/`pio_write` 返回是否处理）、`PioBus`（`(base,size)` 注册；
  重叠区间按注册顺序 fall through）、`PioHost`（`attach_pio`/
  `set_irq_line`/`request_power`）、`PioPowerAction::{PowerOff,Reset}`。
  `SharedServices` 提供 `pio.host:<host>` / `find_pio_host` /
  `find_any_pio_host`。
- **KVM host attach**：`KvmHostServices` 持 `PioBus` 并实现 `PioHost`；
  vCPU run loop 把 `KvmExit::IoIn/IoOut` 分发到 `PioBus::read/write`；
  未处理读填 0、写丢弃（0x402 调试端口仍回退 stderr）；S5/reset 经共享
  `KvmSharedState` 的 `power_request` 由 run loop 消费。
- **x86 设备 ComponentClass Unit**（`components/cpu/rhetsim-cpu-x86/src/devices.rs`，
  cfg `kvm + x86_64`）：`rhetsim-x86-com1`、`rhetsim-x86-cmos`、
  `rhetsim-x86-pm-timer`、`rhetsim-x86-smi`、`rhetsim-x86-s5`、
  `rhetsim-x86-reset`、`rhetsim-x86-fw-cfg`、`rhetsim-x86-kvm-service`；
  PCI host 复用 `rhetsim-bus-pci`。各单元通过 `host` config 和
  `SharedServices` 在 realize 时 attach 到 machine host / shared state。
- **PCI host 共享**：`rhetsim-pci` 提供 `pci.host:<id>` 服务 helper
  （`publish_pci_host`/`find_pci_host`/`find_any_pci_host`）；`PciHostUnit`
  总是按 unit id 发布 `PciHost`，config `host` 存在时额外按 host id 发布并
  把 legacy CF8/CFC decoder 挂到该 host 的 PIO bus；`PciConfigIo` 对
  `0xCF9` 1 字节写返回 false，让 reset 单元处理重叠端口。x86 machine core
  查找 PCI host 时也支持单 host 发现。
- **KVM service unit**：`rhetsim-x86-kvm-service` 的 factory 发布
  `kvm.service:<host>` 的 `KvmServiceConfig { irqchip, pit }`，CPU machine
  core 在创建 VM 时读取；单元暴露 `IRQ_SINK`，`as_irq_sink` 在 IRQ bus
  wiring（早于 realize）时从 services 惰性解析 host。flat payload 需要架构级
  HLT exit，CPU flat 路径强制 `irqchip=false, pit=false`；quick provider 对
  bzImage/firmware 设为 true、flat 设为 false。
- **域资源不是 Unit**：guest RAM（KVM slot/host buffer）与 firmware flash
  slot 是 domain boot/memory 资源；不产生 Unit。
- **移除 `builtin_devices` 旁路**：platform/manifest 路径用
  `KvmCpu::new_machine`（不安装默认设备）；只有低层直接 `KvmCpu::new*`
  构造器保留 `install_standalone_devices` 便利 helper 供既有组件测试。
  author manifest 由 `Expander::synthesize_x86_machine_units` 为只声明
  `rhetsim-cpu-x86` 的域合成显式默认单元（`kvm-service0`、`pci0`、
  `pm-timer0`、`smi0`、`s5`、`com1`、`cmos0`、`reset0`、`fw-cfg0`）；
  reference x86 SoC TOML 已显式列出这些单元；显式 expanded manifest 不走
  糖合成，缺少 `com1` 单元时不会产生控制台输出。
- 文档更新：`docs/design/x86-kvm.md`（X86-MACHINE-A 更新 + 新增
  X86-DEV-A）、`docs/architecture/layering.md`、
  `docs/guides/quick-mode{,.zh-CN}.md`。

## 验证

- `cargo check --workspace --all-targets`
- `cargo fmt --all -- --check`
- `cargo test --workspace --lib --features rhetsim-cpu-x86/kvm`
- `cargo test -p rhetsim-cpu-x86 --features kvm --lib`
- manifest/CLI 集成：`manifest-expanded`（新增 x86 sugar 与显式单元保留测试）、
  `cli-x86_kvm`（17 项，新增无 COM1 显式 expanded manifest 无输出测试）、
  `manifest-*` 全套相关套件、`cli-domains`、x86 component 7 个 KVM 套件、
  选定 runtime 套件。
- `scripts/check-component-deps.sh` 37 crates ok。
- 变更 crate clippy `-D warnings`。

相关：[[declarative-convergence]]、[[x86-kvm]]、[[dma-iommu-security]]。
