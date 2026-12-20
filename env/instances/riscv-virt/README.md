# riscv-virt

Default RISC-V `riscv-virt` instance: custom QEMU-virt platform topology with
two harts, the `virt` CPU profile (complete standard ISA including F/D), a
Linux kernel built with `CONFIG_FPU=y` and networking/PCIe/virtio drivers, and
the prebuilt BusyBox initramfs.

By default `./run.sh start riscv-virt` boots the built platform kernel and
initramfs. The same instance also carries the Ubuntu 22.04 lp64d distribution
boot configuration in `[distro]`; select it with `--distro`:

```bash
./run.sh create riscv-virt
./run.sh build riscv-virt
./run.sh start riscv-virt                              # platform kernel + initramfs
./run.sh start riscv-virt --distro --steps 4000000000  # Ubuntu disk image
./run.sh test boot riscv-virt                          # platform boot markers
```

The distribution kernel needs a larger step budget than the CLI default
(100M); the command above uses 4B steps and reaches the root shell in under two
minutes. `./run.sh update riscv-virt` applies instance configuration changes;
rebuild when build inputs or `fdt_addr` change.

## Platform topology

`platform.toml` is the instance's custom platform: two `rv-core` harts,
CLINT/PLIC, UART, SiFive test finisher and the NPU at `0x10001000`. The build
copies the reference `platforms/cpu/embedded/riscv-virt/soc/riscv-virt.dtb`
DTB to `bin/riscv-virt.dtb`. The DTB advertises the complete `virt` CPU ISA
(`rv64imafdc_...`) so lp64d userlands can run.

## Distribution boot

`--distro` reads `[distro]` from `instance.toml`:

```toml
[run]
boot = "platform"   # use --distro or RHETSIM_BOOT=distro to select [distro]

[distro]
image = "/home/leo/leo/file/img/ubuntu-22.04-server-cloudimg-riscv64.img"
kernel = "/home/leo/leo/file/img/ubuntu2204-boot/vmlinuz"
memory = "2G"
fdt_addr = "0x90000000"
append = "console=ttyS0 earlycon=sbi root=/dev/vda1 rw rootwait init=/bin/bash"
transport = "mmio"
```

`[distro]` paths are host-local and not build inputs. `build` also builds an
OpenSBI variant with `FW_JUMP_FDT_ADDR=fdt_addr` and installs it as
`bin/fw_jump.distro.bin`; the default OpenSBI FDT relocation (`0x82200000`)
overlaps a large distribution kernel. `start --distro` adds `--memory`, the
disk flag selected by `transport` (`--virtio-blk` for `mmio`,
`--pci-virtio-blk` for `pci`), `--dtb-addr` and `--append` unless the
corresponding simulator flag or `RHETSIM_*` override is given.

Ubuntu cloud images ship `/boot/vmlinuz-*` on their boot partition (`VIRTIO_PCI`,
`VIRTIO_BLK` and `EXT4` are built in, so `/dev/vda1` can be mounted without an
initrd):

```bash
debugfs -R 'dump /boot/vmlinuz-6.8.0-146-generic /tmp/vmlinuz' boot-partition.img
```

For a cloud-init/systemd boot, remove `init=/bin/bash` from `append` and set
`initrd` for a distribution initrd (cloud images also need a NoCloud seed disk
for login credentials). For a batch boot use `--batch --steps 4000000000`.
Raw images are written in place; qcow2 images stay read-only and guest writes
go to a per-instance `workspace/instances/riscv-virt/images/<image>.cow`
overlay created next to a symlink to the base image.

## Networking

`[net]` defaults to virtio-mmio with the slirp user backend (`10.0.2.15/24`,
gateway `10.0.2.2`, DNS proxy `10.0.2.3`). Explicit `--virtio-net` /
`--net-backend` flags on `start` override the configured NIC; the configured
NIC MAC is `52:54:00:12:34:57`. The platform kernel includes the PCIe and
virtio-pci drivers, but the RISC-V virtio-pci host path is not currently wired
to a `VirtioPciHost`, so use the virtio-mmio transport for guest disks/NICs.

Guest setup with the BusyBox initramfs:

```bash
~ # ip link set eth0 up
~ # ip addr add 10.0.2.15/24 dev eth0
~ # busybox ping -c 1 10.0.2.2
```

## Poweroff and reboot

The reference DTB describes the QEMU-virt SiFive test finisher at `0x100000`
with its `syscon-poweroff`/`syscon-reboot` consumers. OpenSBI registers it as
its system reset device, so Linux uses SBI SRST for `poweroff` and `reboot`.
`[run] max_reboots = "3"` allows up to three guest-requested reboots; each one
rebuilds the machine while the UART console continues.

With the platform BusyBox initramfs PID 1 is a plain shell, so force the
syscall (`poweroff -f`, `reboot -f`). With systemd as PID 1 the plain commands
work.
