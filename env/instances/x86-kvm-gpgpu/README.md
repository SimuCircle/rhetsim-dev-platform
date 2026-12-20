# x86-kvm-gpgpu

Machine layer definition for the GPGPU project.

The layered host machine definition is `machine.toml` (`name = "x86-kvm-gpgpu"`),
a composition-only glue layer over embedded simulator instances:

```toml
arch = "x86_64"
board = "x86-kvm"      # embedded CPU platform host board (platforms/cpu/server/x86-kvm)
devices = ["hetero"]   # embedded GPGPU device project (platforms/device/gpgpu/hetero)
```

`x86-kvm` provides the host units (`cpu0`, `kvm-service0`, `pci0`, `com1`,
etc.); `hetero` provides the `rhetsim-gpgpu-hetero` device. The machine is not
yet wired to an instance build or scenario; add the runnable instance
definition here when that integration lands.
