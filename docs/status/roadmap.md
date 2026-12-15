# Roadmap and plans

<!-- status:begin: generated from docs/status/status.json; run ./run.sh status render -->
> Current focus: Architecture A0–A7, migration Phases 5A/5B and CLI-UX P0–P2
> are complete (A7.4b guest-visible PCIe hotplug done).
>
> Platform release `v0.4.1`; pinned simulator `e13b388cf058`; status updated
> 2026-12-15.

| Phase | Status | Goal |
|---|---|---|
| A0 | Done | 架构：契约与基线（8 条初心、覆盖矩阵、Domain/ExecutionScope/Boundary v1、双层 manifest） |
| A1 | Done | 架构：组件对象模型 + 自注册 + scoped registry + manifest 展开 |
| A2 | Done | 架构：Domain/ExecutionScope/Boundary v1 运行时（DC-1/EM-1 验收通过；产品生命周期/FLR/DmaPort/Composite 转后续） |
| A3 | Done | 架构：CK/Component API + conformance（A3 收口：类型化配置/schema、RegisterBank、资源句柄、UART/PLIC/NPU 迁移、模板与外部 trial） |
| A4 | Done | 架构：ModelDesc / 功能-性能模型族（A4 收口：统一 fidelity、per-fidelity 工厂、TimingCoordinator、metrics 契约与跨模型校验；NPU/GPGPU/DRAM 记账式，K230 perf 延迟完成） |
| A5 | Done | 架构：Fabric/Translation/IRQ/Power/安全等横切能力（A5 收口：boundary kinds/capabilities + schema/validator、DmaPort、PCIe FLR、Composite 展开、可执行 BootSequencer、DC-2/EM-2 参考拓扑；SMMU/ITS/vGIC/NoC/MPU/TrustZone 为声明/test double） |
| 5A | Done | 迁移 Phase 5A：控制面抽取（完成：Request/MachineProvider/execute、entry 收口与 5a-closeout） |
| 5B | Done | 迁移 Phase 5B：CPU 模块化收口（完成：宿主后端接缝、profile 泛化、CPU CK 化、boot/DTB 分派与 cpu-mod-closeout） |
| CLI-UX | Done | CLI/人机接口改进：P0/P1/P2.A/P2.B/P2.C 全部实现（audience help/version/发现/退出码；run/scenario/时间预算/rhetsim-test；测试 flag 迁移；inspect/validate/evidence show 与 --error-json；JSON monitor 事件流、bash/zsh/fish completion、本地 QMP 子集、component new/conformance；A7.2 已补齐 ip install/list/remove 与 --ip 启动加载） |
| A6 | Done | 架构：验证/可观测/证据门禁（A6 收口：evidence schema v1 + canonical SHA-256、timeline/metrics/checker、确定性 replay 与首个分歧 diff、--list-domains --tree、PMU/RAS/错误注入接口与 test double、evidence/replay/coverage/multi-instance/conformance 独立 gate + a6-closeout） |
| A7 | Done | 架构：动态插件 ABI、IP 分发、外部模拟器 Domain、CXL/chiplet（A7.1：C ABI v1、dlopen loader、Rust SDK/模板、--plugin；A7.2：ip.toml/本地库/conformance 门禁/ip CLI 与 dev monitor/证据；A7.3a：hotplug slot 框架/slot manifest/命令/事件与 evidence；A7.3b：ExternalDomain/Cxl/Chiplet 声明/校验/接口/loopback test double/DC-3 与 chiplet 参考 manifest；A7.4a：slot 域资源绑定/PCIe slot 模型/virtio-pci 参考 endpoint；A7.4b：RISC-V 启动路径接线/guest pciehp 与 virtio-pci 热插拔端到端/门禁） |
| P0 | Done | Repository skeleton, instance model, scripts, Claude assets, reuse-existing boot path |
| P1 | Done | Fetch + version lock + optional toolchain/rootfs tooling |
| P2 | Done | Reproducible simulator/OpenSBI/Linux build + prebuilt rootfs |
| P3 | In progress | SDK release assets done; software-platform local loop done; published consumer CI pending |
| P4 | In progress | OCI/devcontainer image and smoke gate done; release automation and sandboxed/parallel runs pending |
| P5 | Done | Simulator CPU profiles M1–M4 + SoC / Board / Machine topology M5 |
| P6 | Done | QEMU-style quick CLI + generated device trees |
| P7 | In progress | JIT/SMP performance: tiering, fast TLB, WFI, TB cache merge, MTTCG and 4/8-hart support done; page-level invalidation attempted (not merged) |
| P8 | Done | x86 KVM backend and heterogeneous RISC-V PCIe SoC (M5-A–E2); `x86-kvm-dpu` full-system instance |
<!-- status:end -->

> Live status is generated from [`status.json`](status.json). Architecture,
> specification and design documents live in the simulator repository
> (`rhetsim:docs/INDEX.md`); this repository keeps plans, live state,
> operations and historical records.

## 1. Architecture track

All architecture phases are complete:

- **A0–A7**：契约与基线、Component/Manifest、Domain/Execution/Boundary、
  Component Kit、ModelDesc 模型族、横切能力、验证/证据门禁、生态与互操作。
- **5A / 5B**：控制面抽取与 CPU 模块化收口。
- **CLI-UX P0–P2**：用户入口、测试前端、子命令/JSON/补全/QMP 与组件作者命令。

Implementation evidence, digests, limitations and debugging notes are kept in
`docs/memory/`:

- A2/A3/A4/A5/A6：[`../memory/a2-closeout.md`](../memory/a2-closeout.md)、
  [`../memory/a3-closeout.md`](../memory/a3-closeout.md)、
  [`../memory/a4-closeout.md`](../memory/a4-closeout.md)、
  [`../memory/a5-closeout.md`](../memory/a5-closeout.md)、
  [`../memory/a6-closeout.md`](../memory/a6-closeout.md)
- A7：[`../memory/a7-plugin-abi.md`](../memory/a7-plugin-abi.md)、
  [`../memory/a7-ip-package.md`](../memory/a7-ip-package.md)、
  [`../memory/a7-dynamic-topology.md`](../memory/a7-dynamic-topology.md)、
  [`../memory/a7-external-boundaries.md`](../memory/a7-external-boundaries.md)、
  [`../memory/a7-slot-resources.md`](../memory/a7-slot-resources.md)、
  [`../memory/a7-guest-hotplug.md`](../memory/a7-guest-hotplug.md)
- CLI-UX：[`../memory/cli-ux-p1-closeout.md`](../memory/cli-ux-p1-closeout.md)、
  [`../memory/cli-ux-p2a.md`](../memory/cli-ux-p2a.md)、
  [`../memory/cli-ux-p2b.md`](../memory/cli-ux-p2b.md)、
  [`../memory/cli-ux-p2c.md`](../memory/cli-ux-p2c.md)
- 5A/5B 与更早流水：archived in
  [`../memory/archive/architecture-work-plan-2026-12.md`](../memory/archive/architecture-work-plan-2026-12.md)
  与 [`../memory/archive/current-plan-2026-12.md`](../memory/archive/current-plan-2026-12.md)。

## 2. Platform phases (P0–P8)

Completed phases: P0 (skeleton), P1 (lock/fetch), P2 (default build), P5 (CPU
profiles and SoC/Board/Machine topology), P6 (quick CLI and generated DTBs),
P8 (x86 KVM and heterogeneous PCIe SoC).

Open phases:

- **P3 — SDK and consumer**：release assets and the software-platform local
  loop are done; published consumer CI that downloads a released asset,
  builds the example and boots it is still pending. Release details:
  [`../ops/release.md`](../ops/release.md).
- **P4 — release automation and isolation**：OCI/devcontainer image and its
  smoke gate are done; release packaging/publishing automation, per-instance
  port allocation, cgroup limits and optional sandbox backend remain.
- **P7 — JIT/SMP performance**：tiering, fast TLB, WFI fast-forward, TB cache
  merge, MTTCG and 4/8-hart support are done. Page-level TB invalidation was
  attempted but not merged (remap-without-store coverage and correctness
  guard cost); see
  [`../memory/jit-perf-tuning.md`](../memory/jit-perf-tuning.md) and
  [`../memory/jit-branches.md`](../memory/jit-branches.md).

## 3. Next focus

`status.json` records the current focus: the completed A0–A7 / 5A/5B /
CLI-UX tracks are closed, and the remaining ecosystem work is:

- real external simulator adapters (QEMU/SystemC/RTL process transport on top
  of the A7.3b boundary declarations);
- CXL / coherency data planes (HDM decode, CXL.io/mem/cache and coherency
  transactions on top of the A7.3b declarations and test doubles).

## 4. Historical snapshots

Earlier roadmap and work-plan snapshots are archived unchanged for
traceability:

- [`../memory/archive/roadmap-2026-12.md`](../memory/archive/roadmap-2026-12.md)
- [`../memory/archive/architecture-work-plan-2026-12.md`](../memory/archive/architecture-work-plan-2026-12.md)
- [`../memory/archive/sim-legacy/05-roadmap.md`](../memory/archive/sim-legacy/05-roadmap.md)
  (and `.zh-CN.md`)
