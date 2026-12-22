# Building and running instances

Operational guide for fetching pinned sources, building instances, and
starting/cleaning them. Detailed test suites and benchmarks are in
[`testing.md`](testing.md); release packaging is in [`release.md`](release.md);
container usage is in [`container.md`](container.md).

## Host prerequisites

Run:

```bash
./run.sh check-host
```

Required: `git`, `make`, `gcc`, `bison`, `flex`, `bc`, `python3` (3.8+), Rust
(`cargo`, `rustc` 1.78+, needed to read the simulator's `Cargo.lock` v4),
`flock`, `cpio`, `file`, `sha256sum`, `tar`, `curl`, `pkg-config`, and the
RISC-V cross toolchain (`riscv64-linux-gnu-{gcc,ar,objcopy,nm}`).

The simulator links libslirp for the x86 KVM user-mode network backend, so the
library's development files are required even for RISC-V-only builds. On
Ubuntu 22.04 install `libslirp-dev` and `libglib2.0-dev` (the latter provides
the `glib-2.0` pkg-config file that `slirp.pc` requires).

If the `cargo` on `PATH` is older than 1.78 (for example Ubuntu 22.04's 1.75)
and rustup is installed under `$CARGO_HOME` (default `~/.cargo`), the project
scripts automatically prefer the rustup toolchain. A suitable system `cargo` is
never shadowed. On Ubuntu 22.04 the cross toolchain comes from
`gcc-riscv64-linux-gnu` and `binutils-riscv64-linux-gnu`.

To skip host setup entirely, use the pinned container image described in
[`container.md`](container.md); `./run.sh test container` verifies it.

## Fetch sources and lock file

```bash
./run.sh fetch
```

`./run.sh fetch` reads `env/versions.toml` and populates `repos/` with the pinned
simulator, OpenSBI, Linux and initramfs sources. Git components are checked out
at the pinned commit (detached HEAD); tarball resources are downloaded, verified
by SHA-256 and extracted. `repos/` is a build cache and worktree parent; do not
edit it directly.

`env/versions.toml` is a committed lock file; builds only read it.

```bash
./run.sh pin <component> <commit-or-branch>
./run.sh pin rhetsim dev --from-local /path/to/rhetsim
./run.sh pin <component> --file <archive>
./run.sh verify-lock
```

- `--from-local` resolves the ref from a checkout (default `HEAD`) right after
  committing a component.
- `verify-lock` checks git HEAD/commit/clean state and tarball checksums; run it
  in CI after `fetch`.

## Instance lifecycle

```bash
./run.sh create riscv-virt
./run.sh build  riscv-virt
./run.sh start  riscv-virt
```

- `create` copies `env/instances/<name>/` into
  `workspace/instances/<name>/config/` and creates a `rhetsim` git worktree under
  `src/` when `repos/rhetsim` is available.
- `build` builds the simulator from `workspace/instances/<name>/src/rhetsim`
  when present (falling back to `repos/rhetsim`), builds OpenSBI/Linux from
  `repos/`, and links artifacts into instance `bin/` by default. Use `--copy`
  for independent copies.
- `start` launches the simulator with the built assets and configured options.
- `./run.sh update` refreshes materialized config after editing the definition;
  rebuild if build inputs changed.
- `./run.sh export` dereferences symlinks to produce a self-contained instance.

Instance definitions live in `env/instances/`:

| Instance | Definition | Notes |
|---|---|---|
| `riscv-virt` | [`env/instances/riscv-virt/README.md`](../../env/instances/riscv-virt/README.md) | Default RISC-V virt (custom, u74, c908 profiles; FPU + Ubuntu distro via `--distro`) |
| `x86-kvm` | [`env/instances/x86-kvm/README.md`](../../env/instances/x86-kvm/README.md) | Host-only x86 KVM VM (OVMF/distro or BusyBox platform) |
| `x86-kvm-dpu` | [`env/instances/x86-kvm-dpu/README.md`](../../env/instances/x86-kvm-dpu/README.md) | x86 KVM host + heterogeneous RISC-V PCIe endpoint |
| `canmv-k230` | [`env/instances/canmv-k230/README.md`](../../env/instances/canmv-k230/README.md) | K230 dual-core board/SoC bring-up |

Common instance configuration (`env/instances/<name>/instance.toml`):

- **Platform profile**: `[platform] profile` selects `custom` (instance
  `platform.toml`), `u74`, `c908` or `canmv-k230`. Reference
  profiles resolve to a machine directory in the simulator source
  (`platforms/cpu/...`); `build` flattens the selected `machine.toml` to
  `bin/<manifest>` and copies its SoC DTB to `bin/<dtb>`. `start` uses those by
  default; `RHETSIM_MANIFEST` / `RHETSIM_DTB` override.
- **Boot target**: `[run] boot = "platform"` (default) boots the built
  Image/initramfs; `"distro"` boots `[distro] image`/`kernel` as a disk with
  `memory`, `fdt_addr`, `append` (optional `initrd`). `[distro] transport = "mmio"`
  (default) uses virtio-mmio; `"pci"` uses virtio-pci. `build` also materializes
  `bin/fw_jump.distro.bin` with `FW_JUMP_FDT_ADDR=$fdt_addr`. `start --platform`
  / `--distro` (or `RHETSIM_BOOT`) overrides.
- **Reboots**: `[run] max_reboots` is passed as `--max-reboots` (default 0 stops
  on the first reset request). The reference DTB describes the QEMU-virt SiFive
  test finisher at `0x100000`, so guest `poweroff`/`reboot` reaches OpenSBI SBI
  SRST; a reboot rebuilds the simulated machine up to that many times.
- **Network**: `[net] backend` attaches one NIC when present: `user`/`slirp`,
  `null`, `loopback`, `socket-connect:HOST:PORT`, `socket-listen:HOST:PORT` or
  `tap[:NAME]`. `[net] transport` selects `mmio` (default) or `pci`; `start`
  passes `--virtio-net --net-backend` or `--pci-virtio-net --pci-net-backend`
  unless the caller already provided NIC flags. User mode exposes `10.0.2.0/24`
  (guest `10.0.2.15`, gateway `10.0.2.2`) on top of libslirp.
- **PCIe**: the QEMU-virt PCIe host bridge (ECAM `0x3000_0000`, 32-bit memory
  window `0x4000_0000`) exists automatically when a device uses `pci`
  transport (`[distro] transport = "pci"`, `[net] transport = "pci"`, or
  `--pci-virtio-blk`/`--pci-virtio-net`). Each virtio-pci function gets its own
  root port (`00:04.0`, `00:08.0`, ...); first INTx base is PLIC 32, second 36,
  etc. The DTB describes no MSI controller, so guests use legacy INTx.
- **Quick mode**: `rhetsim -machine virt -m 64M -smp 2 -bios ... -kernel ...
  -initrd ... -nographic` builds the manifest from presets and generates the
  DTB; see `rhetsim:docs/guides/quick-mode.md`.

### Run isolation, ports and limits

`./run.sh start` serializes one active run per instance and records each run's
runtime metadata in `workspace/instances/<name>/run/sessions/<run-id>/`
(`run.json`, `ports.json`, `pid`, optional `limits.json` and `sandbox.json`).
The active run's port leases are released when it exits; `clean`/`destroy`
also drop any leases for the instance.

- **Per-instance ports**: use `{port:NAME}` in a simulator/config string, for
  example `[net] backend = "socket-listen:127.0.0.1:{port:net}"` or an
  explicit flag. `start` allocates a free TCP port under a global lock in
  `workspace/locks/ports.json`, replaces the placeholder in config and
  simulator arguments, and exports `RHETSIM_PORT_<NAME>` and
  `RHETSIM_PORTS_FILE=<session>/ports.json` to the simulator. The default
  range is `40000..49999` (`RHETSIM_PORT_START` / `RHETSIM_PORT_END`).
- **Host resource limits**: set `[limits]` in `instance.toml`
  (`cpus`, `memory`, `pids`, `io_weight`) or override per run with
  `--cpus N`, `--mem-limit SIZE`, `--pids N` and `--io-weight N`; pass
  `--no-limits` to ignore `[limits]`. Limits map to cgroup v2 `cpu.max`,
  `memory.max`, `pids.max` and `io.weight`. On an unprivileged host without a
  writable cgroup hierarchy, `start` uses `systemd-run --user --scope` and
  verifies the requested controllers were applied; missing controllers fail
  closed (CPU/IO limits need the `cpu`/`io` controllers delegated to the user
  slice, or `RHETSIM_CGROUP_BASE=<delegated cgroup dir>` for direct mode).
  `--cgroup-mode auto|direct|systemd` selects the backend explicitly.
- **Sandbox backend**: `--sandbox` (`auto`), `--sandbox=bwrap`,
  `--sandbox=oci` or `[run] sandbox` wraps the simulator. `bwrap` runs with a
  read-only root filesystem, writable `workspace/` and `rhetsim-runs/`, private
  user/pid/ipc/uts/cgroup namespaces, host networking and `/dev/kvm` when
  present. `oci` runs in the dev container image (`RHETSIM_SANDBOX_IMAGE`,
  default `RHETSIM_CONTAINER_IMAGE` or `rhetsim-dev-platform:local`) with
  `CONTAINER_RUNTIME` (docker/podman), the repository bind-mounted at the same
  absolute path, host networking and `/dev/kvm` when present; extra host paths
  can be exposed read-only with `RHETSIM_SANDBOX_MOUNTS=path1:path2`. With OCI,
  resource limits are passed to the container runtime. Host binaries must be
  compatible with the image's glibc baseline (see
  [`container.md`](container.md)); use bwrap or build inside the image for
  host-built artifacts. `--no-sandbox` disables a configured default for one
  run.
- Validate the isolation helpers without booting a simulator:

```bash
./run.sh test isolation
```

The gate exercises concurrent port allocation, placeholder expansion through
`instance-run`, invalid-limit rejection, cgroup enforcement when available,
and bubblewrap/fake-OCI command construction.
- **Reuse existing tree**: during migration, skip a full rebuild by linking an
  existing `rhet/` tree:

```bash
./run.sh build riscv-virt --reuse-existing /path/to/rhet
```

This records `reused_from` in `bin/runtime.manifest.json`; it copies by default
(`--link` to point at the tree instead).

The underlying implementations remain in `scripts/instance-*.sh`; `./run.sh` is
the single command entry.

### x86 heterogeneous SoC instance (`x86-kvm-dpu`)

`env/instances/x86-kvm-dpu/` defines a full-system x86 KVM host with the
heterogeneous RISC-V PCIe endpoint. `[machine] type = "x86-kvm"` selects the x86
build/run path and `variant = "hetero"` stages the endpoint: build resolves the
running host bzImage, builds a BusyBox ext4 rootfs with the hetero driver and
vDPA staging, builds the M5-D inner OS bundle, and copies scenario manifests
into `bin/scenarios/`.

```bash
./run.sh create x86-kvm-dpu
./run.sh build  x86-kvm-dpu
./run.sh start  x86-kvm-dpu                           # AlmaLinux + RISC-V DPU, tmux split
./run.sh start  x86-kvm-dpu --platform --scenario vdpa
./run.sh test hetero-soc x86-kvm-dpu                  # virtio, inner, vdpa and sriov scenarios
./run.sh test dpu-bench x86-kvm-dpu                   # D4 VF benchmark + isolation evidence
./run.sh test evidence x86-kvm-dpu                    # P1 checker + NPU/DPU evidence gate
```

Default `start` boots `[distro]` AlmaLinux through OVMF with the endpoint
attached (`dpu_inner_os = "m5d"`, `dpu_virtio = "inner"`); the left tmux pane
is the outer console and the right pane the inner UART. The endpoint appears as
`1af4:5256` plus the M5-D virtio-blk function (`1af4:1042`, `/dev/vdb`,
16 MiB). `--platform --scenario <name>` selects built BusyBox scenarios
(`shell`, `virtio`, `inner`, `vdpa`, `sriov`, `baremetal`); `--batch` disables
tmux and writes the UART log. The `sriov` scenario creates a virtio-net VF and
checks DHCP, ping and the PF mailbox query; `test dpu-bench` writes reports to
`logs/dpu-bench/`. System tmux is used when present;
`scripts/install-tmux-local.sh` extracts a user-local copy without root. The
M5-A bare-metal scenario is kept for manual use and is not part of
`test hetero-soc`.

Design/history: [`../memory/hetero-soc-instance.md`](../memory/hetero-soc-instance.md),
[`../memory/hetero-riscv-soc.md`](../memory/hetero-riscv-soc.md),
[`../memory/dc-1-x86-dpu.md`](../memory/dc-1-x86-dpu.md).

### x86 KVM instance (`x86-kvm`)

`env/instances/x86-kvm/` is the host-only instance: `[machine] variant =
"plain"` builds the simulator, the host bzImage and a minimal BusyBox ext4
rootfs, then copies scenario manifests into `bin/scenarios/`. There is no
RISC-V endpoint, inner OS bundle or tmux split (`[machine] tmux = "false"`).

```bash
./run.sh create x86-kvm
./run.sh build  x86-kvm
./run.sh start  x86-kvm                                  # [distro] qcow2 via OVMF
./run.sh start  x86-kvm --platform                       # interactive BusyBox shell
./run.sh start  x86-kvm --platform --scenario boot --batch
```

`[run] boot = "distro"` is the default: `start` reads `[distro] image/kernel/
initrd/memory/append`, or—when `[distro] firmware` is set—maps that UEFI flash
image (OVMF.fd) at 4 GiB and starts at the x86 reset vector. The firmware path
provides Q35 LPC/PM base, CMOS memory-size registers, prefetchable 64-bit
virtio BARs and modern virtio subsystem IDs for OVMF's Virtio10 driver, plus a
minimal QEMU fw_cfg carrying ACPI tables and the table linker/loader script
(OVMF installs FADT/DSDT/MADT/MCFG; Linux uses ACPI PM timer, SMP topology,
PCIe ECAM and S5/reset). `[distro] iommu = "true"` adds virtio-iommu + VIOT:
boot disk stays outside translation, while virtio-rng/net use
`ACCESS_PLATFORM` and per-endpoint translation. Distribution images are staged
as per-instance symlinks under `workspace/instances/<name>/images/`; COW
overlays stay with the instance and an existing `<image>.cow` beside the base is
copied once on first use. `--platform` selects the built BusyBox scenarios.

The OVMF image lives in `workspace/shared/firmware/ovmf/` (built from EDK2
`edk2-stable202611`, `OvmfPkg/OvmfPkgX64.dsc`, `RELEASE`, `GCC`; uncommitted).
Set `[distro] firmware = ""` to boot the extracted kernel and initramfs
directly. Guest resets rebuild up to `[run] max_reboots` (or `--max-reboots`);
poweroff exits 0. Kernel resolution follows `scripts/lib/x86.sh`:
`RHETSIM_X86_KERNEL`, `/boot/vmlinuz-$(uname -r)`, then cached linux-image
package. See [`../../env/instances/x86-kvm/README.md`](../../env/instances/x86-kvm/README.md)
and [`../memory/x86-kvm.md`](../memory/x86-kvm.md).

### K230 CanMV-K230 instance (`canmv-k230`)

`env/instances/canmv-k230/` defines the K230 board bring-up: the simulator
machine `canmv-k230` layers the board over the `k230` SoC with two T-Head C908
harts, 512 MiB DRAM at `0x0`, a 223-source PLIC at `0xf00000000`, CLINT at
`0xf04000000`, and UART0/UART3 at `0x91400000`/`0x91403000` (DesignWare UARTs
with 32-bit-spaced registers, `earlycon=uart8250,mmio32,0x91400000`). The
definition selects `[platform] profile = "canmv-k230"`, flattening
`platforms/cpu/embedded/canmv-k230/machine.toml` to `bin/platform.toml`
and copying `soc/k230.dtb` to `bin/k230.dtb`.

The vendor K230 SDK is not part of `./run.sh fetch`: place a v2.0 checkout at
`repos/k230_sdk` or set `RHETSIM_K230_SDK`. `scripts/build-k230-firmware.sh`
builds `fw_payload.bin` from `src/common/opensbi` with `K230_LITTLE_CORE=1`
and the kernel embedded at `0x08000000 + 0x200000`; `build` installs it as
`bin/fw_jump.bin`. Linux runs on CPU0 with `maxcpus=1` because the vendor
firmware has no usable HSM; CPU1 remains the big-core RT-Smart hart.

Additional K230 build/run scripts (see individual scripts and memory notes):

- `scripts/build-k230-image.sh` / `scripts/tests/k230-image.sh`: official SD
  image boot (firmware head + Linux 5.10 Image/DTB + SDHCI).
- `scripts/build-k230-rt-smart.sh`: self-built no-V RT-Smart on CPU1 (patches
  plus CDK/IPCM/sharefs libs; downloads the RT-Thread musl toolchain on first
  use).
- `scripts/build-k230-ai-probe.sh` / `scripts/build-k230-ai-harness.sh`:
  K3.0 KPU/AI2D probe and K3.x/AI end-to-end harness.
- CLI supports dual-firmware boot (`--big-core-firmware`, `--big-core-addr`,
  `--aux-uart-log`), K230 mailbox modeling, and scripted console input/dumps
  (`--uart-input`, `--aux-uart-input`, `--uart-input-at`, `--dump-mem`,
  `--dump-mem-at-ms`). Shared SRAM/KPU L2/SYSCTL/PLL and finisher/IPCM address
  details are in the K230 memory notes.

```bash
./run.sh create canmv-k230
./run.sh build  canmv-k230
./run.sh start  canmv-k230 --batch --steps 300000000
./run.sh test k230
```

K230 test suites (`k230`, `k230-image`, `k230-rtos`, `k230-official-rt`,
`k230-sharefs`, `k230-probe`, `k230-ai`, ...) are described in
[`testing.md`](testing.md). Background and bring-up details:
[`../memory/k230-reference.md`](../memory/k230-reference.md),
[`../memory/k230-official-rt.md`](../memory/k230-official-rt.md),
[`../memory/k230-dual-console.md`](../memory/k230-dual-console.md),
[`../memory/k230-ipcm.md`](../memory/k230-ipcm.md),
[`../memory/k230-power.md`](../memory/k230-power.md).

## Shared artifacts and root filesystem

`./run.sh create` never builds anything; it materializes config and optional
worktrees. `./run.sh build` builds the simulator, OpenSBI and Linux, reusing
content-addressed artifacts under `workspace/shared/build/`, then assembles the
prebuilt rootfs:

- Instance `bin/` entries are symlinks into the shared cache by default; use
  `--copy` to materialize independent copies.
- The root filesystem is a **prebuilt resource** from `rhetsim-initramfs`
  (`initramfs.cpio` at the pinned commit), copied into
  `workspace/shared/resources/initramfs/<id>/`. Rebuilds are optional
  maintainer tools under `tools/initramfs/`.
- The kernel is built **without** an embedded initramfs
  (`CONFIG_INITRAMFS_SOURCE` stays empty). `instance-run.sh` passes `--initrd`;
  the simulator writes `linux,initrd-start/end` into the DTB `/chosen` node.
  Changing the rootfs does not rebuild the kernel.
- `./run.sh export` dereferences the symlinks, so an exported instance is
  self-contained.
- The 4/8-hart tests and integer benchmark use a separate
  `CONFIG_NR_CPUS=64` kernel variant built on demand by
  `scripts/build-smp-kernel.sh` (fragment `smp-8hart.config`, merged after the
  instance fragment). 64 is the platform maximum (`-smp` cap and Kconfig max
  with `CONFIG_RISCV_SBI_V01=y` on 64-bit). It is cached like any kernel build,
  not part of `./run.sh build`, may be reclaimed by `cache-gc`, and does not
  change the 2-hart instance kernel or reference DTBs/goldens.

## Build pipeline

`scripts/build-all.sh --instance <name>` runs, in order:

1. `build-simulator.sh` — `cargo build --release --bin rhetsim`.
2. `build-firmware.sh` — OpenSBI `fw_jump.bin` for `generic`/RV64.
3. `build-kernel.sh` — Linux 6.1 with the instance config, no embedded initramfs.
4. Rootfs — copy the pinned/prebuilt `initramfs.cpio` from `rhetsim-initramfs`
   into the shared resource cache; no BusyBox build.

Every build stage is cached by a build ID derived from its inputs. Re-running is
cheap unless a pinned commit, config or patch changed.

## Patches

Component patches are applied without touching `repos/`:

- Global patches: `env/patches/<component>/*.patch` (all instances).
- Instance patches: `env/instances/<name>/patches/<component>/*.patch` (one
  instance).

`<component>` is `rhetsim`, `opensbi` or `linux`. Patches are named
`NNNN-short-description.patch` and applied in lexical order, global layer first.
The build scripts create a temporary git worktree at the pinned commit, apply
the patches there, build, and remove the worktree. The ordered patch set is
included in the component build ID, so only that component rebuilds when a patch
changes.

Patches cannot be combined with uncommitted tracked changes in the component
source worktree; commit or stash them first. Instance patches are copied into
`workspace/instances/<name>/config/patches/` by `./run.sh create`/`update` and
refreshed from the definition by `./run.sh update`.

Optional maintainer tools (not part of `./run.sh build`):

- `tools/toolchain/build-toolchain.sh` — soft-float musl sysroot.
- `tools/initramfs/build-initramfs.sh` — rebuild BusyBox/initramfs from source.

When the guest kernel has `CONFIG_MODULES=y`, the default build overlays the
NPU KMD and its userspace tools into the initramfs **only if** a soft-float
`musl-gcc` exists under `workspace/shared/toolchain` (or `NPU_CC` is set; the
container image provides it at `/opt/rhetsim/toolchain`). Without that
optional toolchain the build logs a warning and keeps the base initramfs;
`./run.sh test npu`/`npu-bench` still require the toolchain.

## Important details

- RISC-V CPU units choose a profile with `cpu_type`: `virt` (default, the
  implemented standard extensions including F/D), `u74` (SiFive U74),
  `c908` (T-Head C908, aligned with QEMU `thead-c908`, including Smepmp and
  XThead vendor extensions), or `c908v` (`c908` `partial` RVV 1.0 subset,
  aligned with QEMU `thead-c908v`; V is not advertised in `riscv,isa`). The
  CLI rejects a profile whose declared extensions are neither implemented nor
  explicitly recorded as partial. The default
  `riscv-virt` kernel is built with `CONFIG_FPU=n`, so its user space must use
  the `lp64` soft-float ABI; a distro `riscv64-linux-gnu` toolchain defaults to
  `lp64d` and will fault; use the sysroot's `musl-gcc` for target programs.
  `virt` advertises F/D, but enable FPU in the kernel (and use an lp64d
  userland) before expecting floating-point code to run.
- The optional sysroot built by `tools/toolchain/` is static-only
  (`make install SHARED_LIBS=`); it has no `libc.so`, matching the static user
  space. `musl-gcc` generates its specs file from `lib/musl-gcc.specs.in` at run
  time, so sysroots and SDKs are relocatable.
- Kernel builds are out-of-tree (`make O=...`), which requires a clean source
  tree (no in-tree `.config`). Use a clean clone or a detached `git worktree`;
  the build script rejects a source tree that already has `.config`. Build with
  `make ARCH=riscv CROSS_COMPILE=riscv64-linux-gnu-`; a bare `make` reconfigures
  for the host architecture.
- The kernel defconfig is a full config captured from bring-up. Fragments are
  merged with the kernel's `scripts/kconfig/merge_config.sh`, so they can
  override defconfig values without duplicate-symbol reassignment warnings.

## Cleaning

```bash
./run.sh clean riscv-virt          # remove bin/logs/run
./run.sh clean riscv-virt --all    # remove the whole workspace
./run.sh destroy riscv-virt --yes  # remove workspace + worktrees
./run.sh gc --days 7               # dry-run shared cache GC
```
