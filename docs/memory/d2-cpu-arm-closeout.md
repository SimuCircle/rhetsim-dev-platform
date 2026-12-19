---
name: d2-cpu-arm-closeout
description: D2 收口（2026-12-19）：cpu-arm 补齐到契约等价并走通通用 boot；D2-1..D2-6 验收矩阵、ARM64 1/2-hart Linux 与 CPU-MOD closeout digest
metadata:
  type: project
---

# D2 收口：cpu-arm 契约等价与通用 boot（2026-12-19）

**范围：** 按 `cpu-as-unit-refactor-plan.md` §7.4/§7.5 的 P2 验收口径，
cpu-arm 完成组件化、AArch64 ISA/MMU/异常/定时器/GICv3 基线、FP/NEON/LSE/
DebugBackend/快照、通用 manifest/DTB/boot 路径、ARM64 Linux 1-hart 与
2-hart spin-table SMP 启动，并与平台静态门禁/既有 RISC-V/x86/hetero 回归
一起通过 CPU-MOD closeout。

## 提交序列（rhetsim，分支 `cpu-component-closeout` / `dev`）

| 步骤 | Commit | 内容 |
|---|---|---|
| D2-1 | `c10f889f` | 拆分 cpu-arm 组件模块并完成契约等价 |
| D2-2 | `44963554` | AArch64 ISA 基线、异常/MMU、Generic Timer |
| D2-3 | `d3056b1f` | BootProtocol、SystemDescriber 与通用平台 boot |
| D2-4 | `e4b87135` | 用户态 FP/NEON/LSE、DebugBackend 与快照 |
| D2-5 | `4bd0a7ed` | ARM64 Linux Image + initramfs 启动到 `/init` |
| D2-6 | `590c941d` | 2-hart spin-table Linux SMP（GICv3 SGI/IPI + 跨 hart LL/SC 原子性） |

该批次已 pin 到 dev-platform：`env/versions.toml` 的 rhetsim ref 为
`590c941da722889b3af51dda9602adb058edcaf1`，本地 `dev` 与 pin 一致。

## P2 验收矩阵

| 验收项 | 落地/证据 |
|---|---|
| AArch64 EL0/EL1 基线、Stage-1 MMU、异常/向量、DAIF/中断进入 | `tests/unit/rhetsim-cpu-arm/isa/tests.rs`、`exception/tests.rs`、`mmu/tests.rs`、`cpu/tests.rs` |
| 系统寄存器/ID/Generic Timer/GICv3 CPU 接口 | `tests/unit/rhetsim-cpu-arm/isa/tests.rs`（timer/sysreg）、`tests/runtime/arm_gicv3_irq.rs`（SPI + timer PPI）、`tests/runtime/arm_soc.rs` |
| FP/NEON/LSE、cache maintenance、解释器/JIT 差分 | `tests/unit/rhetsim-cpu-arm/fp_lse/tests.rs`、`frontend/decode/tests.rs`、`frontend/jit/tests.rs`、`tests/components/cpu-arm/arm_boot.rs` |
| DebugBackend、Unit snapshot、profile/config 契约 | `tests/unit/rhetsim-cpu-arm/contracts/tests.rs`、`config/tests.rs`、`profile/tests.rs`、`tests/components/cpu-arm/conformance.rs` |
| 通用 manifest/DTB/boot/realize/run 路径（无平台 ARM 特判） | `tests/cli/arm_boot.rs`（裸机、ARM64 Image+initrd、initramfs、SMP、FP/NEON/LSE）、`scripts/check-arch-contracts.py`（ARCH-001..006/FOUND-001）、`check_cpu_mod_invariants.py` |
| ARM64 Linux 1-hart 到 `/init` + ShutdownSink poweroff | `tests/cli/arm_linux_boot.rs::arm64_linux_boots_to_init_and_powers_off` |
| ARM64 Linux 2-hart spin-table SMP：`CPU1: Booted secondary processor`、`smp: Brought up 1 node, 2 CPUs`、second GICR、SGI/IPI、`stop_machine`、clean poweroff | `tests/cli/arm_linux_boot.rs::arm64_linux_smp_boots_two_harts_to_init_and_powers_off` |
| 旧路径清理：`rhetsim-arm-intc-api` 移除、`rhetsim-dtb` aarch64 占位移除、平台不出现 ARM 类型/kind 分支 | `check-arch-contracts.py`、`check_cpu_mod_invariants.py`、`tests/unit/rhetsim-cpu-arm/profile/tests.rs` |
| 既有 ARM/hetero 回归（`arm_soc`、`arm_gicv3_irq`、hetero ARM 适配测试） | closeout `workspace_tests` + `tests/runtime/` 集成测试全绿 |
| RISC-V/x86/K230/hetero/A5 回归与静态门禁 | `./run.sh test cpu-mod-closeout` 全步骤 passed |

## CPU-MOD closeout 证据

执行：

```bash
HETERO_CC=<gcc-12-compatible> ./run.sh test cpu-mod-closeout
```

- 报告：`workspace/instances/riscv-virt/logs/cpu-mod-closeout/cpu-mod-closeout.{md,json}`
- 结果：**passed**，digest `fnv1a64:1a12010f317a207d`
- rhetsim：`590c941da722889b3af51dda9602adb058edcaf1`（tree clean）
- platform：`b14d9e1d87ed4c210146a9aa9e83cc0d239b3306`（本轮运行时有 2 个
  未提交的门禁/测试脚本修复，见下）
- 21 个步骤全部 passed：`status_check`、`verify_lock`、`source_pin`、
  `fmt`、`clippy`、`invariants`、`architecture_self_test`、
  `architecture_contracts`、`workspace_tests`（348 targets / 1713 passed /
  0 failed，含 ARM64 Linux 1-hart、2-hart 测试）、`dependency_rule`、
  `dependency_rule_self_test`、`host_backend_contract`、`profile_contract`、
  `riscv_tcg_contract`、`arm_tcg_contract`、`cpu_conformance`、
  `build_riscv`、`boot`、`boot_matrix`、`x86_smoke`、`a5_compat`
- 6 项 5B exit criteria 全部 passed：`host_backend_seam`、
  `profile_generalization`、`cpu_ck`、`boot_dtb_dispatch`、
  `compatibility`、`code_quality`。

### 收口过程中修复的平台脚本

1. `scripts/lib/check_cpu_mod_invariants.py`
   - D2 拆分后 profile 模块位于 `src/isa/profile.rs`，组件 class 注册位于
     `src/system/class.rs`；旧脚本仍检查 `src/profile.rs` 和 `lib.rs` 的
     `.profiles(`，导致 `invariants` 误报。
   - 已更新路径与 ARM profile 必需符号检查，并验证通过。
2. `scripts/tests/power-control.sh`
   - 当前 active-child 重新上电/复位时日志输出
     `active child 'dpu0' boot context reloaded`，而不是再次打印
     `active child 'dpu0' entry`；旧断言期望 3 次 `entry`。
   - 已改为断言 1 次初始 `entry` + 2 次 `reload`（mcu 1 次 entry、0 次
     reload），单独运行 `power-control` 通过。
3. 环境前置（非仓库改动）
   - 本机 host kernel 6.8 模块头文件需要 gcc-12 兼容编译器
     （`-ftrivial-auto-var-init=zero`）；使用 `HETERO_CC` 指向过滤该
     参数的 gcc 包装后，hetero driver 构建成功，`x86_smoke` 通过。
   - 本地 `workspace/instances/x86-kvm-dpu` 为旧工作区（仍只有
     `rhetsim-cli` 符号链接）；刷新实例二进制后 `dc1_preflight` 通过。

## 已知限制与后续

- ARM Linux 测试使用 `--no-jit`（解释器路径）；JIT 覆盖按当前支持的
  subset 做差分测试，不是完整 Linux JIT 启动。
- ARM 侧首版只验证到 2-hart；更多 CPU、PSCI/EL2、ACPI/OVMF 启动属于后续
  计划（见 `m6g-metal-arm64-ovmf-plan.md`）。
- D3（门禁/动态夹具/回归矩阵固化）尚需按 `cpu-as-unit-refactor-plan.md`
  §8 核对/补齐（例如 manifest-only SoC、同 ISA 新 profile 端到端测试、
  CI closeout/golden 接线）；D4（锁策略/文档/CLI/模型语义/源码卫生）
  尚未开始。
- 本轮平台脚本修改与本文档尚未提交；提交后重新运行 closeout 会得到新的
  platform commit/digest。

## 相关

`cpu-as-unit-refactor-plan.md`、`post-review-work-plan-2026-12-18b.md`、
`mttcg.md`、`x86-kvm.md`、`m6g-metal-arm64-ovmf-plan.md`。
