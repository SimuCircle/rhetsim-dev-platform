# x86-kvm-gpgpu

Machine layer definition for the GPGPU project.

The device project's board and SoC layers live in the simulator repository:

```text
rhetsim:platforms/device/gpgpu/hetero/
├── board.toml
└── soc/hetero.toml
```

This dev-platform directory owns the host machine layer (`machine.toml`,
`name = "x86-kvm-gpgpu"`) and its `[boot]` description; it references the
`hetero` board from the simulator source tree. The machine is not yet wired to
an instance build or scenario; add the runnable instance definition here when
that integration lands.
