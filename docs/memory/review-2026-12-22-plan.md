---
name: review-2026-12-22-plan
description: 2026-12-22 模拟器源码评审后续计划（5 批次）：critical 数据竞争与 guest 可达崩溃/卡死、调度/预算/PMP、插件 ABI、生命周期与资源上限、架构与 Low 收口
status: in_progress
metadata:
  type: project
---

# 2026-12-22 源码评审后续计划

依据 `docs/reviews/2026-12-22-simulator-review.md`（基准
`rhetsim @ 3c6c96fa`），按收敛与深入优先拆为 5 个批次；每批单独验证，
提交/pin 仅在用户确认后执行。

## 批次 1：紧急小修（评审 §3.1、§3.2.1–§3.2.3，当前批次）

> 状态：已完成（2026-12-22，rhetsim `7a2c0180` + `b0b4702d` + `400e0772`，见 [[review-2026-12-22-b1]]）。

目标：先消除 single-hart free-running 数据竞争、guest 可触发的宿主崩溃/
卡死和热插拔 INTx 残留。

- **单 hart free-running direct-DRAM 数据竞争**（§3.1）
  - `entry/rhetsim-cli/src/boot/platform/attach/root.rs`：任何进入
    free-running/worker 线程执行的路径不得保留 fast-TLB `direct_memory`；
    评估 `config.enabled` 与 `use_direct` 的语义，优先以“执行是否线程化”
    条件化 direct memory，避免无谓改变单 hart 时钟/共享 monitor 行为。
  - 并发回归测试：覆盖单 hart free-running 下 worker 与主线程设备轮询
    不经过 raw direct-memory 路径；文档同步。
- **DPU SramVirtioBlk 畸形 descriptor panic**（§3.2.1）
  - `components/accel/rhetsim-dpu-sapphire/src/blk.rs`：校验头描述符为
    device-readable 且 `len >= 16`，拒绝 `status_index == 0` / 非法链，
    安全切片统计；覆盖 OUT/IN 畸形链回归测试，不得 panic。
- **VirtioService 持锁墙钟忙等**（§3.2.2）
  - `components/accel/rhetsim-dpu-sapphire/src/virtio_service.rs` 及调用
    路径：移除持锁/持 `PciHost` 锁的 2 秒 `Instant` + `thread::sleep`
    忙等；改为模拟时间驱动的异步 pending/poll 状态机（提交记录待完成
    请求，在 poll/step 边界推进/超时），至少不阻塞 vCPU/MMIO 路径。
  - 测试覆盖未就绪/超时/正常完成与不持锁阻塞。
- **热插拔卸载 INTx 残留**（§3.2.3）
  - `components/virtio/rhetsim-virtio/src/pci.rs`：detach 前显式
    `clear_intx()`/复位 slot 中断；仅成功后清 `slot_msi`/`slot_device`；
    detach 失败保持状态一致；补 guest 拉高 INTx 后卸载/重插回归测试。

验证要求（本批）：
- `cargo fmt --all -- --check`；
- 受改 crate `cargo clippy --all-targets --no-deps -- -D warnings`；
- 受影响单测/集成测试 + `cargo test --workspace --no-fail-fast`；
- 相关静态门禁（arch/component/layer/doc gates）与 dev-platform invariants。

## 批次 2：调度 / 预算 / PMP 正确性（评审 §3.2.4–§3.2.7）

> 状态：已完成（2026-12-22，rhetsim `00c21d9d` + `b938ebc4` + `0bdc8ef0`，见 [[review-2026-12-22-b2]]）。

- event-driven 调度器 `stop()` 后不推进到 deadline，按实际结束时间返回。
- JIT 执行遵守 `exec`/`SliceBudget` 指令预算（块截断或退回解释器），
  `commit` 不再静默吞超支；覆盖 JIT/解释器预算边界测试。
- 混合 free-running + deterministic scope：调度循环以所有 scope 停止或
  预算耗尽为准，不饿死 deterministic 单元。
- PMP 改为访问区间相交判定，禁止全包络绕过锁定规则；补包络访问测试。

## 批次 3：插件 ABI 边界（评审 §3.3）

> 状态：已完成（2026-12-22，rhetsim `1c886915` + `38ce9850`，见 [[review-2026-12-22-b3]]）。

- class 表 stride 上限与 `class_count * stride` 总表范围/`isize::MAX`
  校验，畸形/截断插件安全失败。
- `RhUnitOpsV1.create/destroy` 空指针安全：改 `Option<fn>` 或原始字节
  判空后再转换，且在 `validate_headers` 后读取 ops。
- C 头 / Rust 常量 / 宿主 `parse_roles` 单一来源对齐，v1 收紧到实际有
  vtable 支撑的角色；补 ABI 对抗/fuzz 测试与文档口径更新。

## 批次 4：生命周期、控制面与资源上限（评审 §3.4–§3.6）

> 状态：已完成（2026-12-22，rhetsim `45c9f5c2` + `014484cd` + `8da49ffd` + `d4446ffc` + `66b57853`，见 [[review-2026-12-22-b4]]）。

- DPU/PCI/virtio/热插拔：FLR 取消在途 DMA、保留 manifest 静态 IrqDomain
  路由、virtio-pci 启用 FLR、PCI 只读配置字段写掩码、64-bit BAR 提交点
  校验、PowerOff quiesce/回滚、virtio status=0 完整复位、H2 卸载清理
  SharedServices、DPU U128 拒绝、x86 KVM 杂项。
- 调度/控制面/CPU：exit/reset latch 一次性消费、Stopped scope 不冷启动、
  hotplug request_id 哨兵冲突、共享空闲推进同临界区、CSR 快照 19 字段
  边界、WFI MSIP/SSIP 唤醒、decode 门控、`load_state` 完整性与 TLB/JIT
  同步、QosAdapter 锁外回调与时间倒退报错、session 队列上限、evidence
  finalize 失败上抛、SyncBus partial advance、Expanded 入口 validator/
  composite 展开、MPRV trap 后 TLB 刷新。
- 资源上限：JIT TB 缓存/JITModule 淘汰或重建上限；DmaPort/MemBus
  read_bytes 全局单次长度上限与分块。

## 批次 5：架构与 Low 收口（评审 §3.7–§3.8）

> 状态：已完成（2026-12-22，rhetsim `e7e29b7a` + `81fe4b75` + `be7a1e5f` +
> `b108d16a` + `72cc7fb0`，见 [[review-2026-12-22-b5]]）。

- 嵌套 composite 子域 id 与 validator 对齐并支持递归展开；`rhetsim-acpi`
  fw_cfg loader 策略迁出 foundation；`kit::conformance` 文件写入移出 kit；
  manifest boot 规划/DTB 转发与 entry 组合根收敛边界；templates merge
  语义统一或文档化并加回归。
- Low 项择要清理：PC 溢出、fp_math 宿主常量、DPU/KVM 小项、qcow2 flush
  错误、线程 join、插件 userdata/error 指针、termios/sigaction 返回值、
  缺失测试补齐。

## 验证要求（每批）

- `cargo fmt --all -- --check`（含 `templates/timer`）；
- 受改 crate `cargo clippy --all-targets --no-deps -- -D warnings`；
- `cargo test --workspace --no-fail-fast`；
- 相关静态门禁（arch/component/layer/doc gates、dev-platform invariants）；
- 受影响 A7/组件门禁按需回归。

相关：`docs/reviews/2026-12-22-simulator-review.md`、
`docs/reviews/2026-12-21-simulator-review.md`、[[review-2026-12-21-plan]]、
[[accel-timing-mttcg]]（上一轮收口）、[[review-2026-12-22-b1]]（批次 1 收口）、
[[review-2026-12-22-b2]]（批次 2 收口）、[[review-2026-12-22-b3]]（批次 3 收口）、
[[review-2026-12-22-b4-plan]]（批次 4 实施计划）、[[review-2026-12-22-b4]]（批次 4 收口）、
[[review-2026-12-22-b5-plan]]（批次 5 实施计划）、[[review-2026-12-22-b5]]
（批次 5 收口）。
