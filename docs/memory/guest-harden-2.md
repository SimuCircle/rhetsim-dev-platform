---
name: guest-harden-2
description: GUEST-HARDEN-2 批次 1 收口（2026-12-21）：评审 §3.1 guest 可控宿主 OOM/卡死修复（DPU blk、KPU replay、AI2D pending、virtio-net、io-dma、console、MemChecker）
metadata:
  type: project
---

# GUEST-HARDEN-2 收口（2026-12-21）

**范围：** [[review-2026-12-21-plan]] 批次 1（依据
`docs/reviews/2026-12-21-simulator-review.md` §3.1）。实现分支
`guest-harden-2`（基于 `dev` `a25e2581`），rhetsim 提交 `656388db`。

## 实现内容

- **DPU virtio-blk 有界缓冲**（`components/accel/rhetsim-dpu-sapphire/src/blk.rs`）：
  device-writable/readable 描述符按 `desc.len` 先做 `position + len <= image_size`
  边界检查，传输按 64 KiB 分块复用固定大小缓冲，不再按 guest `u32::MAX`
  直接 `vec![0u8; len]`；`written`/`bytes_tx` 用饱和累加。
- **KPU perf replay 有界校验**（`rhetsim-kpu-k230-model-api/src/analyze.rs`）：
  将 `L2_BANKS`/`L2_BANK_SIZE`/`MAX_TENSOR_BYTES`/`MAX_TENSOR_DIM`/
  `MAX_COMPUTE_OPS` 收敛到 model-api 共享常量（功能编译器 re-export），
  replay 的 L2 transfer/LOAD_W、MFU、conv、PDP 路径补齐与功能模型一致的
  维度/字节/计算量/权重行校验，拒绝独立越界程序并将错误转为
  `AnalyzeError::BadConfig`，避免同步长循环。
- **AI2D perf pending 有界**（`components/accel/rhetsim-ai2d-k230-perf/src/device.rs`）：
  新增 `MAX_PENDING_JOBS = 256`；队列满时按 rejected trigger 处理
  （`failed_jobs += 1`、`intr_num = INTR_EXCEPTION`、IRQ 置起），保留已有
  active/pending 作业。
- **virtio-net 队列与 socket 发送有界**
  - `components/net/rhetsim-virtio-net/src/user.rs`：slirp 输入通道改为
    `sync_channel(MAX_USER_TX_QUEUE = 256)` + `try_send`，队列满按网络拥塞
    丢弃帧，不无界增长。
  - `components/net/rhetsim-virtio-net/src/lib.rs`：socket 发送移入独立
    writer 线程，MMIO 路径只做有界 `try_send(MAX_SOCKET_TX_QUEUE = 64)`；
    socket 写超时 100 ms，Drop 关闭连接并 join reader/writer，不再在
    vCPU/PCI 锁内阻塞 `write_all`。
- **io-dma 有界传输与真实发起者/端口**
  （`components/io/rhetsim-io-dma/src/lib.rs`）：
  - `MAX_DMA_BYTES = 1 MiB` 上限，超限请求确定性返回错误 completion/状态
    error bit，避免 `LENGTH=0xFFFF_FFFF` 同步长循环；
  - 支持配置 `initiator`/`initiator_id`（默认 0）并在 bus 读写中传递，
    使 `visible_to` 过滤生效；
  - 支持配置 `dma_port` 并绑定 `DmaPortGuestMem`（realize 时无 port
    registry 则 fail-closed 报错），按 64 KiB 分块走 `DmaPortLookup`
    翻译/权限路径；未配置时保持 MemBus 路径。
- **virtio-console RX 分配上限**
  （`components/char/rhetsim-virtio-console/src/lib.rs`）：RX 描述符分配
  上限收紧为 `min(desc.len, INPUT_LIMIT=64 KiB)`，每次 notify 不再按
  guest 描述符触发 1 MiB 分配。
- **MemChecker 违规列表上限**（`foundation/rhetsim-core/src/checker.rs`）：
  新增 `MAX_VIOLATIONS = 4096`，超过后不再追加保留，避免无界增长。

## 测试（新增）

- `tests/components/guest-harden.rs`：DPU blk `u32::MAX` 读写描述符返回
  status error、不分配匹配缓冲。
- `tests/unit/rhetsim-kpu-k230-perf/analyze/tests.rs`：超大 L2、MFU、PDP
  replay 被 `BadConfig` 拒绝。
- `tests/unit/rhetsim-ai2d-k230-perf/device/tests.rs`：pending 队列满后
  trigger 被拒绝并计数。
- `tests/unit/rhetsim-virtio-console/tests.rs`：大描述符小输入只写实际输入。
- `tests/unit/rhetsim-virtio-net/tests.rs`、`user/tests.rs`：stalled-peer
  下 socket transmit 不阻塞；user TX 队列有界。
- `tests/unit/rhetsim-io-dma/tests.rs`：超限 DMA 拒绝；initiator
  `visible_to` 过滤；`DmaPortLookup` 翻译路径与越界错误。
- `tests/unit/rhetsim-core/checker/tests.rs`：违规记录数封顶
  `MAX_VIOLATIONS`。

## 验证

- `cargo fmt --all -- --check`：通过；
- 受改 crate + tests `cargo clippy --all-targets --no-deps -- -D warnings`：
  通过；
- `cargo test --workspace --no-fail-fast`：通过（1902 passed / 0 failed /
  2 ignored）；
- 静态门禁：`check-arch-contracts.py`、`check-component-deps.sh`、
  `check-layer-deps.sh`、`check-doc-crates.py`、dev-platform
  `check_5a_invariants.py`、`check_cpu_mod_invariants.py`：通过。

## 边界 / 后续

- 本批只处理评审 §3.1 的 guest 输入硬化；批次 2–6 见
  [[review-2026-12-21-plan]]。
- 未 push；dev-platform pin 由本批次提交更新。

相关：[[review-2026-12-21-plan]]、[[guest-harden]]、[[kpu-oracle]]、
[[simulator-architecture-code-review-2026-12-18]]。
