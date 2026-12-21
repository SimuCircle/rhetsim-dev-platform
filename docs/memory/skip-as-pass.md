---
name: skip-as-pass
description: SKIP-AS-PASS 批次 4 收口（2026-12-21）：评审 §3.8 统一 skip 语义与 CI 白名单、门禁盲区修复、文档漂移修正与 KPU/virtio/PCI/disk/PciHost+IOMMU 测试补齐
metadata:
  type: project
---

# SKIP-AS-PASS 收口（2026-12-21）

**范围：** [[review-2026-12-21-plan]] 批次 4（依据
`docs/reviews/2026-12-21-simulator-review.md` §3.8）。实现分支
`skip-as-pass`（基于 `dev` `7e29f531`），rhetsim 提交 `be70669f`，
本地 `dev` 已快进；dev-platform pin 随本批次提交更新。

## 统一 skip 语义与 CI

- `tests/support/mod.rs`：`skip(label, reason)` 在设置 `RHETSIM_SKIP_ALLOW`
  时只放行逗号分隔白名单内的 label，其他（含显式空值 `""`）直接 panic
  失败；`RHETSIM_SKIP_REPORT` 以单次 `write_all` 追加 `<label>\t<reason>`。
- 新增 `scripts/check-skip-report.py`：解析/校验报告与 `--allow` 白名单
  （`--nothing-allowed` 拒绝任何 skip；缺失/空报告表示 0 skip），带
  `--self-test` 正负例；接入 dev-platform `scripts/tests/sim.sh` 与 rhetsim
  CI `check` job。
- rhetsim `.github/workflows/ci.yml`：
  - `check` job 设置 `RHETSIM_SKIP_REPORT` 与 `CHECK_SKIP_ALLOW`（显式列出
    托管 runner 上允许的 KVM/外部资产 skip），测试后以
    `check-skip-report.py` 断言报告；白名单与当前测试中全部 skip label
    逐项核对一致，新增或意外 skip 会直接失败。
  - 新增 `cpu-compliance` job：按 pin 构建 riscv-tests p-tests（171 项）与
    Spike，`RHETSIM_SKIP_ALLOW=""` 运行 `components-cpu-riscv-isa_compliance`
    与 `components-cpu-riscv-spike_difftest` 并以
    `check-skip-report.py --nothing-allowed` 断言；规范/difftest 不再依赖
    dev-platform 或人工本地运行才能在 rhetsim PR 上暴露回归。
- dev-platform：`scripts/tests/isa.sh` 与 `difftest.sh` 导出
  `RHETSIM_SKIP_ALLOW=""`，资产缺失/接线回退使测试失败而非 skip；
  `mttcg.yml` 设置 `RHETSIM_SKIP_ALLOW` 并在 `test sim` 后断言
  `skip-report.tsv`；`tests/support` 的 KVM 白名单在托管 runner 上逐项
  显式列出，KVM 主机仍可用 `RHETSIM_REQUIRE_KVM=1` 强制失败。

## 门禁盲区修复

- `scripts/check-component-deps.sh`：`is_model()` 识别 `*-perf`
  （`rhetsim-kpu-k230-perf`/`rhetsim-ai2d-k230-perf`），实际按 model 角色
  校验；self-test 增加 model-api/model fixture 与 model 依赖兄弟组件的负例。
- `scripts/check-arch-contracts.py`：`ARCH-001` 组件 kind 前缀补齐
  `virtio|kpu|npu|dpu|gpgpu|k230`，roots 扩展到
  `entry/rhetsim-builtin` 与 `tools`（显式排除 machine preset 与
  `entry/rhetsim-builtin/src/pipeline.rs` 的 report id），self-test 覆盖
  全部新增 kind。
- `scripts/check-layer-deps.sh`：补齐 `components/` 跨层方向、
  `entry/rhetsim-builtin` 仅 foundation/components、`tools/` 仅
  foundation/simulator/components/entry 且不得依赖 tests/tools、tests
  fixtures 只能经 dev-dependencies 可达；self-test 增加对应正负例。

## 文档漂移修正

- `docs/design/cpu.md` 与 `docs/design/x86-kvm.md`：移除“RISC-V TCG+KVM /
  RISC-V KVM adapter”宣称，明确 RISC-V/ARM 仅 TCG（解释器/JIT）、x86 为
  host-driven KVM；同步决策索引。
- `README.md`/`README.zh-CN.md`：MSRV 1.78→1.82（`Option::is_none_or`），
  移除 CI `cargo deny` 宣称；`deny.toml` 注释改为依赖方向由脚本门禁强制。
- `docs/design/evidence.md`：A6 evidence/replay/coverage/multi-instance/
  conformance 的 CI 口径改为 closeout gate（`a6-closeout`），CI 承担
  unit/L1/L2 与针对性门禁（含 ISA/Spike job）。
- `docs/architecture/layering.md`、`tests/README.md`：如实描述根 tests/ 为
  主体、允许少量 inline `#[cfg(test)]` 与 crate 内 `tests/` 接缝测试；
  更新模型 crate 名称、layer 门禁范围与测试层次表。
- `docs/design/runtime-safety.md`、dev-platform
  `docs/ops/testing.md`/`docs/status/coverage.md`：记录 skip 白名单/报告
  断言、ISA/difftest 禁止 skip 与 KVM runner 口径。

## 测试补齐

- **KPU replay**（`tests/unit/rhetsim-kpu-k230-perf/analyze/tests.rs`）：
  新增 L2_LOAD_W 布局/字节、conv MAC/ACT/L2 流量、PDP maxpool 与
  depthwise 计数、MFU 元素/参数读取 5 项测试。
- **virtio**：virtio-blk/net/console/rng 后端与 virtio-mmio/pci 传输增加
  确定性随机描述符链/MMIO 配置访问测试；fuzz 发现并修复
  `components/virtio/rhetsim-virtio/src/mmio.rs` U64 读取在地址空间末尾
  `offset + 4` 溢出（改为 checked，返回 InvalidConfig）。
- **PCI/disk**：PciConfig/PciHost ECAM+MMIO 随机访问；CowDisk 随机读写与
  shadow 镜像对拍、随机破坏 qcow2 镜像 open/read 不 panic。
- **generic PciHost+IOMMU**（`tests/runtime/pci_iommu.rs`）：作者 manifest
  扩展生成 TranslationDomain/DMA port，generic PciHost 枚举
  virtio-iommu(0x1057)+virtio-rng(0x1044)，边界编程后经 DmaPortGuestMem
  翻译写入 DRAM、未映射 fail-closed、boundary reset 撤销映射。

## 验证

- `cargo fmt --all -- --check`：通过；
- `cargo clippy -p rhetsim-virtio -p rhetsim-tests --all-targets --no-deps -- -D warnings`：通过；
- `cargo test --workspace --no-fail-fast`：**1953 passed / 0 failed / 2 ignored**；
  本地 skip report 仅含 `dpu_child` ×2、`isa_compliance`、`linux_boot`、
  `opensbi_boot`、`spike_difftest`，均在 CI 白名单内；
- 静态门禁：`check-arch-contracts.py`、`check-component-deps.sh`、
  `check-layer-deps.sh`、`check-doc-crates.py`、`check-skip-report.py`
  self-test，dev-platform `check_5a_invariants.py`、
  `check_cpu_mod_invariants.py`、`./run.sh verify-lock`、`./run.sh status check`、
  `./run.sh test smoke`：通过；
- `./run.sh test isa riscv-virt`：171 p-tests 通过（无 skip）；
- `PATH=$HOME/.local/opt/dtc-1.6.1/usr/bin:$PATH ./run.sh test difftest riscv-virt`：
  168/171 通过，3 项 profile 排除保持不变（无 skip）。

## 边界 / 后续

- 托管 GitHub runner 无 `/dev/kvm`，KVM 测试仍只能显式白名单 skip；
  本地/受管 KVM 主机继续用 `RHETSIM_REQUIRE_KVM=1` 强制执行。
- generic PciHost+IOMMU 的 guest-visible endpoint id 与 DMA port stream
  运行时绑定仍未修复（当前测试按 port 配置 stream 编程），留批次 5。
- KPU replay PDP 多通道按通道计数仍待批次 6（当前新增测试覆盖单通道
  depthwise 与 maxpool 路径）。
- 未接入 Miri/ASan（当前既有 JIT/KVM/FFI 架构下成本高，不在本批次范围）。

相关：[[review-2026-12-21-plan]]、[[control-regress]]、[[guest-harden-2]]、
[[cpu-compliance-2]]。
