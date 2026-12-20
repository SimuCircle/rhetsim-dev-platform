# Current plan and progress

<!-- status:begin: generated from docs/status/status.json; run ./run.sh status render -->
> **Status snapshot (generated).** Platform release `v0.4.1` · simulator
> pinned `3f9f1a6ee1b6` · updated 2026-12-20. Current focus: Post-A7 focus:
> remaining platform phases and ecosystem.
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

## Plans and archives

- Unified roadmap and phase plans: [`../status/roadmap.md`](../status/roadmap.md)
- Coverage matrix and gaps: [`../status/coverage.md`](../status/coverage.md)
- Historical plans: [`plans/`](plans/)
- Archived progress streams and old plans: [`archive/`](archive/)
