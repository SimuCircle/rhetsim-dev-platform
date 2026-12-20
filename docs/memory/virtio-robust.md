---
name: virtio-robust
description: VIRTIO-ROBUST 收口（2026-12-20）：virtqueue 坏链/后端错误完成、used-ring 顺序、队列几何/大小校验、FEATURE/ACCESS_PLATFORM 协商、EVENT_IDX、长度上限与宿主 RX 有界队列
metadata:
  type: project
---

# VIRTIO-ROBUST 收口：virtio 队列与协商健壮性（2026-12-20）

**范围：** 2026-12-20 模拟器评审 simulator-closeout track 第 9 项
（§5.4 M1–M7、M9，依据评审问题 7）。

## 实施

- **virtqueue 健壮性**：
  - queue size 校验：非零、2 的幂、不超过引擎上限 `VIRTQUEUE_MAX_SIZE=32768`
    与队列 `num_max`（PCI/MMIO 默认与上限 128）；非法写入被忽略，非法
    大小不能 enable queue，reset 恢复默认状态。
  - ring 几何校验：desc/avail/used 地址非零，分别 16/2/4 字节对齐，
    `desc + size*16`、`avail + 4 + size*2`、`used + 4 + size*8` 使用
    checked_add，不溢出；非法几何直接 no-op。
  - 描述符链校验：head/next 必须 `< size`；链长受
    `min(size, VIRTQUEUE_MAX_CHAIN=64)` 限制，循环链按超长拒绝；每个描述符
    `addr + len` checked_add；显式拒绝间接描述符。
  - 坏链与后端错误不再 wedge：解析失败的可用项以 used_len=0 发布 used entry
    并推进 `last_avail`；后端 `Err` 时向最后一个非空可写描述符写通用错误
    状态字节 `1`（`len>=4` 位于 `len-4`，否则起始字节），used_len=1
    （找不到/写失败则 0）；后端 `Ok(None)` 保留并停止本轮；后续可用项继续
    处理。
  - used ring 发布：读取 `used.idx` -> 写 used entry `{head,len}` -> release
    fence -> 更新 `used.idx` -> seqcst fence；任一 guest 内存读写失败都停止
    且不推进 `last_avail`，下次通知重试。
- **feature/status 协商真实化**：
  - 在 `rhetsim-virtio-api` 增加 feature/status 常量、
    `validate_negotiated_features`（要求驱动选择是设备 feature 子集且包含
    `VIRTIO_F_VERSION_1`）与 `apply_status_write`；backend 新增
    `negotiate_features`，传输在 `FEATURES_OK` 写入时把协商掩码交给后端。
  - PCI common config 与 MMIO status：非法 feature 选择清除 `FEATURES_OK`；
    `DRIVER_OK` 无 `FEATURES_OK` 被清除；仅当 `FEATURES_OK|DRIVER_OK`
    同时成立时处理 queue notify/RX 轮询；写 0 reset 清除状态与协商状态。
  - 覆盖 `VIRTIO_F_EVENT_IDX`：仅当 backend 提供时可协商；内置设备不提供，
    传输保持保守中断语义（不实现 used_event 抑制），不破坏现有设备行为。
  - `AccessPlatformBackend` 增加 identity memory 视图：未协商
    `VIRTIO_F_ACCESS_PLATFORM` 时使用未翻译 identity guest memory，协商后
    才使用 IOMMU 翻译的 `DmaPortGuestMem`；reset 清除协商位。generic PCI、
    console、rng、x86 KVM 与 DPU endpoint 均改接 `with_identity`；DPU
    `InnerVirtioBlk` 自身按协商位决定是否翻译描述符地址。
- **长度上限与有界 RX 队列**：
  - virtio-net TX：单描述符与整包总长上限 `65535 + VIRTIO_NET_HDR_LEN`，
    超限返回错误由传输按错误完成语义处理。
  - virtio-console TX：单描述符上限 1 MiB（RX 原有 1 MiB 上限保留）。
  - virtio-iommu：单描述符/整条请求总长上限 1 MiB；status `len<4` 拒绝，
    status 地址 checked_add；MAP/UNMAP `virt_end_inclusive==u64::MAX` 返回
    `VIRTIO_IOMMU_S_INVAL` 而非饱和。
  - virtio-net 宿主 RX 帧队列统一 `MAX_RX_QUEUE=1024`（loopback、socket、
    TAP、slirp），超过 65535 字节的帧丢弃。
- **文档**：新增 `rhetsim:docs/design/virtio.md`（VQ-GEOM1/VQ-ERR1/
  VQ-ORDER1/VQ-FEAT1/VQ-AP1/VQ-CAP1）并更新 docs INDEX 与
  `docs/design/memory-dma-iommu.md` 的 ACCESS_PLATFORM 说明。

## 测试与验证

- 新增/更新测试：
  - `tests/components/guest-harden.rs`：坏链错误完成并继续队列、后端 Err
    错误状态完成、used ring entry/idx 写失败不推进且重试、entry 先于 idx
    的写顺序、ring 对齐/大小校验。
  - `tests/unit/rhetsim-virtio/mmio/tests.rs`、`pci/tests.rs`：VERSION_1/
    非法 feature/EVENT_IDX 协商、DRIVER_OK 依赖、queue size 非法值拒绝、
    queue max、notify 在 DRIVER_OK 前被忽略、后端收到协商 feature。
  - `tests/unit/rhetsim-virtio-api/iommu/tests.rs`：ACCESS_PLATFORM 未协商
    使用 identity、协商后切翻译、reset 回退与非法 feature 拒绝。
  - `tests/unit/rhetsim-virtio-net/tests.rs`、`virtio-console/tests.rs`、
    `virtio/iommu/tests.rs`：TX/console/iommu 描述符与请求上限、loopback
    RX 队列 1024 上限与超长帧丢弃。
  - `tests/runtime/msi_route.rs`、`runtime/dpu_benchmark.rs`：补齐 feature
    协商后设置 `FEATURES_OK|DRIVER_OK`、VF 状态协商。
- 验证门禁：`cargo fmt --all -- --check`、`cargo test --workspace`（含
  x86 KVM virtio-iommu manifest 测试）、改动 crates 与测试 targets
  clippy `-D warnings`（含 `rhetsim-cpu-x86 --features kvm`）、
  `scripts/check-component-deps.sh`、`scripts/check-layer-deps.sh`、
  `check-arch-contracts.py`、`check-doc-crates.py`、dev-platform
  `scripts/lib/check_5a_invariants.py`、`./run.sh verify-lock`、
  `./run.sh status check` 全部通过。

## 提交

- rhetsim `virtio-robust` / `dev`：`a4835fa3` `feat(virtio): harden
  virtqueue completion, feature negotiation and caps`；`main` 合并 `dev`
  (`5283a77a`)。
