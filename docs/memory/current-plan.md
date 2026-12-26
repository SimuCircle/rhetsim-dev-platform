# Current plan and progress

<!-- status:begin: generated from docs/status/status.json; run ./run.sh status render -->
> **Status snapshot (generated).** Platform release `v0.0.6` · simulator
> pinned `17d193e9229e` · updated 2026-12-26. Current focus: ARM virt server
> preliminary work — ARM-VIRT-S0 spec freeze/probe and ARM MTTCG work package.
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
> (`PLAN-REL`, status: `proposed`; `REL-M0` decisions `DEC-001`–`DEC-011`
> all decided) and [`../plans/master-plan.md`](../plans/master-plan.md)
> (`PLAN-MASTER`) describe the full-scenario release plan; they do not change
> this active queue until REL-M0 is accepted.

## Active queue

- **ARM virt 服务器任务前期工作**：`PLAN-ARM-VIRT`（Step 1，`REL-M8`/v0.7.0）
  已登记为当前任务并进入前期工作（`active`）：细化计划（含把 ARM 完整
  MTTCG / 跨核内存序工作包纳入 S2/S4）与 `ARM-VIRT-S0` QEMU virt 规格
  冻结/探针；待 S0 产出后按 S1–S6 推进，见
  [`arm-virt.md`](../plans/projects/arm-virt.md)。
- **External simulator adapters**：设计规格与 EXT-1–EXT-3 已全部落地
  （`rhetsim:docs/design/external-adapters.md`，`rhetsim` `dev` `1b8b7c53`）：
  EXT-1 协议/传输/握手、EXT-2 窗口数据面/IRQ/时间同步/evidence、EXT-3
  `run_conformance` 套件/CLI boot 同步钩子/门禁收口均完成；真实
  QEMU/SystemC/RTL bridge 实现按规格留在外部仓/后续。
  architecture/spec work belongs in the simulator repository
  (`rhetsim:docs/INDEX.md`), delivery evidence belongs in `docs/memory/`.
- **CXL / coherency data plane（spec only）**：设计规格已完成
  （`rhetsim:docs/design/cxl-coherency.md`，`rhetsim` `dev` `bc0b1b2c`）；按 2026-12-24
  决定只出规格，**不实现**。

P7 JIT/SMP performance is closed; see [`p7-closeout.md`](p7-closeout.md).

## Planned backlog

- **Scenario SDK publish**：software 仓场景 SDK 已发布 `v0.0.1`
  （env 0.0.7，`c036b9f`）与 `v0.0.2`（env 0.0.8，`a1b4c6c`，run
  `51605192149`；含默认 SDK 版本 `0.0.2`、source cache 修复与测试参数化）；
  本仓发布遗留项已实现（`6c5f127`），并已发布 `v0.0.8`（`78bcc31`，
  `release.yml` `publish=true` run `51476961806` 复验成功，CLI/env Release
  `v0.0.8`），software 默认 env 版本同步 `0.0.8`；software consumer
  workflow 改用 `username: ${{ github.actor }}`（`26748db`）；待用户操作：
  token/GHCR 凭据收尾，见
  [`scenario-sdk-publish-followup.md`](scenario-sdk-publish-followup.md)。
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
