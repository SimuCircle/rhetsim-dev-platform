# Testing and benchmarks

Operational reference for RhetSim test suites, benchmark commands, CI
workflows and debugging-oriented test flags. Build/create/start instructions
are in [`build.md`](build.md); design details and measured results live in
`docs/memory/` and are linked below.

## Test frontends and suites

- `./run.sh test <suite> [instance] [options]` dispatches to
  `scripts/tests/<suite>.sh`.
- `rhetsim-test` (built from `tools/rhetsim-test`) is the simulator-side
  test/CI frontend; it shares options and control/execute with
  `rhetsim` but accepts test-only hooks and writes deterministic
  JSON/Markdown reports. See `rhetsim:docs/guides/quick-mode.md`.
- `./run.sh test smoke` checks repository/status/docs health; run it before
  commits. `./run.sh test container` validates the pinned container image
  (see [`container.md`](container.md)).

Common suites:

```bash
./run.sh test isolation                        # port allocation, cgroup limits and sandbox gate
./run.sh test sim                              # rhetsim-test test in src/rhetsim
./run.sh test boot riscv-virt -- --no-jit     # boot test with simulator flags
./run.sh test boot-matrix riscv-virt          # custom, U74, C908
./run.sh test isa riscv-virt                  # riscv-tests through JIT + interpreter
./run.sh test difftest riscv-virt             # instruction-level diff against Spike
./run.sh test smp riscv-virt --harts 4        # quick-mode 4-hart boot (shared max-hart kernel)
./run.sh test smp riscv-virt --harts 8 --mttcg --mttcg-mode safe
./run.sh test smp riscv-virt --harts 4 --sockets 2 --mttcg --mttcg-mode safe
./run.sh test x86                             # x86 KVM smoke boot (needs /dev/kvm)
./run.sh test arm64-linux                     # ARM64 Linux Image + minimal initramfs to /init
./run.sh test npu-bench                       # N4 NPU benchmark report
./run.sh test k230                            # CanMV-K230 boot
./run.sh test dpu-bench x86-kvm-dpu           # D4 DPU VF benchmark + isolation report
./run.sh test evidence x86-kvm-dpu            # P1 checker v1 + NPU/DPU evidence gate
./run.sh test evidence --full                 # + workspace tests + Spike difftest baseline
./run.sh test p1-closeout                     # P1 closeout matrix + report
./run.sh test a2-closeout                     # A2 domain/boundary acceptance matrix
./run.sh test a3-closeout                     # A3 Component API/conformance matrix
./run.sh test a4-closeout                     # A4 model family/fidelity/timing/metrics matrix
./run.sh bench --runs 3                       # boot wall time + JIT counters
./run.sh bench --compute --runs 3             # guest compute workload (add --no-jit to compare)
./run.sh bench --compute-smp --runs 3 [--mttcg] # two concurrent guest loops
./run.sh bench --intbench --harts 1,2,4,8 --runs 5 --iterations 200000 --mttcg
BOOT_MATRIX_MTTCG=1 ./run.sh test boot-matrix --no-shell # profiles on MTTCG
```

Evidence/release/architecture gates use the same entry:

```bash
./run.sh test a5-preflight
./run.sh test boot-sequence
./run.sh test a5-closeout
./run.sh test a6-evidence
./run.sh test a6-replay
./run.sh test a6-coverage
./run.sh test a6-multi-instance
./run.sh test a6-conformance
./run.sh test a6-closeout
./run.sh test a7-plugin-abi
./run.sh test a7-ip-package
./run.sh test a7-dynamic-topology
./run.sh test a7-external-boundaries
./run.sh test a7-slot-resources
./run.sh test a7-guest-hotplug
./run.sh test 5a-closeout
./run.sh test cpu-mod-closeout
./run.sh test cli-ux-closeout
./run.sh test sdk-release --version <version> --instance riscv-virt --tag
```

`test sim` uses the instance worktree when present. The rhetsim `linux_boot`
integration test skips when its sibling firmware/kernel artifacts are absent;
use `test boot` for the platform-level boot check. Tests report skips through
`tests/support::skip` into `RHETSIM_SKIP_REPORT`; when `RHETSIM_SKIP_ALLOW`
is set only those comma-separated labels may skip (empty forbids all skips).
CI jobs assert the report with `scripts/check-skip-report.py` so unexpected
skips fail instead of passing silently.

`test arm64-linux` builds or reuses the cached ARM64 Linux `Image`
(`scripts/build-arm64-kernel.sh`) and minimal static-`/init` initramfs
(`scripts/build-arm64-initramfs.sh`) with the pinned cross toolchain, then runs
the `cli-arm_linux_boot` tests through the generic manifest/DTB/ShutdownSink
platform path. The single-hart test checks EL1, MMU/exception handling, Generic
Timer, GICv3, 8250 UART, the `/init` markers and clean poweroff. The two-hart
spin-table SMP test additionally checks DTB CPU nodes and release addresses,
the second GICv3 redistributor, `CPU1: Booted secondary processor`, SGI/IPI
delivery and system-wide alternatives under `stop_machine`, and expects both
CPUs to reach `/init` and power off cleanly. Without assets the integration
tests skip via `support::skip` when allowed; set `RHETSIM_REQUIRE_ARM64=1`
(or a CI allowlist omitting the arm64 labels) to make missing assets a
failure, or override `RHETSIM_ARM64_KERNEL` / `RHETSIM_ARM64_INITRD`.

## CPU-as-unit gates and D3 closeout

`./run.sh test cpu-mod-closeout` is the CPU-as-unit closeout gate. It runs the
static architecture/dependency/CPU-MOD gates (self-test + formal), the three
dynamic fixtures (virtual CPU, manifest-only SoC, same-ISA profile), plugin/IP
metadata checks, CLI golden, `a6-coverage`, the RISC-V ISA/difftest/boot/no-JIT/
SMP/MTTCG matrix, K230 K4, x86 KVM smoke, the A5 compatibility gate and the
representative A2/A3 tests. The report is written to
`workspace/instances/<instance>/logs/cpu-mod-closeout/cpu-mod-closeout.{json,md}`
with an FNV-1a64 digest; closeout evidence is recorded in
[`../memory/d3-closeout.md`](../memory/d3-closeout.md).

`./run.sh test sim` runs the workspace tests and all static gates/self-tests
(control-flow, CPU-MOD invariants, layer/component dependencies and architecture
contracts). In CI, `.github/workflows/build.yml` runs those source gates,
`cli-golden`, and the `cpu-fixtures` job; `.github/workflows/boot-matrix.yml`
runs no-JIT boot, 4/8-hart SMP and 4-hart MTTCG alongside ISA/difftest and
the profile matrix. `mttcg.yml` records the sim skip report and asserts it
against an explicit allowlist; the rhetsim repository's own CI runs ISA and
Spike difftest in a dedicated job with no skips allowed. The full MTTCG matrix
remains in the nightly/manual `mttcg.yml` workflow; K230 K4 stays in the
self-hosted closeout because its SDK/image assets are not part of the hosted CI
cache.

## K230 tests

```bash
./run.sh test k230              # OpenSBI 2 harts, PLIC 223, ttyS0/1, init markers
./run.sh test k230-image        # official image to the Buildroot login
./run.sh test k230-rtos         # Linux on CPU0 + self-built RT-Smart on CPU1
./run.sh test k230-official-rt  # Linux + official big-core RT-Smart from p1
./run.sh test k230-sharefs      # Linux <-> RT-Smart sharefs round trip
./run.sh test k230-probe        # KPU/AI2D register handshake guest probe
./run.sh test k230-console      # dual-console boot checks
./run.sh test k230-media        # media/KPU pipeline boot
./run.sh test k230-ai           # AI2D + KPU end-to-end (add --handshake-only for probe)
./run.sh test k230-perf-device  # functional/performance cross-model checks
./run.sh test k230-k4           # K230 K4 closeout matrix
./run.sh test k230-perf-bench   # K2/K7/K8 pipeline performance reports
```

- The dual-core K230 boot tests (`k230-rtos`, `k230-official-rt`,
  `k230-probe`, `k230-media`, `k230-ai`) default `RHETSIM_ARGS` to include
  `--mttcg`: they run the safe locked-bus MTTCG memory model on all hosts (the
  former direct-DRAM fast mode was removed). Explicit `RHETSIM_ARGS` with
  `--mttcg` is preserved.
- `test k230` boots the instance and checks the OpenSBI banner, the 223-source
  PLIC (208 external sources) with four contexts, `ttyS0`/`ttyS1`, the Linux
  memory map, and the `RHETSIM_INIT_*` markers.
- `test k230-image` extracts the official image bundle and checks the Linux
  5.10.4 boot, SDHCI host, `mmcblk0p3` ext4 mount, `/sbin/init` and the
  `canaan login:` prompt.
- `test k230-rtos` runs the official Linux image on CPU0 and the self-built
  no-V RT-Smart firmware on CPU1, checking both consoles including RT-Smart's
  `msh />` prompt on UART3.
- `test k230-official-rt` uses the unmodified big-core firmware from the
  image's p1 partition (OpenSBI + RT-Smart + MPP, console on UART3); its
  built-in `fastboot_app.elf` demo uses RVV and runs through model loading to
  its input prompt.
- `test k230-sharefs` scripts both consoles: Linux writes
  `/sharefs/linux.txt`, RT-Smart reads it and writes `/sharefs/rt.txt`, and
  Linux reads that file back; `SHAREFS_LINUX_OK`/`SHAREFS_RT_OK` prove both
  directions.
- `test k230-probe` bakes the K3.0 guest probe into the RT-Smart romfs and
  runs `/bin/probe.elf`: it maps KPU/AI2D windows through `/dev/mem`,
  completes the KPU ctrl/status handshake via `/dev/gnne_device` (IRQ 189),
  triggers AI2D via `/dev/ai_2d_device` (IRQ 191), and checks KPU L2/shared
  SRAM windows.
- K230 AI/media/pipeline details live in `docs/memory/k230-*.md`; see
  [`../memory/k230-k4-closeout.md`](../memory/k230-k4-closeout.md) and
  [`../memory/k230-pipeline-steady-state.md`](../memory/k230-pipeline-steady-state.md).

## x86 smoke and CI

`test x86` builds a 64 MiB ext4 rootfs with a static BusyBox and boots the host
kernel bzImage in quick and manifest modes, checking virtio-blk,
virtio-console (hvc0 output and host stdin), virtio-rng (`/dev/hwrng` when the
host module is present) and ACPI poweroff. When `qemu-img` is available the
rootfs is converted to qcow2, booted twice through a COW overlay, and the base
image checksum is verified to stay unchanged. The kernel comes from `/boot` or
is extracted from the installed `linux-image-<release>` package and cached
under `workspace/shared/resources/x86/kernel/`; use `--kernel <bzImage>` to
override it and `--keep` to retain logs under
`workspace/shared/test/x86-smoke`. Without `/dev/kvm` the test skips with exit
code 0.

The x86 KVM smoke is local-only: GitHub-hosted runners do not expose
`/dev/kvm`, so it is not run by GitHub Actions. Run it on a host that can read
and write `/dev/kvm` and has `mke2fs`, `qemu-img`, `dpkg-deb`, a static
BusyBox and the Rust toolchain installed. `RHETSIM_REQUIRE_KVM=1` turns a
missing `/dev/kvm` into a failure instead of a skip, and
`X86_SMOKE_REQUIRE_DRIVER=1` makes missing gcc-12 or kernel headers fatal.
The related KVM integration tests (`cli-x86_kvm`, `cli-monitor` and the x86
component tests) likewise run on local KVM hosts rather than hosted CI.

## JIT, MTTCG and SMP benchmarks

JIT tiering is controlled by `RHETSIM_JIT_HOT` (default 256): a block start is
interpreted until it has been seen that many times, then compiled. Set it to
`1` for compile-on-first. RISC-V JIT V2 (chained TB dispatch, indirect inline
cache and batched cold-interpreter fallback) is the default engine; set
`RHETSIM_JIT_V2=0` to fall back to V1. `RHETSIM_TB_CHAIN=0` disables chain
exits inside V2 for A/B runs. `./run.sh bench --runs N` reports wall time and the per-hart counters
(`compiles`, `compile_ms`, `fast_hits/misses`, `tier_skips`).

`./run.sh bench --compute` boots the instance interactively, waits for the
guest shell and runs a BusyBox awk integer loop (10,000 iterations by default,
`--iterations N` to change it). It reports host wall time per run and the
median, plus the JIT counters; add `--no-jit` to measure the interpreter.
Two-hart scheduling and per-hart JIT caches add run-to-run variance, so compare
medians. For a compute-bound integer benchmark, use `bench --intbench` instead
of the awk loop.

`--mttcg` opts the boot into the free-running MTTCG runtime (one host thread per
hart, a work-driven CLINT clock, WFI parking and CLINT/PLIC/UART/stdin wake
hooks). It is off by default; the sequential loop is unchanged. `--mttcg-mode
safe` selects the locked-bus memory path; the former direct-DRAM fast mode was
removed and passing `fast` is rejected (MTTCG always uses `safe`). `--mttcg-slice N` sets
the scheduling slice (default 1024 instructions). `--mttcg-clock div` (default)
divides each slice's clock contribution by the number of running harts so the
guest timer rate does not grow with N; `--mttcg-clock aggregate` restores the
original shared-IPC clock. `--trace exec|cpu` and single-hart manifests fall
back to the sequential loop.

`./run.sh bench --compute-smp` boots the instance, starts two concurrent BusyBox
awk loops (one per guest hart), waits for both markers and checks both sums;
combine it with `--mttcg` to measure SMP scaling. `BOOT_MATRIX_MTTCG=1` (or
`test boot-matrix --mttcg`) boots every profile on the MTTCG runtime; use
`--no-shell` there because the interactive shell probe is timing-sensitive.
Design, limits and measured numbers are in [`../memory/mttcg.md`](../memory/mttcg.md).
The opt-in `.github/workflows/mttcg.yml` job (workflow_dispatch or nightly) runs
the workspace tests including the atomics, the five-profile MTTCG matrix and a
report-only single/two-loop bench.

`./run.sh test smp` builds the shared `CONFIG_NR_CPUS=64` kernel variant
(`scripts/build-smp-kernel.sh`, cached by fragment content) and boots quick-mode
guests with `-smp N` for each N in `--harts`. `--sockets S` passes
`-smp N,sockets=S` instead, so the generated DTB carries a socket-level
`cpu-map` (S must divide every N); the boot checks are unchanged. It checks the
`smp: Brought up ... N CPUs` line, N `/proc/interrupts` columns, non-decreasing
timer/PLIC counts and INIT_OK. `--check-dtb-guard` also boots an N-CPU manifest
against the 2-CPU instance DTB and expects the CPU-count guard to reject it.
The variant does not change the 2-hart instance kernel, reference DTBs or
`./run.sh build`.

`./run.sh bench --intbench --harts 1,2,4,8 --runs 5 --iterations 200000
[--mttcg]` runs the freestanding integer benchmark (`tools/bench/`) one pinned
worker per hart. It boots quick mode directly (not `run.sh start`, which always
passes a manifest), stages `/bench/bench` in an appended cpio, checks the guest
selftest against `tools/bench/selftest.expected`, runs one unrecorded warmup
round, and reports job-wall and timed-loop medians, aggregate/per-hart
throughput and `scale_vs_1`/`loop_scale`. Job wall (command send to all DONE)
includes one process start per worker; the guest serializes exec/mmap for
concurrent starts, so the 8-hart wall is startup-heavy. The timed-loop window
(last BEGIN to last DONE) excludes startup but can look superlinear because
starts are staggered; use it as a diagnostic. The guest `guest_ns` uses the
shared virtual clock and is also diagnostic only. `--no-pin` skips the BusyBox
`taskset` pinning.

## ISA compliance, difftest and boot matrix

`test isa` fetches the pinned `riscv-tests` repository into
`workspace/shared/isa-tests/<ref>/`, builds the `rv64*-p-*` tests with the Linux
RISC-V cross toolchain, and runs each test through both the JIT and the
interpreter. It exports `RHETSIM_SKIP_ALLOW=""` so a missing asset or env
wiring fails instead of skipping. `test difftest` enforces the same no-skip
rule. Covered groups are `rv64ui/uc/um/ua/uf/ud`,
`rv64uzba/zbb/zbc/zbs`, `rv64ssvnapot`, `rv64si` and `rv64mi`, and all pass
under both engines. `KNOWN_FP_GAPS` in
`tests/components/cpu-riscv/isa_compliance.rs` is an empty escape hatch for
future documented gaps; a listed test that starts passing fails the run so the
list cannot go stale.

`test difftest` builds a pinned Spike into `workspace/shared/spike/<ref>/`
(commit logging is built in), reuses the p-test ELFs from `test isa`, and
replays each test in the interpreter one instruction at a time. For every
retired instruction it compares privilege level, PC, raw instruction,
integer/FP register writes and `fflags`/`frm`/`fcsr` writes against Spike's
`--log-commits` output; trapping instructions are absent from Spike's log and
are consumed separately. 167 of the 171 p-tests match instruction by
instruction. Four documented skips cover implementation-defined differences:
Spike lacks Sdtrig triggers, stores the instruction word in `mtval` for illegal
instructions, honours writes that clear bits in `misa`, and its `time` CSR does
not advance in the default configuration.

`test boot-matrix` boots every CPU profile (`custom`, `u74`, `c908`) with the
reference machine/DTB from the simulator source tree and
checks each run for:

- the `Linux version` and `RHETSIM_INIT_*` markers,
- two-CPU `/proc/interrupts` snapshots whose PLIC and local-interrupt counts are
  non-zero and do not go backwards,
- a signature (`Linux version` + `RHETSIM_*` lines) matching
  `env/configs/golden/boot/<profile>.txt`,
- an interactive shell (`RHETSIM_SHELL_OK` and the `/proc/cpuinfo` ISA line).

New reference profiles resolve to machine directories in the instance
worktree: `embedded/riscv-virt`, `embedded/visionfive2` (u74) and
`embedded/c908`, each with its SoC files under `soc/`. The `custom` profile always runs the instance's own manifest with
the reference `riscv-virt` SoC DTB, independent of the profile the instance
selected. Pass `--profiles "custom u74"` to narrow the matrix, `--no-shell` to
skip the interactive check, and `--update-golden` to refresh signatures after an
intentional boot change. CI runs the full matrix plus the no-JIT, 4/8-hart SMP
and 4-hart MTTCG steps nightly and on pull requests that touch the platform
scripts or lock file (`.github/workflows/boot-matrix.yml`); a simulator push can
trigger it through a `repository_dispatch` of type `rhetsim-dev`.

`bench` runs the boot to `RHETSIM_INIT_OK` with `RHETSIM_JIT_STATS=1`, printing
per-run wall time, guest steps, steps/s and the hart-0 JIT counters. Use
`--no-jit` for an interpreter A/B baseline.
