---
name: review-2026-12-21-plan
description: 2026-12-21 模拟器源码评审后续计划（6 批次）：GUEST-HARDEN-2、CPU-COMPLIANCE-2、CONTROL-REGRESS、SKIP-AS-PASS、DEVICE/IRQ 与时间/MTTCG
status: completed
metadata:
  type: project
---

# 2026-12-21 源码评审后续计划

依据 `docs/reviews/2026-12-21-simulator-review.md`（
基准 `rhetsim @ a9536b15`），扣除 [[hotplug-h2]]（`a25e2581`）已修复的
VF/secondary-bus/hotplug 真实环境项，按收敛与深入优先拆为 6 个批次。
每批单独验证；提交/pin 仅在用户确认后执行。

## 批次 1：GUEST-HARDEN-2（评审 §3.1，当前批次）

> 状态：已完成（2026-12-21，rhetsim `656388db`，见 [[guest-harden-2]]）。

目标：消除 guest 可控的宿主 OOM / 长时间卡死。

- **DPU virtio-blk 有界缓冲**（`components/accel/rhetsim-dpu-sapphire/src/blk.rs`）：
  device-writable/readable 描述符按剩余传输量限制长度，禁止按 guest
  `desc.len` 直接 `vec![0u8; ...]`；超限返回确定性错误状态。
- **KPU perf replay 有界校验与功能模型一致**
  （`components/accel/rhetsim-kpu-k230-model-api/src/analyze.rs`）：
  conv/PDP/MFU/L2 路径增加张量维度与 `MAX_COMPUTE_OPS` 上限，拒绝独立
  功能模型会拒绝的配置，避免 `65535×65535` 类同步长循环。
- **AI2D perf pending 队列有界**
  （`components/accel/rhetsim-ai2d-k230-perf/src/device.rs`）：限制
  pending 深度，满时返回确定性错误/状态，不无限入队。
- **virtio-net 队列与 socket 发送有界**
  （`components/net/rhetsim-virtio-net/src/user.rs`、`lib.rs`）：
  user(slirp) 后端改为有界队列并采用明确背压/丢弃策略；socket 后端不在
  MMIO 路径持锁阻塞 `write_all`（非阻塞或有界发送队列）。
- **io-dma 有界传输**（`components/io/rhetsim-io-dma/src/lib.rs`）：
  `LENGTH` 超限/大传输分片或拒绝，不进行 5 亿次同步总线事务；使用正确
  initiator/world 与 DmaPort 翻译/`visible_to` 路径。
- **随路小项**：virtio-console RX 通知分配上限、`MemChecker::record`
  违规列表上限。
- 测试：针对超大描述符、超大 DMA length、队列满、超限 KPU 配置、console
  大通知与 checker 违规列表的对抗性单测；确保返回确定性错误而非
  OOM/panic/卡死。

## 批次 2：CPU-COMPLIANCE-2（评审 §3.2）

> 状态：已完成（2026-12-21，rhetsim `a084b5c5`，见 [[cpu-compliance-2]]）。

- RISC-V：`mideleg` WARL、`MPP=2` WARL 与页表 U/SUM 检查、MPRV trap 到 M
  清位、LR/SC reservation 失效/size/value 校验、AMO 对齐、Sv39 规范地址、
  保留 SYSTEM 编码、bitmanip/profile 门控、snapshot CSR 字段、`c908v` V 位。
- ARM：真实 WFI 状态与 MTTCG 唤醒、移除零字/VBAR=0 直接 halt 约定、
  JIT 与解释器分歧（VBAR/ERET/DC ZVA/LSE 锁/DMB-DSB 屏障）。
- 测试：逐项回归测试 + JIT/解释器一致性；扩充 Spike difftest 覆盖。

## 批次 3：CONTROL-REGRESS（评审 §3.4 + HOTPLUG-H2 遗留）

> 状态：已完成（2026-12-21，rhetsim `7e29f531`，见 [[control-regress]]）。

- session 模式 hotplug 单一推进点，completion 进入 Session
  event/timeline/`slots.history`。
- slot template validator 校验模板组件具备 `SlotEndpoint` capability。
- 实现生产 `request_guest_poweroff`，monitor/QMP shutdown 走 graceful 路径。
- replay 保留 IP session，batch evidence 记录 IP；`RunDir` 复用清理/覆盖
  与 observed artifact 缺失检测。
- batch free-running `--run-time` 生效、evidence 记录真实 steps/IP/slot
  history；SIGINT/SIGTERM 优雅收尾；QMP `system_reset` 真正实现或明确拒绝；
  `--seed` 非法输入报错、`ip.toml` `deny_unknown_fields`。

## 批次 4：SKIP-AS-PASS 收口（评审 §3.8）

> 状态：已完成（2026-12-21，rhetsim `be70669f`，见 [[skip-as-pass]]）。

- 统一 skip 语义：CI 设置 `RHETSIM_SKIP_REPORT`，只允许显式白名单 skip；
  规范/difftest/KVM 测试在对应 job 真实运行。
- 修门禁盲区：`is_model()` 前缀、ARCH-001 kind 正则、层与 fixture 覆盖。
- 文档漂移修正（RISC-V KVM 声明、MSRV、CI 门禁描述、layering 测试说明）。
- 补控制面、KPU replay、virtio、PCI/disk、generic PciHost+IOMMU、
  IRQ/atomic 等测试空缺。

## 批次 5：DEVICE/IOMMU 与中断/FDT/ACPI（评审 §3.3、§3.6）

> 状态：已完成（2026-12-21，rhetsim `ab9e60df`，见 [[device-iommu-irq]]）。

- virtio-iommu MAP flags、DPU iommu 强制翻译与读写权限、INTx 不再使用
  guest 可写 Interrupt Line、`COMMAND.MEMORY_ENABLE`、内存目标 checked
  偏移、generic PciHost+IOMMU stream 绑定。
- GICv3 group/security/并发 claim/EOI/IDbits、ARM active-child 误判
  GICv3、GIC/CLINT typed config、FDT memreserve 往返、x86 ACPI 与
  PciHost 配置对齐；磁盘/网卡/MSI-X/SDHCI/console 小项。

## 批次 6：加速器一致性与时间/MTTCG（评审 §3.7、§3.5）

> 状态：已完成（2026-12-21，rhetsim `dc829c09` + `3c6c96fa`，见 [[accel-timing-mttcg]]）。

- KPU PDP 通道计数、`TimingKind` 与 fidelity 对齐、AI2D 失败语义、
  NPU `dma_port` fail-closed、media/misc typed config。
- `MttcgMode::Fast` 真正实现或移除虚假 fast 宣称、`ExecutionBackend::exec`
  契约与实现对齐、`backend_name` 反映 JIT/profile、时钟权威统一。

## 验证要求（每批）

- `cargo fmt --all -- --check`；
- 受改 crate `cargo clippy --all-targets --no-deps -- -D warnings`；
- `cargo test --workspace --no-fail-fast`；
- 相关静态门禁（arch/component/layer/doc gates、dev-platform invariants）；
- 受影响 A7/组件门禁按需回归。

相关：`docs/reviews/2026-12-21-simulator-review.md`、[[guest-harden]]、[[cpu-compliance]]、
[[control-close]]、[[hotplug-h2]]、[[guest-harden-2]]（批次 1 收口）、
[[cpu-compliance-2]]（批次 2 收口）、[[control-regress]]（批次 3 收口）、
[[skip-as-pass]]（批次 4 收口）、[[device-iommu-irq]]（批次 5 收口）、
[[accel-timing-mttcg]]（批次 6 收口）。
