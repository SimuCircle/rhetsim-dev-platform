# ARM64 Linux guest assets

Minimal source for the ARM64 Linux boot acceptance tests (single-hart and
spin-table two-hart SMP):

- `init.c` — freestanding static `/init`. It prints
  `RHETSIM_ARM64_INIT_BEGIN` / `RHETSIM_ARM64_INIT_OK` on stdout and requests
  `LINUX_REBOOT_CMD_POWER_OFF`, which reaches the generated DTB
  `syscon-poweroff` node and the platform `ShutdownSink`.
- `initramfs.spec` — `gen_init_cpio` input for the tiny initramfs.

No binaries are committed. Build the cached artifacts with:

```bash
scripts/build-arm64-kernel.sh
scripts/build-arm64-initramfs.sh
```

Both scripts fetch/extract the pinned cross toolchain into
`workspace/shared/toolchain/` on first use and print the cached artifact path
on stdout. The Linux kernel build uses
`env/configs/linux/arm64-virt.config`; toolchain package pins live in
`env/configs/toolchain/arm64-cross.pins`.

Run the generic-platform CLI boot test with:

```bash
./run.sh test arm64-linux
```

Set `RHETSIM_ARM64_KERNEL` / `RHETSIM_ARM64_INITRD` to override the cached
artifacts, or `RHETSIM_REQUIRE_ARM64=1` to turn missing assets into a failure
instead of a skip.
