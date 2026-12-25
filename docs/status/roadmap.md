# Roadmap and plans

<!-- status:begin: generated from docs/status/status.json; run ./run.sh status render -->
> Current focus: A0–A7, 5A/5B (CPU-as-unit D3 closed) and CLI-UX P0–P2
> complete; post-review D4 cleanup closed; P3 release assets/SDK consumer CI
> closed; P4 release automation/runtime isolation closed; P7 JIT/SMP
> performance closed; all platform phases P0–P8 closed; simulator-closeout
> track
> (GUEST-HARDEN/PLUGIN-HARDEN/MEMBUS-SPEC/CPU-COMPLIANCE/DIFFTEST-SPEC/PLIC-SPEC/GIC-CLOSE/MSI-ROUTE/VIRTIO-ROBUST/CONTROL-CLOSE/FAIL-CLOSED/ACPI-DT-FIX/KPU-ORACLE/UNIT-CAP/HOTPLUG-H2
> 与 2026-12-22 评审 5 批次、2026-12-25 双评审统一修复计划 B1–B10（含 B10a/B10b）均
> done，收敛与深入优先); ecosystem specs landed — CXL/coherency data plane spec
> complete (spec-only, implementation not planned) and external simulator
> adapter spec complete with EXT-1 protocol/transport/handshake (90a1ff06),
> EXT-2 window/IRQ/time-sync data plane (030e795e) and EXT-3 conformance
> suite/CLI boot sync (1b8b7c53) implemented — EXT track complete; Scenario
> SDK real publish complete (`riscv-virt-sdk-hello-v0.0.1` env 0.0.7 +
> `riscv-virt-sdk-hello-v0.0.2` env 0.0.8, software c036b9f + a1b4c6c) and
> v0.0.7 release follow-ups implemented (platform 6c5f127); dev-platform
> v0.0.8 released via publish=true workflow (78bcc31, run 51476961806, tag
> v0.0.8) and software defaults synced to 0.0.8 — consumer workflow uses
> `${{ github.actor }}` (software 26748db), credentials pending user action;
> ARM virt 服务器任务前期工作（PLAN-ARM-VIRT active：ARM-VIRT-S0 规格冻结/探针，ARM 完整 MTTCG /
> 跨核内存序纳入 S2/S4 工作包）登记为当前任务；ARM-M6G / DPU-SAPPHIRE 后置.
>
> Platform release `v0.0.6`; pinned simulator `7bddd951098c`; status updated
> 2026-12-25.

| Phase | Status | Goal |
|---|---|---|
| A0 | Done | 架构契约与基线：8 条初心、覆盖矩阵、Domain/ExecutionScope/Boundary v1、双层 manifest |
| A1 | Done | 组件对象模型、自注册、scoped registry 与 manifest 展开 |
| A2 | Done | Domain/ExecutionScope/Boundary v1 运行时（DC-1/EM-1 验收） |
| A3 | Done | Component Kit / Component API 与 conformance |
| A4 | Done | ModelDesc / 功能-性能模型族、fidelity 与 metrics 契约 |
| A5 | Done | 横切能力：DmaPort、PCIe FLR、Composite、BootSequencer、DC-2/EM-2 参考拓扑 |
| 5A | Done | 控制面抽取：Request/MachineProvider/execute |
| 5B | Done | CPU 模块化：host backend、profile 泛化、CPU CK、boot/DTB 分派 |
| CLI-UX | Done | CLI 人机接口改进：help/audience、run/scenario、rhetsim-test、子命令/JSON/补全/QMP |
| A6 | Done | 验证、可观测与证据：bundle/digest/timeline/checker/replay/gates |
| A7 | Done | 动态插件 ABI、IP 包/本地库、hotplug slot、外部边界/CXL/Chiplet 声明及 guest hotplug |
| P0 | Done | 仓库骨架、实例模型、脚本与 reuse-existing 启动路径 |
| P1 | Done | Fetch/版本锁与可选 toolchain/rootfs 工具 |
| P2 | Done | 可复现模拟器/OpenSBI/Linux 构建与预构建 rootfs |
| P3 | Done | SDK 发布资产与 consumer CI：GitHub Release v0.0.7（CLI/env 双资产）、release workflow/provenance 与 software-platform consumer CI（下载→构建→hello→打包验证）完成 |
| P4 | Done | 发布自动化与运行隔离：release workflow/publish-release.sh、validation-only dispatch、per-instance 端口分配、cgroup 限制、bwrap/OCI sandbox 与 isolation gate 完成 |
| P5 | Done | 模拟器 CPU profiles M1–M4 与 SoC/Board/Machine 拓扑 M5 |
| P6 | Done | QEMU 风格 quick CLI 与生成式 DTB |
| P7 | Done | JIT/SMP 性能与基准：tiering、fast TLB、WFI、TB cache merge、MTTCG、4/8-hart 完成；page-level invalidation 已停止并归档实验分支；吞吐恢复三提交（TB cache 冷条目驱逐、MemBus 单次解析、解释器单字取指）、stdin raw-read 修复与 clippy 参数修复 landed on dev，pin 08d907bd；build d193c78945e967da（dd48bc83）通过 test sim 2112/2112 与基准复测 |
| P8 | Done | x86 KVM 后端与异构 RISC-V PCIe SoC（M5-A–E2）；x86-kvm-dpu 全系统实例 |
| GUEST-HARDEN | Done | guest 可控算术与分配硬化：NPU 输出分配上限、GPGPU VRAM 溢出、KPU 卷积溢出索引、io-dma 裸加、virtqueue 地址 checked 算术与维度上限，配对抗性 fuzz（依据 2026-12-20 模拟器评审） |
| PLUGIN-HARDEN | Done | 插件边界硬化：宿主侧 entry/vtable 调用 catch_unwind、host 回调长度/指针与错误 buffer 校验、严格 SemVer 2.0.0 与 ABI 兼容策略（依据 2026-12-20 模拟器评审） |
| MEMBUS-SPEC | Done | MemBus 授权语义收口：未对齐访问不绕过越界/权限检查、atomic_rmw/cas 要求读权限、map 执行文档声称的 strict overlap、U128 语义实现或显式拒绝（依据 2026-12-20 模拟器评审） |
| CPU-COMPLIANCE | Done | CPU 合规收口：非法编码严格 trap（JIT/解释器同路径）、总线错误转 guest 故障、未映射 CSR 与 mcounteren/scounteren trap、misa WARL、profile 门控 FP/XThead/CBO/RVV 宣称；JIT fast-TLB 去 unsafe 或原子化消除 MTTCG UB（依据 2026-12-20 模拟器评审） |
| DIFFTEST-SPEC | Done | difftest 反哺：按规范测实现（去除把 Spike 调到实现的旗标与跳过）、覆盖 JIT、全 CSR/tval/内存比较；依赖 CPU-COMPLIANCE（依据 2026-12-20 模拟器评审） |
| PLIC-SPEC | Done | PLIC 组件按 RISC-V PLIC 规范收口：源 ID 1..=1023 满配可达（修 N%32==0 最高源不可达；1024 配置按规范拒绝）、claim 清 pending/level 重挂/边沿 gateway、配置校验去 assert、MSI pulse 自清除；平台差异（K230 223 源及怪癖模式）仅经实例化配置声明，PLIC 默认纯规范语义；含 32/64/128/223/1023 与 1024 拒绝边界回归（依据 2026-12-20 模拟器评审） |
| GIC-CLOSE | Done | GICv3/CLINT/SEIP 收口：IROUTER affinity 解码、level SPI 重挂、跨 GICR/GICD 优先级、CTLR 位、CLINT 访问宽度、RISC-V mip.SEIP 归属、工厂配置校验去 assert（依据 2026-12-20 模拟器评审） |
| MSI-ROUTE | Done | 非 x86 MSI/MSI-X 真实路由：IrqDomain 接线生效、生产 virtio-pci 接通用 PciHost、addr/data 语义明确化；依赖 PLIC-SPEC 的 pulse 自清除（依据 2026-12-20 模拟器评审） |
| VIRTIO-ROBUST | Done | virtio 健壮性：坏描述符链错误完成不 wedge、feature 协商真实化（FEATURES_OK 校验与后端接收协商结果）、used-ring 屏障顺序与写错误处理、描述符/队列大小校验、EVENT_IDX、TX 长度上限（依据 2026-12-20 模拟器评审） |
| CONTROL-CLOSE | Done | 控制面收口：session 模式 boot 收尾与 graceful shutdown、批处理 evidence bundle、replay 上 CLI 并记录命令参数、时间模型单一权威（依据 2026-12-20 模拟器评审） |
| FAIL-CLOSED | Done | Realizer/manifest fail-closed：未知 kind、漏 IRQ、map 失败升为错误；deny_unknown_fields 覆盖；语义错误带 file/line（依据 2026-12-20 模拟器评审） |
| ACPI-DT-FIX | Done | ACPI/DT 收口：XSDT 校验和与 FACS/FADT 补丁、PCI DT interrupt-cells 按控制器泛化、64 位 BAR 窗口（依据 2026-12-20 模拟器评审） |
| KPU-ORACLE | Done | KPU 功能/perf 单一语义 oracle：job trace 生产接入、end<start 与 failed_jobs 对齐、AI2D intr_mask 对齐、报告措辞与证据元数据一致（依据 2026-12-20 模拟器评审） |
| UNIT-CAP | Done | Unit 能力注册表收口：Unit trait 收窄为生命周期+身份，横切能力改经 capability<T> 注册表查询，UnitCaps 从已注册视图派生，吸收 into_any/shared_handle/into_mttcg_hart 逃生口；新增能力不再改 Unit 本体，配“Unit 方法数不增长”棘轮门禁；迁移 62 个 impl 与 31 个调用点，插件 ABI 不受影响；随路清理死代码（SimClock/vm_exit/unit_thread/bus-pci 旧模型/MemSpace）（依据 2026-12-20 模拟器评审） |
| HOTPLUG-H2 | Done | H2 热插拔与 slot 不变式：H2+ready gate、生产 E1 路径、VF 受 presence/power 门控、root-port secondary bus 权威化、热插拔子设备接入真实 IrqRouter（依据 2026-12-20 模拟器评审） |
| CXL-SPEC | Done | CXL/coherency 数据面设计规格（只出规格，不实现）：CXL.io/mem/cache、HDM decode、CoherencyDomain 契约、Manifest/校验、分层与验收（rhetsim:docs/design/cxl-coherency.md，rhetsim dev bc0b1b2c） |
| EXT-SPEC | Done | 外部模拟器适配器设计规格：ExternalDomain 进程传输、RHEX 帧协议、握手、窗口/IRQ/时间同步、生命周期与验收（rhetsim:docs/design/external-adapters.md，rhetsim dev 192fc3b1）；EXT-1/EXT-2/EXT-3 全部实现（rhetsim 90a1ff06 / 030e795e / 1b8b7c53） |
| EXT-1 | Done | 外部模拟器适配器 EXT-1：rhetsim-external（RHEX 帧、strict JSON schema、Unix/stdio/inproc transport、hello 握手与子进程监督/超时清理）、ExternalDomainDesc 扩展与 fail-closed 校验、ExternalDomainBoundary arm/生命周期接入、CLI adapter/endpoint/command/windows/irqs/protocol 展示、mock 外部进程测试与 external-adapters 门禁（rhetsim dev 90a1ff06） |
| EXT-2 | Done | 外部模拟器适配器 EXT-2：窗口数据面（side-A MemTarget 映射、分块读、两阶段分块写、原子操作）、side-B local_mem 事件与 event_results、external.irqs level/edge 事件应用、电源 Off/TargetOff 与故障清理、boundary metrics/checker/timeline/evidence、控制面 step/quantum 同步与 next_event_ns 空闲限界、external-domain 参考 fixture 与数据面测试（rhetsim dev 030e795e） |
| EXT-3 | Done | 外部模拟器适配器 EXT-3：公开可复用 `run_conformance` 协议一致性套件（握手/帧/schema 负向、窗口/原子/两阶段写、sync/event_results、生命周期；test_double 与 stdio/Unix mock 进程覆盖）、mock 适配器 fixture、CLI boot SerializedTimingPoller/BoundarySyncPoller 同步钩子接线与 next_event_ns 空闲限界、metrics helper 下沉控制面维持 CLI 行数棘轮、external-adapters 门禁固化（rhetsim dev 1b8b7c53）；真实 QEMU/SystemC/RTL bridge 实现按规格留在外部仓/后续 |
| ARM-VIRT | In progress | ARM aarch64-virt 服务器任务前期工作：PLAN-ARM-VIRT 细化（含 ARM 完整 MTTCG / 跨核内存序纳入 S2/S4 工作包）与 ARM-VIRT-S0 QEMU virt 规格冻结/探针 |
| ARM-M6G | Planned | M6g.metal ARM64 参考平台：Neoverse N1、OVMF + ACPI、fw_cfg MMIO/PSCI 与 AlmaLinux 10 aarch64（阶段 0–6）；收敛与深入优先，铺面后置 |
| DPU-SAPPHIRE | Planned | Corundum NIC 建模与 Sapphire DPU 两阶段计划（阶段 0–5；现有 rhetsim-dpu-sapphire 能力已完成）；收敛与深入优先，铺面后置 |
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
- **CPU-as-unit P0–P3（D1–D3）**：平台去架构特化门禁、动态夹具与回归矩阵
  固化，证据见 [`../memory/d3-closeout.md`](../memory/d3-closeout.md)。
- **Post-review D4 cleanup**：锁策略/CLI/test 行为、文档与依赖门禁漂移、
  模型语义漂移与源码卫生，证据见
  [`../memory/d4-closeout.md`](../memory/d4-closeout.md)。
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
- D4：[`../memory/d4-closeout.md`](../memory/d4-closeout.md)
- CLI-UX：[`../memory/cli-ux-p1-closeout.md`](../memory/cli-ux-p1-closeout.md)、
  [`../memory/cli-ux-p2a.md`](../memory/cli-ux-p2a.md)、
  [`../memory/cli-ux-p2b.md`](../memory/cli-ux-p2b.md)、
  [`../memory/cli-ux-p2c.md`](../memory/cli-ux-p2c.md)
- 5A/5B 与更早流水：archived in
  [`../memory/archive/architecture-work-plan-2026-12.md`](../memory/archive/architecture-work-plan-2026-12.md)
  与 [`../memory/archive/current-plan-2026-12.md`](../memory/archive/current-plan-2026-12.md)。

## 2. Platform phases (P0–P8)

Completed phases: P0 (skeleton), P1 (lock/fetch), P2 (default build), P3
(release assets and SDK consumer CI), P4 (release automation and runtime
isolation), P5 (CPU profiles and SoC/Board/Machine topology), P6 (quick CLI
and generated DTBs), P7 (JIT/SMP performance and benchmark), P8 (x86 KVM and
heterogeneous PCIe SoC).

P3 evidence and usage: [`../memory/p3-closeout.md`](../memory/p3-closeout.md)
and [`../ops/release.md`](../ops/release.md).

P4 evidence and usage: [`../memory/p4-closeout.md`](../memory/p4-closeout.md),
[`../ops/release.md`](../ops/release.md), and
[`../ops/build.md`](../ops/build.md).

P7 evidence and usage: [`../memory/p7-closeout.md`](../memory/p7-closeout.md),
[`../memory/jit-perf-tuning.md`](../memory/jit-perf-tuning.md) and
[`../memory/jit-branches.md`](../memory/jit-branches.md).

All platform phases P0–P8 are closed.

Planned backlog:

- **Scenario SDK publish**：software 仓场景 SDK 已发布 `v0.0.1`
  （env 0.0.7，`c036b9f`）与 `v0.0.2`（env 0.0.8，`a1b4c6c`，run
  `51605192149`；含默认 SDK 版本 `0.0.2`、source cache 修复与测试参数化）；
  本仓 v0.0.7 发布遗留项已实现（`6c5f127`），并已发布 `v0.0.8`
  （`78bcc31`，`release.yml` `publish=true` run `51476961806` 复验成功，
  CLI/env Release `v0.0.8`），software 默认 env 版本同步 `0.0.8`；
  software consumer workflow 改用 `username: ${{ github.actor }}`（software
  `26748db`）；待用户操作 token/GHCR 凭据，见
  [`../memory/scenario-sdk-publish-followup.md`](../memory/scenario-sdk-publish-followup.md)。
- **ARM-M6G — M6g.metal ARM64/OVMF**：Neoverse N1、统一 `QEMU_EFI.fd` +
  OVMF/ACPI、fw_cfg MMIO、PSCI 与 AlmaLinux 10 aarch64；阶段 `ARM-S0`–`ARM-S6`，
  见 [`../plans/projects/arm-m6g.md`](../plans/projects/arm-m6g.md)。
- **DPU-SAPPHIRE — Corundum NIC + Sapphire DPU**：先建模 Corundum NIC，
  再构建 Sapphire DPU；阶段 0–5，见
  [`../plans/projects/dpu-requirements.md`](../plans/projects/dpu-requirements.md)。
  现有 `rhetsim-dpu-sapphire` 已完成的能力和后续限制见
  [`../memory/d2-vf-iommu.md`](../memory/d2-vf-iommu.md)、
  [`../memory/d3-virtio-net.md`](../memory/d3-virtio-net.md)。

## 3. Next focus

`status.json` records the current focus: the completed A0–A7 / 5A/5B /
CLI-UX / P0–P8 tracks are closed (including P7 JIT/SMP performance).
Scenario SDK releases are published: `riscv-virt-sdk-hello-v0.0.1`
(env 0.0.7, software `c036b9f`) and `riscv-virt-sdk-hello-v0.0.2`
(env 0.0.8, software `a1b4c6c`, run `51605192149`), and the v0.0.7 release
follow-ups are implemented (this repo `6c5f127`); v0.0.8 was released
through the real `release.yml` `publish=true` workflow (`78bcc31`, run
`51476961806`, annotated tag `v0.0.8`, CLI/env releases at
`192fc3b1`/`78bcc31`) and the software defaults are synced to `0.0.8`. The
software consumer workflow now derives the GHCR username from
`${{ github.actor }}` (software `26748db`); token/GHCR credentials remain
pending user action. ARM-M6G and DPU-SAPPHIRE remain the planned backlog. The
ecosystem specifications are complete:

- CXL / coherency data plane specification
  (`rhetsim:docs/design/cxl-coherency.md`, commit `bc0b1b2c`): specification
  only — implementation is not planned;
- external simulator adapters
  (`rhetsim:docs/design/external-adapters.md`, commit `192fc3b1`):
  specification complete; EXT-1 (protocol/transports/handshake) at `90a1ff06`,
  EXT-2 (window/IRQ data plane, time sync, evidence) at `030e795e`, and EXT-3
  (adapter conformance suite, mock process profiles, CLI boot sync hooks) at
  `1b8b7c53` — EXT track complete. Real QEMU/SystemC/RTL bridge implementations
  remain outside this repository per the specification scope.

> **Proposed release track:** [`../plans/roadmap.md`](../plans/roadmap.md)
> (`PLAN-REL`, status: `proposed`, `REL-M0` decisions `DEC-001`–`DEC-011`
> all decided) and [`../plans/master-plan.md`](../plans/master-plan.md)
> (`PLAN-MASTER`) sketch the full-scenario functional release plan. They do not
> change `status.json` or the focus above until REL-M0 is accepted.

## 4. Historical snapshots

Earlier roadmap and work-plan snapshots are archived unchanged for
traceability:

- [`../memory/archive/roadmap-2026-12.md`](../memory/archive/roadmap-2026-12.md)
- [`../memory/archive/architecture-work-plan-2026-12.md`](../memory/archive/architecture-work-plan-2026-12.md)
- [`../memory/archive/sim-legacy/05-roadmap.md`](../memory/archive/sim-legacy/05-roadmap.md)
  (and `.zh-CN.md`)
