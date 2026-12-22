# Architecture

`rhetsim-dev-platform` is the source/build domain for RhetSim. It turns pinned
component sources into a reproducible boot stack and SDK bundles. The companion
`rhetsim-software-dev-platform` is the binary domain: it consumes SDK bundles and
does not need simulator source.

## Directory responsibilities

```text
run.sh      single command entry: fetch/create/build/start/sdk/test/...
env/        declarative inputs: versions, configs, patches, instance definitions
scripts/    executable orchestration: fetch, build, instance, package, tests
tools/      optional maintainer tooling: toolchain and initramfs rebuilds
software/   guest/bare-metal software: endpoint firmware and guest PCI driver
repos/      canonical component clones and worktree parent (gitignored)
workspace/  instances, shared build cache/resources, logs and release artifacts
sdk/        SDK layout contract, consumer examples and SDK-side scripts
docs/       architecture/ops/reference/status docs and docs/memory/
.claude/    project skills and shared Claude settings
```

`repos/` and `workspace/` are always disposable and never committed.

## Data flow

```text
env/versions.toml ──fetch──▶ repos/{rhetsim,software/{opensbi,linux,rhetsim-initramfs}}
env/instances/<name>/ ──create──▶ workspace/instances/<name>/{config,src}
repos/rhetsim + env/configs + repos/software/{opensbi,linux}
  ──build──▶ workspace/shared/build/<id> ──link──▶ instance/bin
repos/software/rhetsim-initramfs/initramfs.cpio
  ──resource──▶ workspace/shared/resources/initramfs/<id>
instance/bin + instance/config ──run──▶ instance/logs/<run-id>/ + instance/run/
instance/bin + sdk/ ──package──▶ workspace/dist/rhetsim-sdk-<version>/
tools/{toolchain,initramfs} ──optional──▶ workspace/shared/toolchain, rootfs rebuilds
```

## Instance model

An instance is a disposable environment with:

- `bin/` — simulator, firmware, kernel, DTB, initramfs.
- `logs/` — per-run UART, simulator and trace logs; `logs/latest` points at the
  most recent run.
- `src/` — optional git worktrees for components that need local changes. The
  canonical clones under `repos/` are the worktree parent. `build-all` prefers
  `src/rhetsim` for the simulator and DTB; `./run.sh test sim` runs the simulator
  workspace tests there.
- `config/` — materialized copy of `env/instances/<name>/`.
- `run/` — persistent disk overlays plus per-run sessions (`run.json`,
  `ports.json`, `pid`, `limits.json`, `sandbox.json`); `run/lock` serializes
  active runs.

Instance definitions are versioned; instance workspaces are not. You can delete
`workspace/instances/<name>/` at any time and recreate it from the definition.

## Isolation and concurrency

- Shared artifacts live under `workspace/shared/` and are content-addressed and
  read-only after publication. Instance `bin/` entries link to them by default;
  `--copy` materializes independent copies.
- The root filesystem is a **prebuilt resource** from `rhetsim-initramfs`; it is
  copied into `workspace/shared/resources/initramfs/<id>` and shared by every
  instance. The platform does not build it by default.
- OpenSBI and Linux are built locally (so simulator and software can be debugged in
  sync) and cached under `workspace/shared/build/`.
- The kernel is built without an embedded initramfs. The rootfs is loaded as an
  external initrd: the simulator places it in DRAM and writes
  `linux,initrd-start/end` into the DTB `/chosen` node, so changing the rootfs does
  not rebuild the kernel.
- Build scripts use a cache key derived from component commit, config, patches and
  host compiler; concurrent identical builds are expected to converge on the same
  immutable entry.
- One active run per instance is enforced with `workspace/instances/<name>/run/lock`
  (`flock`). Different instances can run in parallel.
- Logs and run state are always per-run (`logs/<run-id>/`, `run/sessions/<run-id>/`),
  so parallel instances never share mutable files.
- Per-instance TCP ports are allocated under a global `flock` on
  `workspace/locks/ports.lock` and recorded in `workspace/locks/ports.json`;
  dead-PID leases are reclaimed automatically. Config and simulator arguments
  may use `{port:NAME}` placeholders (expanded by `start`), and each run keeps
  its mapping in `run/sessions/<run-id>/ports.json` plus
  `RHETSIM_PORT_<NAME>` / `RHETSIM_PORTS_FILE` environment variables.
- Host resource limits use cgroup v2 (`--cpus`, `--mem-limit`, `--pids`,
  `--io-weight`, or `[limits]`): direct cgroup files when the hierarchy is
  writable, otherwise `systemd-run --user --scope --collect`. A scope-side
  verifier makes missing controllers fail closed instead of silently ignoring
  limits, and per-run cgroups are removed on exit.
- An optional sandbox backend (`--sandbox=bwrap|oci|auto`, or `[run] sandbox`)
  wraps the simulator: `bwrap` provides a read-only root filesystem, writable
  `workspace/` and `rhetsim-runs/`, private user/pid/ipc/uts/cgroup namespaces,
  host networking and `/dev/kvm` pass-through; `oci` reuses the container image
  and runtime with the repository mounted at the same absolute path, host
  networking and `/dev/kvm` pass-through. Run metadata lives in
  `run/sessions/<run-id>/{limits.json,sandbox.json}`.
- `x86-kvm` instances can select a per-scenario unit manifest with
  `start --scenario <name>`; `start` opens a tmux split with the outer x86
  console and the inner RISC-V UART when an interactive terminal is available.

## Build cache

Build entries are named by a short hash of their inputs:

```text
workspace/shared/build/sim/<build-id>/rhetsim
workspace/shared/build/firmware/<build-id>/fw_jump.bin
workspace/shared/build/linux/<build-id>/Image
workspace/shared/resources/initramfs/<id>/initramfs.cpio
workspace/shared/toolchain/<abi-id>/sysroot       # optional tools/toolchain
```

`scripts/cache-gc.sh` removes unreferenced entries older than a threshold.
Instances record the build IDs they use in `bin/runtime.manifest.json`, so GC can
avoid deleting anything still in use.

## SDK boundary

The SDK is the release contract between the two repositories. It carries the
simulator binary, firmware, kernel, DTB, initramfs, optional sysroot, examples and
a `manifest.json` with component versions, checksums, host requirements and
license information. See `docs/ops/release.md`.
