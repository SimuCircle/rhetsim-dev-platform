# Current plan and progress

<!-- status:begin: generated from docs/status/status.json; run ./run.sh status render -->
> **Status snapshot (generated).** Platform release `v0.4.1` · simulator
> pinned `b42d33e8affc` · updated 2026-12-23. Current focus: Post-A7 focus:
> platform follow-ups P3/P4/P7 (收敛与深入优先), then platform expansion.
>
> Source of truth: `docs/status/status.json`; rendered by
> `./run.sh status render` into `README.md`, `docs/status/roadmap.md` and this
> block.
<!-- status:end -->

> **Live status source:** [`../status/status.json`](../status/status.json).
> This file is a short active queue; the chronological progress log is archived
> at [`archive/current-plan-2026-12.md`](archive/current-plan-2026-12.md).
> Detailed evidence for completed work lives in the closeout notes indexed by
> [`MEMORY.md`](MEMORY.md).
>
> **Proposed release track:** [`../plans/roadmap.md`](../plans/roadmap.md)
> (`PLAN-REL`, status: `proposed`; `REL-M0` decisions `DEC-001`–`DEC-006`
> pending; `DEC-007` decided: 外部 IP ABI v1 边界，ABI v2 post-v1.0) and [`../plans/master-plan.md`](../plans/master-plan.md)
> (`PLAN-MASTER`) describe the full-scenario release plan; they do not change
> this active queue until REL-M0 is accepted.

## Active queue

- **P3 — SDK consumer CI**：add consumer-side CI that downloads a released
  `rhetsim-cli` / `rhetsim-sdk-env` asset from GitHub, builds the example and
  boots it end to end; release process and assets are in
  [`../ops/release.md`](../ops/release.md).
- **P4 — release automation and isolation**：automate release
  packaging/publishing; add per-instance port allocation, cgroup limits and
  an optional sandbox backend (OCI/devcontainer image and smoke gate already
  exist).
- **P7 — JIT/SMP follow-ups**：decide whether to continue page-level TB
  invalidation (attempted, not merged) and maintain the MTTCG/JIT benchmark
  baselines; see [`jit-perf-tuning.md`](jit-perf-tuning.md) and
  [`jit-branches.md`](jit-branches.md).
- **Ecosystem follow-ups**：real external simulator adapters and
  CXL/coherency data planes; architecture/spec work belongs in the simulator
  repository (`rhetsim:docs/INDEX.md`), delivery evidence belongs in
  `docs/memory/`.

## Planned backlog

- **ARM-M6G — M6g.metal ARM64/OVMF**：Neoverse N1、统一
  `QEMU_EFI.fd` + OVMF/ACPI、fw_cfg MMIO、PSCI 与 AlmaLinux 10 aarch64；
  `ARM-S0`（OVMF 探针与决策）→ `ARM-S6`（回归收口），见
  [`arm-m6g.md`](../plans/projects/arm-m6g.md)。
- **DPU-SAPPHIRE — Corundum NIC + Sapphire DPU**：先建模 Corundum NIC，
  再构建 Sapphire DPU（RISC-V 控制面、SR-IOV/VF、ACL/流表、隧道、
  加解密/压缩、QoS、遥测、virtio-net/blk）；阶段 0–5，见
  [`dpu-requirements.md`](../plans/projects/dpu-requirements.md)。现有
  `rhetsim-accel-dpu` 已完成的 VF/IOMMU/virtio-net 能力及后续限制见
  [`d2-vf-iommu.md`](d2-vf-iommu.md)、[`d3-virtio-net.md`](d3-virtio-net.md)。

## Plans and archives

- Unified roadmap and phase plans: [`../status/roadmap.md`](../status/roadmap.md)
- Coverage matrix and gaps: [`../status/coverage.md`](../status/coverage.md)
- Historical plans: [`plans/`](plans/)
- Archived progress streams and old plans: [`archive/`](archive/)
