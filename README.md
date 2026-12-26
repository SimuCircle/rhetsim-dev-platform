# RhetSim Dev Platform

[English](./README.md) | [简体中文](./README.zh-CN.md)

Source/build domain for [RhetSim](https://github.com/SimuCircle/rhetsim): fetch pinned
component sources, build the cross toolchain, simulator, firmware, kernel and
initramfs, run isolated instances, and publish the rhetsim and SDK env
release assets consumed by `rhetsim-software-dev-platform`.

New here? Start with the one-page [project map](docs/project-map.md).

> **Language note:** The English README is the GitHub default entry and is kept
> in sync with the Chinese translation; internal plans and the knowledge base
> are authoritative in Chinese, and status is sourced from
> [docs/status/status.json](docs/status/status.json) (the generated status block
> lives in this file).

<!-- status:begin: generated from docs/status/status.json; run ./run.sh status render -->
> **Status: Architecture A0–A7, migration Phases 5A/5B, CLI-UX P0–P2, P3
> release assets/SDK consumer CI, P4 release automation/runtime isolation, P7
> JIT/SMP performance, post-review D4 cleanup and 2026-12-22 simulator review
> closeouts complete.** Closeout evidence, digests and implementation history
> live in `docs/memory/` (including the CPU-as-unit D3 gate/fixture/regression
> closeout, post-review D4 cleanup closeout, P3 release assets/SDK consumer CI
> closeout and P4 release automation/runtime isolation closeout and P7 JIT/SMP
> performance closeout (`docs/memory/p7-closeout.md`)); all platform phases
> P0–P8 are closed; simulator-closeout track
> (GUEST-HARDEN、PLUGIN-HARDEN、MEMBUS-SPEC、CPU-COMPLIANCE、DIFFTEST-SPEC、PLIC-SPEC、GIC-CLOSE、MSI-ROUTE、VIRTIO-ROBUST、CONTROL-CLOSE、FAIL-CLOSED、ACPI-DT-FIX、KPU-ORACLE、UNIT-CAP、HOTPLUG-H2
> 已收口，见
> `docs/memory/guest-harden.md`、`docs/memory/plugin-harden.md`、`docs/memory/membus-spec.md`、`docs/memory/cpu-compliance.md`、`docs/memory/spike-difftest.md`、`docs/memory/plic-spec.md`、`docs/memory/gic-close.md`、`docs/memory/msi-route.md`、`docs/memory/virtio-robust.md`、`docs/memory/control-close.md`、`docs/memory/fail-closed.md`、`docs/memory/acpi-dt-fix.md`、`docs/memory/kpu-oracle.md`、`docs/memory/unit-cap.md`、`docs/memory/hotplug-h2.md`；2026-12-20
> 模拟器评审与 2026-12-22 评审 5 批次均已全部收口，见 `docs/memory/review-2026-12-22-plan.md` 与
> `review-2026-12-22-b1.md`–`review-2026-12-22-b5.md`) 已完成；2026-12-25
> 双评审统一修复计划 B1–B10（含 B10a 低风险治理卫生与 B10b 结构收敛）已全部收口（见
> `docs/memory/review-2026-12-25-plan.md` 与
> `review-2026-12-25-b1.md`–`review-2026-12-25-b10b.md`），铺面
> ARM-M6G/DPU-SAPPHIRE 后置；当前目标是收敛和深入，不是扩张功能；2026-12-25 起 ARM virt
> 服务器任务前期工作（PLAN-ARM-VIRT 细化与 ARM-VIRT-S0，ARM 完整 MTTCG / 跨核内存序纳入 S2/S4
> 工作包）登记为当前任务，ARM-M6G/DPU-SAPPHIRE 仍后置。
>
> **Current focus: ARM virt server preliminary work — ARM-VIRT-S0 spec
> freeze/probe and ARM MTTCG work package.** P7 JIT/SMP performance closeout
> is complete (see `docs/memory/p7-closeout.md`), and all platform phases
> P0–P8 are closed. Current focus is ARM virt server preliminary work: refine
> `PLAN-ARM-VIRT` (including the ARM full MTTCG / cross-core memory ordering
> work package in S2/S4) and execute `ARM-VIRT-S0` QEMU virt specification
> freeze/probe; convergence and depth remain the background: two ecosystem
> specifications landed on the simulator repository `dev` — the CXL/coherency
> data plane specification (`rhetsim:docs/design/cxl-coherency.md`, commit
> `bc0b1b2c`; specification only, implementation is not planned) and the
> external simulator adapter process-transport specification
> (`rhetsim:docs/design/external-adapters.md`, commit `192fc3b1`). External
> adapter delivery is complete across EXT-1–EXT-3 on `dev`: EXT-1 (RHEX
> protocol, strict JSON schema, Unix/stdio/inproc transports, hello handshake
> and child-process supervision, manifest validation, boundary arm/lifecycle
> and CLI inspection) landed at `90a1ff06`; EXT-2 (side-A/side-B window data
> plane with chunked reads and two-phase writes, atomic operations,
> external.irqs event routing, power/fault lifecycle, boundary
> metrics/checker/timeline/evidence, control-loop sync with `next_event_ns`
> idle bounds, and the `external-domain` reference fixture) landed at
> `030e795e`; EXT-3 (reusable `run_conformance` adapter suite with test_double
> and stdio/Unix mock-process coverage, CLI boot serialized boundary sync
> hooks, and gate closeout) landed at `1b8b7c53`. The
> `./run.sh test external-adapters` gate covers the full protocol, data-plane
> and conformance path; real QEMU/SystemC/RTL bridge implementations remain
> outside this repository per the specification scope. Scenario SDK releases
> are published: `riscv-virt-sdk-hello-v0.0.1` (env 0.0.7, software `c036b9f`,
> run `51475954789`) and `riscv-virt-sdk-hello-v0.0.2` (env 0.0.8, software
> `a1b4c6c`, run `51605192149`); v0.0.8 was released through the real
> `release.yml` `publish=true` workflow (this repo `78bcc31`, run
> `51476961806`, annotated tag `v0.0.8`; CLI/env releases at targets
> `192fc3b1`/`78bcc31`, v0.0.7 untouched) and software defaults are synced to
> `0.0.8`; the software consumer workflow uses `${{ github.actor }}` for GHCR
> credentials (software `26748db`), with token/GHCR credentials remaining
> pending user action; ARM-M6G/DPU-SAPPHIRE remain planned backlog behind the
> ARM virt task. P3 release assets and published SDK consumer CI are complete
> (see `docs/memory/p3-closeout.md`); see
> `docs/memory/scenario-sdk-publish-followup.md` for the remaining release
> tracking. The 2026-12-20 and 2026-12-22 simulator-closeout tracks are
> complete (see `docs/memory/guest-harden.md`, `docs/memory/hotplug-h2.md`,
> `docs/memory/review-2026-12-22-plan.md` and
> `review-2026-12-22-b1.md`–`b5.md`). Details: `docs/status/roadmap.md`,
> `docs/status/coverage.md`, `docs/reviews/2026-12-22-simulator-review.md` and
> `docs/memory/`.
>
> Platform release `v0.0.6`; pinned simulator `43b18cece842`; status updated
> 2026-12-26.
<!-- status:end -->

## Layout

```text
env/        declarative environment definitions (versions, configs, patches, instances)
scripts/    executable orchestration (build, instance, release, tests)
tools/      optional maintainer tooling (toolchain, initramfs rebuild)
software/   guest/bare-metal software (endpoint firmware, guest driver)
repos/      fetched component sources (gitignored; worktree parent)
workspace/  instances and build artifacts (gitignored)
docs/       ops/reference/status docs and docs/memory/
.claude/    project skills and shared Claude settings
```

Here `tools/` is optional maintainer tooling; the rhetsim repository's
`tools/` holds its debug/test front-ends and `templates/` holds author templates.

`env/` is the only place where build inputs are defined. `scripts/` turns those
definitions into artifacts under `workspace/`. Nothing under `repos/` or
`workspace/` is ever committed.

## Quick start

```bash
./run.sh check-host
./run.sh fetch
./run.sh verify-lock
./run.sh create riscv-virt
./run.sh build riscv-virt
./run.sh start riscv-virt
```

During migration, reuse an existing build tree instead of rebuilding everything:

```bash
./run.sh create riscv-virt
./run.sh build riscv-virt --reuse-existing /path/to/rhet
./run.sh start riscv-virt --batch
```

`--reuse-existing` consumes the old tree as-is (including an embedded-initramfs
kernel); use `./run.sh build` for the external-initrd layout.

`./run.sh help` lists all commands. `make` targets are thin aliases. The default
instance is `riscv-virt`.

## Container / devcontainer

A pinned Ubuntu 22.04 image provides libslirp, dtc, the RISC-V cross
toolchain and Rust, so no user-local libslirp prefix or `PKG_CONFIG_PATH` is
needed:

```bash
./run.sh container build
./run.sh container                 # shell with this repository mounted
./run.sh test container            # build + in-container smoke gate
```

VS Code/Codespaces can use `.devcontainer/devcontainer.json`. See
[`docs/ops/container.md`](docs/ops/container.md) for KVM, devcontainer and CI details.

A full-system heterogeneous instance is also available:

```bash
./run.sh create x86-kvm-dpu
./run.sh build x86-kvm-dpu
./run.sh start x86-kvm-dpu          # tmux: outer x86 Linux | inner RISC-V UART
./run.sh test hetero-soc x86-kvm-dpu
```

`x86-kvm-dpu` starts one full system with two consoles: by default the outer
x86 side boots AlmaLinux through OVMF and the right pane is the inner RISC-V
Linux UART, with keyboard input forwarded to the inner console. Switch panes
with `C-b Left/Right`. Use `--platform --scenario shell|virtio|inner|vdpa|sriov|baremetal`
to boot one of the built BusyBox scenarios instead. See
[env/instances/x86-kvm-dpu/README.md](env/instances/x86-kvm-dpu/README.md).

## Instance model

Each instance is a disposable, self-contained environment:

```text
workspace/instances/<name>/
├── bin/      simulator, firmware, kernel, DTB, initramfs
├── logs/     per-run UART/sim/trace logs (logs/latest points at the last run)
├── src/      optional git worktrees for components you modify
├── config/   materialized from env/instances/<name>/
└── run/      persistent disk overlays and per-run state
```

- Instance definitions are versioned in `env/instances/<name>/`.
- One active run per instance is enforced with `run/lock`; different instances
  can run in parallel.
- Expensive artifacts are shared, content-addressed and read-only under
  `workspace/shared/`; instance `bin/` entries link to them by default (`--copy`
  materializes copies). The root filesystem is a **prebuilt resource** from
  `rhetsim-initramfs`; the platform does not build it. OpenSBI and Linux are built
  locally so simulator and software can be debugged in sync.
- The kernel does not embed the root filesystem. The rootfs is loaded as an external
  initrd via the simulator's `--initrd`; changing it does not rebuild the kernel.

## Build and run

- `./run.sh build <name>` builds `rhetsim`, OpenSBI and Linux, then assembles
  the prebuilt rootfs. It prefers the instance worktree
  `workspace/instances/<name>/src/rhetsim` when present.
- `./run.sh start <name>` starts the simulator interactively.
- `./run.sh start <name> --batch` runs non-interactively and writes
  `workspace/instances/<name>/logs/<run-id>/uart.log`.
- An instance can declare a distribution boot in `[distro]` and select it with
  `[run] boot = "distro"` or `--distro`; `./run.sh start <name> --distro` then
  boots that image (virtio-mmio or virtio-pci) without the platform initramfs,
  and `build` materializes the matching `bin/fw_jump.distro.bin`. `--platform`
  selects the built kernel/initramfs instead. See
  `env/instances/riscv-virt/README.md`.
- `./run.sh test boot <name>` boots Linux and asserts the `RHETSIM_INIT_OK` marker.
  Pass simulator flags after `--`, e.g. `./run.sh test boot <name> -- --no-jit`.
- `./run.sh test sim` runs `cargo test --workspace` in the instance's
  `src/rhetsim` worktree.
- Further suites include `x86`, `hetero-soc`, `k230`, `boot-matrix`, `isa`,
  `difftest`, `smp`, `evidence`, the closeout/gate suites (`a2-closeout` …
  `a7-guest-hotplug`, `cli-ux-closeout`, `sdk-release`) and benchmarks
  (`bench --runs N`, `--compute`, `--compute-smp`, `--intbench`). Full
  commands, flags, CI workflows and diagnostics are in
  [docs/ops/testing.md](docs/ops/testing.md).
- Instance-specific component patches go under
  `env/instances/<name>/patches/<component>/`; they are applied in a temporary
  worktree and included in the component build ID.

Details: [docs/ops/build.md](docs/ops/build.md), [docs/ops/testing.md](docs/ops/testing.md), [docs/ops/architecture.md](docs/ops/architecture.md).

## SDK release

The release chain publishes two assets:

- `rhetsim-<version>-<arch>.tar.gz` (simulator binary + manifest) to the
  `SimuCircle/rhetsim` GitHub Release;
- `rhetsim-sdk-env-<version>.tar.gz` (env definitions, build recipes and
  per-instance resource references) to the `rhetsim-dev-platform` release.

`./run.sh test sdk-release --version <version> --instance riscv-virt --tag` builds
and boots the instance, packages both assets deterministically, verifies the
extracted archives and creates the annotated tag. The script never calls `gh`;
`--dry-run-publish` on the packaging scripts prints the manual release command.

`rhetsim-software-dev-platform` downloads both assets, builds the SDK
development environment with the same recipes and publishes scenario SDKs. See
[`docs/ops/release.md`](docs/ops/release.md) for the release chain and SDK layout contract.

Never commit large binaries to git: release them through GitHub Releases or the
software platform's download scripts.

## Claude assets

- Commit rules and working boundaries: [CLAUDE.md](CLAUDE.md).
- Project skills: `.claude/skills/` (`bootstrap`, `build`, `run-debug`, `release`,
  `memory-sync`).
- Project knowledge base: [docs/memory/MEMORY.md](docs/memory/MEMORY.md).

The local Claude memory directory is symlinked to `docs/memory/`, so memory
updates are versioned with the repository.

## License

Apache-2.0. Copyright 2026 OpenFunTech. RhetSim is developed in the
[SimuCircle Community](https://github.com/SimuCircle); see [NOTICE](./NOTICE).
