---
name: device-iommu-irq
description: DEVICE/IOMMU 与中断/FDT/ACPI 批次 5 收口（2026-12-21）：评审 §3.3/§3.6 virtio-iommu 权限与 DPU 强制翻译、PCI 隔离、GICv3 group/EOI/并发、typed config、DT/FDT、x86 ACPI 对齐与设备小项
metadata:
  type: project
---

# DEVICE/IOMMU 与中断/FDT/ACPI 收口（2026-12-21）

**范围：** [[review-2026-12-21-plan]] 批次 5（依据
`docs/reviews/2026-12-21-simulator-review.md` §3.3、§3.6）。实现分支
`device-iommu-irq`（基于 `dev` `be70669f`），rhetsim 提交 `ab9e60df`，
本地 `dev` 已快进；dev-platform pin 随本批次提交更新。

## 设备 / PCI / IOMMU

- **virtio-iommu**（`components/virtio/rhetsim-virtio/src/iommu.rs`）：
  MAP 解析 offset 32 的 flags（READ=1/WRITE=2/EXEC=4，未知位返回 INVAL），
  映射写入 `IommuPerms`；ATTACH 记录 endpoint，reset 只对通过该实例
  attach 的 endpoint 执行 `reset_stream` + `detach`，不再 `program.clear()`
  清空共享 TranslationDomain。
- **DPU inner virtio-blk**（`components/accel/rhetsim-dpu-sapphire/src/endpoint.rs`）：
  配置平台 IOMMU 时强制翻译描述符地址（不再 wrapped identity，也不依赖
  `VIRTIO_F_ACCESS_PLATFORM` 协商位）；按每个描述符的
  `VIRTQ_DESC_F_WRITE` 选择 `IommuAccess::Write`/`Read`；新增
  `translate_chain` 单测覆盖强制翻译、方向权限与无翻译 identity。
- **INTx 路由**（`components/virtio/rhetsim-virtio/src/pci.rs`）：host 分配
  的 `intx_gsi` 与 guest 可写 config `0x3c` 分离，assert 只使用 host GSI。
- **PCI 隔离**（`foundation/rhetsim-pci/src/host.rs`）：PF/VF BAR MMIO 路由
  受 `COMMAND.MEMORY_ENABLE`（VF 使用 VF command）门控，BAR 偏移与长度
  checked；新增 `PciHostWindows`（ECAM/MMIO/MMIO64），`decode_ecam` 使用
  配置窗口。
- **generic PciHost + virtio-iommu**（`foundation/rhetsim-pci`、
  `rhetsim-virtio-api`、virtio rng/console/iommu）：IOMMU realize 注册
  VIOT 范围起始总线；依赖设备校验同 host 与 BDF 起始总线，绑定
  `viot_endpoint(bdf, start_bus)`，ATTACH 前 fail-closed；manifest 展开的
  TranslationDomain/DMA port 经 `tests/runtime/pci_iommu.rs` 覆盖。
- **内存目标**（mem-dram/sram/gddr）：`checked_range` 与
  `DramTransaction::offset_of` 全量 checked 范围/溢出校验，U128 等超长偏移
  返回错误而非 panic/越界。
- **小项**：qcow2 COW 头 v2 + 8 字节 base 指纹，raw 镜像按 magic + version
  识别；virtio-net RX 容量不足时保留 pending 帧；virtio-blk 不支持类型返回
  UNSUPP、I/O 错误返回 IOERR；MSI-X PBA 只读、table 写入重放可投递
  pending；SDHCI PIO 按访问宽度读写且写失败置 INT_ERROR；console RX 上限与
  `MemChecker` 违规列表上限确认沿用批次 1 实现。

## 中断 / FDT / ACPI

- **GICv3**（`components/intc/rhetsim-intc-gicv3`）：GICD 新增 SPI 分组
  `IGROUPR` 与 active owner；GICR 保存 group 并按 group 过滤最高 pending；
  `select_pending` 检查 GICD EnableGrp0/1NS/1S 与 GICC IGRPEN1；
  `acknowledge` 用 claim 锁串行化并发 broadcast ACK；EOI/DIR 校验 owner，
  支持 `ICC_CTLR_EL1.EOImode` + `ICC_DIR_EL1` 先 deactivate 后 EOI；
  `GICD_TYPER` IDbits 按 `num_irqs` 动态计算；U128 MMIO 访问显式拒绝；
  ARM CPU `ops.rs` 接通 ICC_CTLR/ICC_DIR 读写。
- **类型化配置**：GICv3 `Gicv3Config`（`num_cpus`/`num_irqs`/`base`）与
  CLINT `ClintConfig`（`num_harts`/`base`/`local_core_view`）带
  `deny_unknown_fields` 与范围/溢出校验；GIC describer 校验
  `num_cpus >= ctx.harts().len()`；CLINT `MAX_HARTS` 从 4095 收为 1024
  以匹配 SSIP/stimecmp 窗口；更新 GIC `schema.json`。
- **ARM active-child**（`simulator/rhetsim-manifest/src/plans/boot_plan.rs`）：
  按 `interrupt_spec` 与角色识别 GIC/CLINT/PLIC，GIC 同时计入 timer 与
  interrupt provider，不再误判 CLINT 导致合法 ARM 拓扑被拒绝。
- **DT / FDT**：`SystemDescUnit` 支持多条 IRQ（`interrupts` /
  `interrupts-extended`），`build_unit_views` 保留全部 IRQ 线；
  UART/virtio-net/virtio-blk/boundary 节点按主控制器 encoding 发出 1-cell
  PLIC 或 3-cell GICv3 specifier；`Fdt` 解析/序列化保留 memreserve 与
  `boot_cpuid_phys`，修复非法 UTF-8 节点名按原始字节长度推进；
  `DtbWriter` 支持 `bind_unit` 符号绑定与引用 key 自动 phandle。
- **x86 ACPI**（`components/cpu/rhetsim-cpu-x86/src/acpi.rs`）：MCFG 与
  DSDT（`_PRT`、`_CRS` 总线/IO/Memory32/QWordMemory）按
  `PciHostWindows` 动态生成；`PciHostUnit` 从 `PciHostConfig` 写入
  windows，KVM fw_cfg 与 bzImage 路径（含 E820 ESERVED ECAM）共用 host
  上报窗口；默认 DSDT 长度 352，更新 `bzimage_boot` 断言。

## 测试

- 新增/更新：virtio-iommu MAP/权限/reset 隔离；DPU translation 方向单测
  与 SR-IOV VF memory-enable 路由；PCI COMMAND gating 与 MSI-X PBA 重放；
  DRAM/SRAM/GDDR checked offset；virtio-net pending RX、virtio-blk UNSUPP、
  disk COW 指纹/raw magic、SDHCI PIO 宽度/错误；GICv3 分组门控、IDbits、
  U128、并发 ACK、owner/EOImode/DIR、typed config；CLINT 1024 harts 窗口
  与 typed config；ARM GIC active-child 与 describer harts 校验；FDT
  memreserve/boot_cpuid_phys/UTF-8 长度；DtbWriter phandle；multi-IRQ DT
  与 GIC 3-cell boundary specifier；x86 ACPI 自定义/default windows 与
  DSDT 长度；generic PciHost+IOMMU stream 绑定/延迟 manifest。
- 设计文档同步：`docs/design/virtio.md`、`memory-dma-iommu.md`、
  `interrupt.md`、`x86-kvm.md`。

## 验证

- `cargo fmt --all -- --check`：通过；
- 受改 crate `cargo clippy --all-targets --no-deps -- -D warnings`：通过；
- `cargo test --workspace --no-fail-fast`：**1992 passed / 0 failed / 2 ignored**；
  本地 KVM 测试（含 `bzimage_boot::acpi_tables_are_valid`）通过；skip report
  仅含 CI 白名单内的 `dpu_child` ×2、`isa_compliance`、`linux_boot`、
  `opensbi_boot`、`spike_difftest`；
- 静态门禁：`check-arch-contracts.py`、`check-component-deps.sh`、
  `check-layer-deps.sh`、`check-doc-crates.py`、`check-skip-report.py`
  self-test，dev-platform `check_5a_invariants.py`、
  `check_cpu_mod_invariants.py`、`./run.sh verify-lock`、`./run.sh status check`、
  `./run.sh test smoke`：通过；
- `./run.sh test isa riscv-virt`：171 p-tests 通过（无 skip）；
- `PATH=$HOME/.local/opt/dtc-1.6.1/usr/bin:$PATH ./run.sh test difftest riscv-virt`：
  168/171 通过，3 项 profile 排除保持不变（无 skip）。

## 边界 / 后续

- GICv3 仍为 functional 模型：无完整优先级抢占/running-priority 栈、ITS/LPI
  与 vGIC；EOI 归属与 EOImode/DIR 已建模，剩余硬件细节按需扩展。
- generic PciHost+IOMMU 以 runtime 绑定与 fail-closed 覆盖端到端属性，未做
  完整 guest virtio-iommu 队列驱动级测试。
- 批次 6（加速器一致性与时间/MTTCG）仍待实施，见
  [[review-2026-12-21-plan]]。

相关：[[review-2026-12-21-plan]]、[[skip-as-pass]]、[[control-regress]]、
[[guest-harden-2]]、[[cpu-compliance-2]]。
