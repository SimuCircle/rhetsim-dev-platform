# x86-kvm-gpgpu

Full-system x86 KVM host with the heterogeneous GPGPU device. The definition
lives here; `./run.sh create x86-kvm-gpgpu` materializes the instance under
`workspace/instances/x86-kvm-gpgpu/`, where all build artifacts, run logs and
session state live.

The layered host machine definition is `machine.toml` (`name = "x86-kvm-gpgpu"`),
a composition-only glue layer over embedded simulator instances:

```toml
arch = "x86_64"
board = "x86-kvm"      # embedded CPU platform host board (platforms/cpu/server/x86-kvm)
devices = ["hetero"]   # embedded GPGPU device project (platforms/device/gpgpu/hetero)
```

`x86-kvm` provides the host units (`cpu0`, `kvm-service0`, `pci0`, `com1`,
etc.); `hetero` provides the `rhetsim-gpgpu-hetero` device. Build stages
`machine.toml` as `bin/machine.toml`; scenario manifests and the generated
distro run manifest are layered overlays that extend it and add only
scenario-specific virtio devices and boot fields.

The GPGPU is currently a host-side functional/analytical device model without
a PCIe function or guest driver; the x86 guest boots normally while `gpgpu0`
is realized in the root domain.

```bash
./run.sh create x86-kvm-gpgpu
./run.sh build  x86-kvm-gpgpu
./run.sh start  x86-kvm-gpgpu                     # built platform boot scenario
./run.sh start  x86-kvm-gpgpu --platform --scenario boot --batch
./run.sh start  x86-kvm-gpgpu --platform --scenario shell
./run.sh start  x86-kvm-gpgpu --distro            # AlmaLinux + OVMF
```

The distro image, OVMF firmware and kernel/initrd paths are host-local runtime
inputs declared in `instance.toml`; after editing them run
`./run.sh update x86-kvm-gpgpu`.
