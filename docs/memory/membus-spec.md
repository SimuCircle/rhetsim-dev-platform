---
name: membus-spec
description: MEMBUS-SPEC 收口（2026-12-20）：MemBus 未对齐访问不绕过越界/权限检查、atomic RMW/CAS 双权限、strict overlap 与动态映射原子性、U128 显式拒绝
metadata:
  type: project
---

# MEMBUS-SPEC 收口：MemBus 授权与访问语义（2026-12-20）

**范围：** 2026-12-20 模拟器评审 simulator-closeout track 第 3 项（§5.3
C1/C2/M1/M2）。收口 `MemBus` 的越界/权限检查、原子访问授权、地址映射
重叠策略，以及 128 位访问的显式拒绝。

## 实施

- **未对齐访问不绕过检查**：`MemBus::check_access` 遇到未对齐访问时仍只
  记录 `misaligned` checker 规则（保持 report-only），但继续执行
  `out_of_bounds`/`read_only`/`unreadable` 检查，不再提前 `Ok(())`；
  边界计算使用 `checked_sub`/`checked_add`。
- **原子访问双权限**：新增 `check_atomic_access`，`atomic_rmw` 与
  `atomic_cas` 同时要求 mapping 可读且可写；只写映射返回 unreadable
  拒绝，只读映射返回 read_only 拒绝，checker 记录对应规则。
- **strict overlap 与 Shadow**：`MemBus::map` 校验零大小与地址溢出，
  默认 `OverlapPolicy::Strict` 下拒绝与静态/动态映射重叠并返回
  `OmniError::AddressOverlap(base, end)`；新增
  `MemBus::with_overlap_policy`/`set_overlap_policy`/`overlap_policy`，
  `OverlapPolicy::Shadow` 允许后注册映射遮蔽；realizer 把 manifest
  `BusDesc::Mem.overlap` 映射为 Shadow/Strict。
- **动态映射原子性**：`map_dynamic` 在同一把写锁下完成静态/动态重叠检查
  与插入，消除检查到插入之间的 TOCTOU；重叠比较使用饱和加法避免溢出。
- **U128 显式拒绝**：`rhetsim-core::mem::validate_access_size` 对
  `MemAccessSize::U128` 返回 `InvalidAccessSize(16)`；`MemBus` 的
  read/write/atomic 路径、Dram 的 read/write/atomic 与 raw 路径，以及
  Sram/Gddr/GpgpuVram 均显式拒绝，移除静默截断为 64 位的分支。
- **文档**：更新 `docs/design/memory-dma-iommu.md` §7 与
  `docs/design/security.md` §3，记录未对齐检查、原子权限、overlap 策略
  和 U128 拒绝语义。

## 测试与验证

- `unit-rhetsim-core-bus-mem_bus-tests` 新增 5 个测试：未对齐访问仍检查
  越界/只读、原子 RMW/CAS 要求读写双权限、Strict overlap 拒绝与 Shadow
  别名、并发 `map_dynamic` 仅一个成功、`MemBus` 对 U128 全部访问拒绝。
- `unit-rhetsim-mem-dram/gddr/sram` 新增 U128 拒绝测试；`components-guest_harden`
  的 GPGPU VRAM 范围测试同步期望 U128 被拒绝。
- 通过：`cargo fmt --all -- --check`、全 workspace `cargo test --workspace`、
  定向测试（MemBus 13、checker 4、Dram 14、Gddr 11、Sram 3、guest_harden）、
  变更 crate clippy（`-p rhetsim-core -p rhetsim-realizer -p rhetsim-mem-dram
  -p rhetsim-mem-gddr -p rhetsim-mem-sram -p rhetsim-gpgpu-hetero
  -p rhetsim-tests --all-targets -- -D warnings`），以及
  `check-component-deps.sh`/`check-layer-deps.sh`/
  `check-arch-contracts.py`/`check-doc-crates.py` 的 self-test 与正式检查。

## 提交

- rhetsim `membus-spec` / `dev`：`e52d0f98` `feat(harden): enforce MemBus
  permission, overlap and U128 semantics`；`dev` 已快进到该提交，`main`
  合并 `dev`（`1f28a95a`）。
