# RhetSim Dev Platform

Source/build domain for [RhetSim](https://github.com/hetworld/rhetsim): fetch pinned
component sources, build the cross toolchain, simulator, firmware, kernel and
initramfs, run isolated instances, and publish the rhetsim-cli and SDK env
release assets consumed by `rhetsim-software-dev-platform`.

<!-- status:begin: generated from docs/status/status.json; run ./run.sh status render -->
> **Status: Architecture A0–A7, migration Phases 5A/5B and CLI-UX P0–P2
> complete; A7.4b guest-visible PCIe hotplug closes A7.** The architecture
> track has closed A0–A5: the component object model and manifest expansion
> (A1), the Domain/ExecutionScope/Boundary v1 runtime with DC-1/EM-1 (A2), the
> Component Kit API and conformance harness (A3), the
> ModelDesc/functional-performance model family (A4), and cross-cutting
> heterogeneous capabilities (A5): fabric/translation/IRQ/security boundary
> kinds with typed manifest schema and validation, boundary-owned DMA ports,
> PCIe function-level reset, component-declared composite child domains, an
> executable typed BootSequencer with SCP-first/release-AP ordering, and the
> DC-2/EM-2 reference topologies. Migration Phase 5A (control-plane
> extraction) is complete: Request/MachineProvider/execute, provider-built
> quick manifests, shared Inspect/run manifest sources, manifest-declared
> Platform/FirmwareBoot routing, and the 5a-closeout gate. Migration Phase 5B
> (CPU modularization) is complete: host-backend seam
> (call_conv/native_backend and the aarch64 backend), generic per-arch CPU
> profiles, CPU CK migration with conformance, arch-dispatched boot/DTB
> construction, and the cpu-mod-closeout gate. The CLI-UX monitor v1 and
> CLI-UX P0/P1 are complete: audience-aware grouped help and topic help,
> --version with build commit/pin, --list-machines discovery, stdout/stderr
> and exit-code contract, documented -nographic semantics, the rhetsim run
> scenario path, canonical --run-time/--time budgets and CliError convergence,
> and the shared rhetsim-test test/CI frontend with binary-scoped options,
> exit codes and deterministic reports, validated by the extended
> cli-ux-closeout gate. A6 validation, observability and evidence is complete:
> schema v1 evidence bundles with canonical SHA-256 digests and artifact
> hashes, metrics/checker/timeline integration, deterministic replay with
> first-divergence diffs and skip policy, domain-tree introspection and
> observability declarations/test doubles (PMU/RAS/error injection),
> independent evidence/replay/coverage/multi-instance/conformance gates, and
> the a6-closeout gate. CLI-UX P2.A (test-driver migration and CLI cleanup) is
> complete: test-only flags live on rhetsim-test only, rhetsim-cli rejects
> them, help/topics and tests are binary-scoped, platform scripts/builds use
> rhetsim-test, and SDK release assets exclude it. CLI-UX P2.B (user-facing
> subcommands and structured errors) is complete: rhetsim
> inspect/validate/evidence show provide deterministic text/JSON output with
> verified evidence artifacts, legacy inspection flags remain compatible, and
> global --error-json emits stable usage/runtime/skip errors on stderr for
> both rhetsim-cli and rhetsim-test while preserving exit codes 0/1/2/3.
> CLI-UX P2.C (JSON monitor events, shell completion, QMP wiring and pre-A7
> component authoring commands) is implemented: monitor streams share a
> schema-v1 JSON-lines envelope with lifecycle events and pure JSON stdout,
> completion generates bash/zsh/fish from option metadata, local QMP runs over
> a 0600 unix socket mapped to the Session, and component new/conformance wrap
> the timer template and crate conformance tests; the A7 ip CLI remains. A7.1
> (dynamic plugin ABI v1) is implemented: stable C ABI types and header
> (rhetsim-plugin-abi), dlopen loader converted into ComponentClass
> (rhetsim-plugin-host), Rust author SDK (rhetsim-plugin), Rust/C plugin
> templates, static/dynamic conformance parity, panic/version/error isolation
> tests, and repeatable CLI --plugin startup loading. A7.2 (IP packages and
> local library) is implemented: ip.toml validation and content digests,
> conformance-gated local install with generated reports/install
> metadata/audit log, CLI ip install/list/remove, --ip startup loading,
> developer-monitor ip list/install/remove/load/unload with canonical
> ip.loaded/ip.unloaded events and zero-live-instance unload checks, and
> session evidence IP records. A7.3a (dynamic topology framework) is
> implemented: container-owned hotplug slots with fixed BDF/INTx/MMIO
> resources, Unit quiesce/power/shutdown hooks, manifest slots/templates
> validation, developer-monitor slot commands and component add/del aliases,
> canonical slot.* events, slots evidence and the endpoint fixture; the
> runtime load path is unified on conformance-gated ip load/unload. A7.3b
> (interop boundary declarations/interfaces) is implemented:
> ExternalDomain/Cxl/Chiplet boundary kinds with COHERENCY capability,
> manifest blocks and validation (external adapter/endpoint/windows, CXL
> protocols/HDM/IDE/TSP, chiplet protocol/links/coherency/QoS), deterministic
> ExternalDomain loopback test double, DC-3 and chiplet die-to-die reference
> manifests, CLI listing/validation and declaration-only warnings; the DC-3
> coverage column is marked partial (declarations/test doubles only). A7.4a
> (slot domain resource binding, PCIe slot/hotplug model and slot-owned
> virtio-pci endpoint) and A7.4b (RISC-V boot-path slot wiring, guest-visible
> pciehp/virtio-pci hotplug end-to-end, deterministic test/gate) are
> implemented; A7 is complete. Remaining ecosystem work covers real external
> simulator adapters and CXL/coherency data planes.
>
> **Current focus: A0–A7, 5A/5B and CLI-UX P0–P2 complete.** The architecture
> track, migration Phases 5A/5B and CLI-UX P0–P2 are complete. A7.1 provides
> the C ABI v1 plugin loader/SDK; A7.2 provides ip.toml IP packages and the
> conformance-gated local library; A7.3a provides the hotplug slot framework
> and slot/component dev commands; A7.3b provides ExternalDomain/Cxl/Chiplet
> boundary declarations, validation, deterministic test doubles and
> DC-3/chiplet reference manifests; A7.4a/A7.4b provide slot domain resource
> binding, the PCIe slot/hotplug model, the slot-owned virtio-pci endpoint,
> RISC-V boot-path wiring and guest-visible pciehp/virtio-pci hotplug
> end-to-end. Remaining ecosystem work covers real external simulator adapters
> and CXL/coherency data planes.
>
> Platform release `v0.4.1`; pinned simulator `a95b6c9b9954`; status updated
> 2026-12-15.
<!-- status:end -->

## Layout

```text
env/        declarative environment definitions (versions, configs, patches, instances)
scripts/    executable orchestration (build, instance, release, tests)
tools/      optional maintainer tooling (toolchain, initramfs rebuild)
software/   guest/bare-metal software (endpoint firmware, guest driver)
repos/      fetched component sources (gitignored; worktree parent)
workspace/  instances and build artifacts (gitignored)
docs/       architecture/build/SDK/release docs and docs/memory/
.claude/    project skills and shared Claude settings
```

Here `tools/` is optional maintainer tooling; the rhetsim repository's
`tools/` holds the simulator's product entry points instead.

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
./run.sh build riscv-virt --reuse-existing /home/leo/leo/workspace/rhet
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

`x86-kvm-dpu` starts one full system with two consoles: the outer x86 Linux
shell in the left pane and the inner RISC-V Linux UART in the right pane, with
keyboard input forwarded to the inner console. Switch panes with
`C-b Left/Right`. The default `shell` scenario uses the M5-E2 topology and can
exercise the virtio, inner-service and vDPA flows from a single boot;
`start --scenario virtio|inner|vdpa|shell` selects one topology explicitly. See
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

- `./run.sh build <name>` builds `rhetsim-cli`, OpenSBI and Linux, then assembles
  the prebuilt rootfs. It prefers the instance worktree
  `workspace/instances/<name>/src/rhetsim` when present.
- `./run.sh start <name>` starts the simulator interactively.
- `./run.sh start <name> --batch` runs non-interactively and writes
  `workspace/instances/<name>/logs/<run-id>/uart.log`.
- An instance can declare a distribution boot in `[distro]` and select it with
  `[run] boot = "distro"`; `./run.sh start <name>` then boots that image as a
  virtio-mmio disk without the platform initramfs, and `build` materializes the
  matching `bin/fw_jump.distro.bin`. `--platform` selects the built
  kernel/initramfs instead. See `env/instances/riscv-virt-advanced/README.md`.
- `./run.sh test boot <name>` boots Linux and asserts the `RHETSIM_INIT_OK` marker.
  Pass simulator flags after `--`, e.g. `./run.sh test boot <name> -- --no-jit`.
- `./run.sh test sim` runs `cargo test --workspace` in the instance's
  `src/rhetsim` worktree.
- `./run.sh test a2-closeout` runs the A2 acceptance matrix (DC-1/EM-1
  contract boots, dual-domain mailbox, PowerControl, isolation/checker and
  the compatibility boot path) and writes
  `logs/a2-closeout/a2-closeout.{json,md}`. The DC-1 boot needs `/dev/kvm`
  plus the AlmaLinux image and OVMF firmware; `--skip-dc1` records a
  partial run.
- `./run.sh test a3-closeout` runs the Component Kit gate: typed
  config/schema and descriptor output, RegisterBank/regs! and the
  IrqOutput/DmaClient/Clock/Trace handles, the UART/PLIC/NPU conformance
  suites, the external-author template trial, the components-only-CK
  dependency rule and the compatibility boots. Reports land under
  `logs/a3-closeout/`.
- `./run.sh test a4-closeout` runs the model-family gate: ModelDesc
  guarantees/metrics, per-fidelity factories, the fidelity selector and
  deprecated aliases, the K230 functional-vs-performance cross-model checks,
  the extended conformance suites and the compatibility boots. Reports land
  under `logs/a4-closeout/`.
- `./run.sh test x86` boots a minimal ext4 rootfs on the x86 KVM backend and
  asserts virtio-blk, virtio-console output/stdin, virtio-rng and ACPI
  poweroff in quick and manifest modes. With `qemu-img` available it also
  converts the rootfs to qcow2, boots it twice through a COW overlay, and
  checks that the base image checksum is unchanged. It needs `/dev/kvm` and a
  host bzImage (taken from `/boot` or the installed `linux-image` package and
  cached under `workspace/shared/resources/x86`). `--iommu` also boots the
  heterogeneous endpoint behind virtio-iommu; `--vdpa` hands it to the host
  vDPA subsystem (requires an M5-D bundle via `--m5d`/`--build-m5d`, the host
  vDPA modules, `/usr/sbin/vdpa` and `X86_SMOKE_VDPA=1`).
- `./run.sh test hetero-soc [name]` builds the `x86-kvm-dpu` instance and
  runs the full-system `virtio`, `inner` and `vdpa` scenarios in batch mode,
  checking the outer `/dev/vdb` data path and the inner service markers.
- `./run.sh test k230` builds and boots the `canmv-k230` instance through the
  vendor K230 little-core OpenSBI and checks the OpenSBI banner, PLIC 208,
  `ttyS0`/`ttyS1` and the init markers; see `docs/ops/build.md`.
- `./run.sh bench --runs 3` measures the Linux boot wall time and prints JIT
  counters; pass `--no-jit` for an interpreter baseline.
- Instance-specific component patches go under
  `env/instances/<name>/patches/<component>/`; they are applied in a temporary
  worktree and included in the component build ID.

Details: [docs/ops/build.md](docs/ops/build.md), [docs/ops/architecture.md](docs/ops/architecture.md).

## SDK release

The release chain publishes two assets:

- `rhetsim-cli-<version>-<arch>.tar.gz` (simulator binary + manifest) to the
  `hetworld/rhetsim` GitHub Release;
- `rhetsim-sdk-env-<version>.tar.gz` (env definitions, build recipes and
  per-instance resource references) to the `rhetsim-dev-platform` release.

`./run.sh test sdk-release --version 0.3.1 --instance riscv-virt --tag` builds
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
[HetWorld Community](https://github.com/hetworld); see [NOTICE](./NOTICE).
