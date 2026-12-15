---
name: a7-external-boundaries
description: A7.3b（2026-12-15）：ExternalDomain/Cxl/Chiplet boundary kind、manifest 声明/校验、loopback test double、DC-3/chiplet 参考 manifest
metadata:
  type: project
---

# A7.3b：外部 Domain 与 CXL/Chiplet 边界声明/接口（2026-12-15）

**范围：** A7 第三阶段后半：外部模拟器 Domain 边界声明/接口 +
`LoopbackTransport` 确定性 test double；CXL/Chiplet boundary kind、声明块、
capability、validator、declarative runtime 与 DC-3/chiplet 参考 manifest；
覆盖矩阵 DC-3 标为 `◐`。真实 QEMU/SystemC/RTL 进程、CXL.io/mem/cache
数据面、HDM decode、一致性协议、IDE/TSP、die-to-die 协议不做。实现分支
`a7-external-boundaries`（从 `dev` `089f7b7` 创建）。

## 实现内容

- **`rhetsim-component`**
  - `BoundaryKind` 新增 `ExternalDomain`（`external_domain`）、`Cxl`
    （`cxl`）、`Chiplet`（`chiplet`）；`BoundaryCapabilities` 新增
    `COHERENCY`（bit 13）。
  - 基础 capability：ExternalDomain = address_window/irq_route/sync/
    declarative_path；Cxl = address_window/sync/declarative_path；
    Chiplet = fabric_window/sync/declarative_path。
  - `BoundaryProbe::ExternalRoundTrips`；`boundary_ext` 新增
    `ExternalTransport` trait、确定性 `LoopbackTransport`（echo）与
    `ExternalDomainBoundary`（Boundary trait：arm/quiesce/reset/
    set_power_state/probe、exchange 计数、transport_name）。
  - `DeclarativeBoundary::with_capabilities` 支持动态 capability。
- **manifest（`rhetsim-manifest`）**
  - `BoundaryDesc` 新增 `external`/`cxl`/`chiplet` 块：
    - `ExternalDomainDesc { adapter, endpoint?, protocol_version (default 1),
      windows }`
    - `CxlDesc { io, mem, cache, hdm, ide, tsp }`
    - `ChipletDesc { protocol, links, coherency, qos }`
  - `BoundaryDesc::capabilities()` 声明 `dma_ports` 加 DMA_PORT、chiplet
    `qos`（以及原有 fabric qos）加 QOS、cxl `cache`/chiplet `coherency`
    加 COHERENCY。
  - validator：kind/block 对应；viewless side（不接受 bus/irq/irq_sink）；
    external adapter 枚举（qemu/systemc/rtl/test_double）、非 test_double
    必须有 endpoint、protocol_version>0；cxl 至少一个 protocol、`mem`
    必须有 HDM；chiplet protocol 非空/至少一个 link；window/link 零长/
    溢出/target 溢出/同侧重叠检查；IDE/TSP、CXL.cache、CXL 数据面、
    external adapter、chiplet coherency/QoS/d2d 产生 declaration-only
    warning。
  - `boundary_plan`：ExternalDomain 构造 `ExternalDomainBoundary` +
    `LoopbackTransport`；Cxl/Chiplet 构造带动态 caps 的
    `DeclarativeBoundary`；dma port viewless 集合扩展。
  - CLI `--list-boundaries` 展示新 kind、caps、details（external
    adapter/windows、cxl protocols/hdm、chiplet protocol/links）。
- **参考拓扑**
  - `platforms/reference/server/dc3-cxl/manifest.toml`：root host
    (arm CPU + DRAM + GIC) + passive `cxl-mem`/`cxl-device`/`ext` 域；
    `cxl-mem0`（io/mem/cache + HDM + TSP）、`cxl-dev0`（io + IDE）、
    `ext0`（external_domain qemu adapter + window）。
  - `platforms/reference/server/chiplet-d2d/manifest.toml`：root + passive
    `die1`，`d2d0` chiplet（ucie、coherency、QoS、link window）。
  - `docs/heterogeneous-soc-coverage.md`：DC-3 专项行 `✗` → `◐`，写明
    declaration/interface/test-double 限制。
- **测试/门禁**
  - `rhetsim-component` 单测：ExternalDomainBoundary loopback/lifecycle/
    roundtrip probe；Cxl/Chiplet caps 与 declarative runtime。
  - `tests/manifest/interop.rs`（`manifest-interop`）：参考 manifest 校验/
    caps；external 缺块/未知 adapter/缺 endpoint/零长/重叠；cxl 缺块/无协议/
    mem 无 HDM/HDM 重叠；chiplet 缺块/空 protocol/无 link；block 错配；
    Realizer 以 test double 实例化三种 boundary。
  - `tests/cli/interop.rs`（`cli-interop`）：validate/inspect
    `--list-boundaries`/`--json` 两个参考 manifest；坏 external manifest
    拒绝。
  - `scripts/tests/a7-external-boundaries.sh`，
    `./run.sh test a7-external-boundaries`。

## 已验证（实现工作树）

```bash
cargo test -p rhetsim-component
cargo test -p rhetsim-tests --test manifest-interop --test cli-interop
./run.sh test a7-external-boundaries
```

工作树阶段通过（`./run.sh test a7-external-boundaries`；回归
`a6-coverage`、`a7-dynamic-topology`、`a7-ip-package`、`a7-plugin-abi`
均通过）。

- 2026-12-15 clean 门禁：`./run.sh test a7-external-boundaries` 通过
  （fmt/clippy、`rhetsim-component` 单测、`manifest-interop`/`cli-interop`、
  CLI validate/inspect 两个参考 manifest 与坏 external manifest 拒绝，日志
  `workspace/instances/riscv-virt/logs/a7-external-boundaries/`）；rhetsim
  `9816d52da273db5bddd7b82043bf8b00d2393dbe`，platform
  `43b9411e36edf253a8898be8853dcb01c17e0865`。
- 首次 clean closeout 暴露 `manifest-boundaries` 旧测试断言 declarative
  channel 错误文本；保留原错误文案（fix `9816d52`，re-pin `43b9411`）后重跑
  通过。
- CLI-UX 回归：clean `./run.sh test cli-ux-closeout` `result=passed`，digest
  `fnv1a64:76dc930a0344b9d7`（23 步全部通过、14 criteria，`platform_dirty=0`）。
- A6 回归：clean `./run.sh test a6-closeout` `result=passed`，digest
  `fnv1a64:c9293f34a24d73e9`（23 步全部通过、11 criteria，`platform_dirty=0`）。
- A7 回归：clean `a6-coverage`、`a7-dynamic-topology`、`a7-ip-package`、
  `a7-plugin-abi` 均通过。

## 边界 / 后续

- 真实 QEMU/SystemC/RTL 进程适配器、协议帧与 transport 未实现；
  `ExternalTransport` 目前只有 `LoopbackTransport` test double。
- CXL.io/mem/cache 数据面、HDM 实际 decode、CoherencyDomain/CXL.cache
  一致性协议、IDE/TSP、Chiplet 真实 d2d 协议未实现；相关 caps/warnings
  明确为 declaration only。
- 覆盖矩阵 DC-3 标 `◐`；`a6-coverage` 继续要求 P0/P1 无 `✗`。
- 完整 guest `pciehp`/virtio-pci 热插拔与 slot 到域总线映射仍留后续。

相关：[[a7-dynamic-topology]]、[[a7-ip-package]]、[[architecture-work-plan]]。


## 提交与分支

- rhetsim：`a7-external-boundaries`（= 本地 `dev`，未推送）`2990658`
  `feat(boundary): add external-domain, CXL and chiplet boundary declarations`；
  `9816d52` `fix(boundary): preserve declarative channel rejection message`。
- platform `main`：`1450bd4` `test(a7): add external boundary interop gate and
  docs`；`012ba94` `build: pin rhetsim after the A7.3b external boundaries
  closeout`；`43b9411` `build: re-pin rhetsim after the A7.3b closeout fix`；
  本文件记录 clean digest 的收口提交随后。
