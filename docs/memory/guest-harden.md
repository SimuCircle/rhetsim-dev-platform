---
name: guest-harden
description: GUEST-HARDEN 收口（2026-12-20）：NPU/GPGPU/KPU/io-dma/virtqueue/virtio-iommu 的 guest 可控算术与有界分配、对抗性 fuzz
metadata:
  type: project
---

# GUEST-HARDEN 收口：guest 可控算术与分配硬化（2026-12-20）

**范围：** 2026-12-20 模拟器评审 simulator-closeout track 第 1 项。按评审
§5.3 C3、§5.7 C1–C3、§5.4 M3/M7 修复 guest 可控的溢出、越界索引和无界
分配，并补确定性对抗性 fuzz/回归测试。

## 实施

- **NPU**：`GEMM_INT8` 输出字节数也必须满足 `GEMM_MAX_BYTES`（64 MiB），
  输出用 `try_reserve_exact` 分配；输出地址和队列描述符地址/状态地址改用
  `checked_add`，溢出返回 `BAD_ADDRESS`/`OUT_OF_RANGE`。
- **GPGPU**：VRAM 所有读/写/bulk 路径用 checked range（拒绝 `u64` 截断与
  `offset + len` 溢出）；kernel launch 要求 grid/block 非零且总线程数
  ≤ `MAX_KERNEL_THREADS`（65536），避免按 guest 维度分配 SIMT hart；
  vector op 的 `len * 4` 与小/中/大 range 在循环前做 checked 校验。
- **KPU**：新增 `Fault::DimensionOverflow`、`MAX_TENSOR_BYTES`（64 MiB）、
  `MAX_TENSOR_DIM`（65536）、`MAX_COMPUTE_OPS`（64 MiB 次）、
  `Strides::checked_element_strides`。L2 transfer、`L2_LOAD_W`、conv、
  PDP、MFU 的 shape/stride 乘法、索引、L2/DDR 地址与分配全部 checked 并
  带上限；卷积、PDP、MFU 拒绝越界 shape/权重布局和超限分配；`L2_LOAD_W`
  的 `valid_c_num + 1` 溢出不再 panic。
- **io-dma**：DMA copy 提交前检查 `src + len` / `dst + len` 溢出，循环内
  读写地址改为 `checked_add`，失败以 completion error + status error bit
  收尾。
- **virtio**：新增 `VIRTQUEUE_MAX_SIZE`（32768）/`VIRTQUEUE_MAX_CHAIN`
  （64）；`process_available`/`read_chain_with_size` 校验 size 为 2 的幂
  且 ≤ max、head/next 在队列范围内，ring/descriptor 地址用 `checked_add`；
  virtio-iommu 拒绝 `< 4` 字节的 status 描述符并对 `write_addr + len - 4`
  做 checked 计算。

## 测试与验证

- 新增 `components-guest_harden` 测试目标：14 个定向/确定性 fuzz 测试，
  覆盖 NPU 大输出/队列地址溢出/随机 descriptor、GPGPU VRAM 溢出/launch
  维度/随机请求、DMA 溢出/随机 copy、virtqueue 几何与描述符越界/随机
  ring、virtio-iommu 短/溢出 description 与随机链。
- KPU interpreter 测试新增 4 个：极端 conv/PDP shape、`L2_LOAD_W` 超长
  与 group 溢出、MFU 超大目标分配、随机 compute 配置。
- 通过：`cargo fmt --all -- --check`、`cargo clippy --workspace
  --all-targets -- -D warnings`、`cargo test --workspace`、定向测试
  （KPU 24、guest_harden 14）以及 `check-component-deps.sh`/
  `check-layer-deps.sh`/`check-doc-crates.py` 的 self-test 与正式检查。
- 既有未变：`check_arch_contracts.py` 在 `layers.rs` 的 platform kind
  字面量检查失败（本次未触碰该文件，非本项引入）。

## 提交

- rhetsim `guest-harden` / `dev`：`45957f10` `feat(harden): bound
  guest-controlled arithmetic and allocations`；`dev` 已快进到该提交。
