---
name: dc-1-x86-dpu
description: DC-1：x86 host + composite PCIe endpoint ComponentClass、展开的 dpu child domain/pcie_function boundary、RunGate 电源门控与 distro 测试
metadata:
  type: project
---

# DC-1 x86+DPU 域表达（Phase 3，2026-12-16）

DC-1 由 manifest 组合 x86 host machine core 与 `rhetsim-accel-dpu` composite
PCIe endpoint。CLI 的 `dc1.rs` 折叠 adapter 已删除；quick/manifest 走同一条
`Realizer` + composite 展开路径。

## Manifest

`rhetsim-accel-dpu` unit 声明在 x86 host/root domain，composite 展开生成
endpoint child domain 和 `pcie_function` boundary，因此 manifest 只需写
root 域单元（flat author 与 expanded v2 均同构）：

```toml
[[units]]                      # v2 中为 [[domains.units]]
id = "dpu"
kind = "rhetsim-accel-dpu"
[units.config]
host = "cpu0"
inner_os = ".../bin/inner-os/m5d"
inner_uart_log = ".../logs/inner-uart.log"
inner_uart_input = ".../run/inner-uart.in"
virtio_inner = true            # 隐含 virtio_blk
# iommu = "virtio-iommu0"      # 可选，指向 rhetsim-io-virtio-iommu-pci 单元
```

展开结果：
- child domain `dpu`，`parent = "root"`，`execution = { local =
  "free_running" }`；模板中 `soc0` 是 `rhetsim-accel-dpu-soc` passive
  anchor；
- boundary `dpu.pf`，`kind = "pcie_function"`，`owner = "composite"`，
  side a `root/dpu`（owner unit），side b `dpu/soc0`。

`rhetsim-cpu-x86` unit config 只剩 `harts`/`cpu`；旧 `riscv_soc*` 键由
validator 拒绝。quick 的 `--riscv-soc*` 仍作为配置源，provider 把它转换成
`rhetsim-accel-dpu` unit config（`vdpa`/`iommu` 自动生成并绑定
virtio-iommu 单元）。

## 组件与装配

- `rhetsim-accel-dpu` ComponentClass（`components/accel/rhetsim-accel-dpu`）：
  - `DpuConfig`：`host`、`firmware`、`inner_os`、`inner_uart_*`、
    `virtio_blk`、`virtio_inner`、`vdpa`、`iommu`、`vf_net`；校验
    `vdpa`/`virtio_inner`/`iommu` 依赖；
  - composite descriptor 声明 child domain 与 `pf` port；
  - factory 加载 inner OS bundle/firmware，按 unit id 推导生成 boundary id
    并取得 `pcie_function` FLR `FunctionResetSink`（Realizer step 2 注入
    `function_reset` registry）；
  - `Unit::realize` 通过 `VirtioPciHost::attach_pcie_endpoint` 向 host 申请
    root port：host 提供 BDF、GSI/interrupt line、guest memory、MSI sink、
    `RxKicker` 和可选命名 virtio-iommu 路由；builder 创建
    `RiscvSocDevice` 及可选 multifunction fn1 virtio-blk，host 统一挂到
    `PciHost`；
  - `Unit::run_gate()` 暴露 `DpuRunGate`。
- `rhetsim-accel-dpu-soc`：child domain 内的 passive anchor class。
- `Realizer`：
  - step 2 构建非可执行单元时注入 function-reset registry；
  - 非可执行设备按声明顺序先 realize，CPU machine core 最后完成 boot 收尾；
  - composite-owned boundary 的 owner unit 若暴露 `run_gate()`，Realizer
    自动把 gate 绑定到 child domain（日志 `Composite 'dpu.pf': bound run
    gate for domain 'dpu'`）。
- `composition/builder.rs` 只解析 catalog 并委托 generic `build_platform`；
  不再保留 reserved domain / DC-1 特判。

## Scope / Power 门控

- `DpuRunGate` 由 `RiscvSocDevice` 创建；hart loop / CLINT ticker 在非
  Running 时停住，恢复后继续。
- `Platform::apply_power`：Off → quiesce；Suspend → suspend；On/Resume →
  resume；Reset → request_reset（warm reset）。过渡成功后写入 boundary
  side peer 电源状态。
- host reboot 重建 Platform，DPU 线程与 endpoint 随之 drop/重新 attach。

## 测试

- `./run.sh test dc-1 x86-kvm-dpu`：无 KVM 预检生成 DC-1 根域 manifest，
  `--list-domains`/`--list-boundaries` 断言展开后的 root/dpu、
  host_driven/free_running、`dpu.pf pcie_function composite` 与
  root/view=dpu、dpu/view=soc0；有 KVM/镜像时 distro 启动断言 outer
  Linux、inner `M5D_SERVICE_READY`、
  scope/boundary 与 composite run gate 日志。
- Rust：`rhetsim-accel-dpu` component tests（composite desc/config 校验/
  SRAM disk）；`manifest-composite` DPU 展开；`cli-x86_kvm` 的 DPU endpoint
  manifest 实机启动；`cli-domains` DC-1 preflight。
- dev-platform 场景/脚本已迁移为 `rhetsim-accel-dpu` unit；`scripts/
  instance-run.sh` 与 `scripts/tests/x86-smoke.sh` 生成 DPU unit 与可选
  virtio-iommu unit。

## 限制

- child domain 当前是拓扑/scope/boundary view/gate 锚点；四 hart inner SoC
  运行时仍封装在 endpoint unit 的 `RiscvSocDevice` 内，尚未拆成通用
  child-domain units。
- Off 映射 quiesce（保状态）；Reset 是 warm reset（保留 DRAM/CLINT/UART）。
- DPU 自身仍使用 MSI-X/MSI sender；其 multifunction virtio-blk 函数使用
  root-port INTx GSI。

相关：[[hetero-soc-instance]]、[[manifest-authoring-model]]、
`rhetsim:docs/design/x86-kvm.md`、`rhetsim:docs/architecture/domain-execution-boundary-contract.md`。
