---
name: d3-closeout
description: D3 收口（2026-12-19）：CPU-as-unit P3 静态架构门禁无豁免、Fixture A/B/C 动态验收、sim/closeout/CI 回归矩阵与 D3 closeout digest
metadata:
  type: project
---

# D3 收口：门禁、动态夹具与回归固化（2026-12-19）

**范围：** 按 `cpu-as-unit-refactor-plan.md` §8 的 P3 完成标准，收口静态
架构耦合门禁（无 baseline 豁免）、动态验收夹具（虚拟 CPU、manifest-only
SoC、同 ISA 新 profile 与插件/IP 元数据）、RISC-V/x86/K230/hetero/A2/A3/CLI
回归接线与 CI 矩阵，并在 `docs/status/` 记录收尾状态。

## 提交序列

| 批次 | 仓库 | Commit | 内容 |
|---|---|---|---|
| D3-1 | rhetsim | `6b1789d5` | 静态架构门禁补漏、删除 ratchet baseline、layer/CPU-MOD 自测 |
| D3-1 | dev-platform | `105bbef` | `check_cpu_mod_invariants.py --self-test` 与 P3 口径对齐 |
| D3-2 | rhetsim | `2d3cdf1e` | 组件语义 profile 表驱动 validation/SystemDescriber、Fixture A/B/C 与插件/IP 元数据 |
| pin | dev-platform | `e43cdda` | `env/versions.toml` pin rhetsim `2d3cdf1e` |
| D3-3 | rhetsim | `4731e935` | 修复 K230 双核 DTB overlay、PLIC 共享 source、stimecmp 唤醒与 fast 模式接线 |
| D3-3 | dev-platform | `c80fdce` | closeout/CI/K230 fast 接线、D3 文档与状态更新 |
| pin | dev-platform | `1b270b4` | `env/versions.toml` pin rhetsim `4731e935` 并更新 status 快照 |

rhetsim 本地 `dev` 与任务分支 `cpu-component-closeout` 已推进至 D3-3
修复 `4731e935`；dev-platform pin 已同步至 `4731e935`。

## 静态门禁与动态夹具

- **静态架构门禁**：`check-arch-contracts.py` 覆盖 `ARCH-001..006`、
  `FOUND-001/002`；`ARCH-003/FOUND-002` 补齐 `rhetsim-arm-intc-api`，
  `ARCH-006` 禁止平台侧 `ArmCpuType/ArmProfileFamily`；ratchet baseline
  文件与参数已删除，无豁免通过。
- **依赖门禁**：`check-layer-deps.sh --self-test` 补齐
  `foundation -> components` 负例；`check-component-deps.sh --self-test`
  保留架构专属依赖负例。`rhetsim-accel-gpgpu -> rhetsim-riscv-isa` 作为
  明确批准的架构相关加速器例外记录（GPGPU SIMT 引擎共享 RV64 解码器，
  不依赖 CPU 组件）。
- **CPU-MOD 门禁**：`check_cpu_mod_invariants.py --self-test` 覆盖干净夹具
  与 backend seam、构造器、架构类型、profile API、boot attach、execute
  类型逃逸、控制端点及缺失 fixture 负例。
- **Fixture A（虚拟 CPU）**：`runtime-cpu_as_unit` 验证 catalog 注入、
   通用流水线、缺服务/资产负例；新增
  `unsupported_description_format_is_rejected_by_catalog_and_conformance`
  验证 catalog/conformance 拒绝不支持的系统描述格式。
- **Fixture B（manifest-only SoC）**：`cli-arm_boot` 新增
  `arm_manifest_only_soc_validates_dry_runs_and_boots`，只用现有 production
  组件走 `validate`、`run --dry-run`、realize 与裸机 UART + poweroff。
- **Fixture C（同 ISA 新 profile）**：RISC-V/ARM CPU 组件新增组件自有语义
  profile 表（`RiscvCpuProfile/RiscvProfileTable`、
  `ArmCpuProfile/ArmProfileTable`），同时驱动 class profile 描述符、
  `validate_config`、`SystemDescriber` 与 unit factory；新增
  `runtime-cpu_profiles` 在测试 catalog 注册合成 `rhetsim-rv64-test`，
  验证 DTB `riscv,isa` 使用新属性并启动同一最小固件。
- **插件/IP 元数据**：`plugin-abi`、`cli-plugin`、`ip-package` 断言 roles/
  caps/profiles 跨边界保留；`ComponentClass`/conformance 校验 behavior
  格式与 roles 一致性；`docs/architecture/component-kit-abi.md` 明确
  ABI v1 不携带 `ComponentBehavior`/`boot.requirements`。

## K230 回归修复与测试接线

D3-3 跑 K4 时暴露并修复了 P0/P1 重构后的 K230 双核回归：

- **DTB overlay**：既有板级节点只补充缺失属性，不覆盖已有 phandle 引用属性
  （除非引用目标指向本次新建/重定位节点）；`patch_root_dtb` 依据板级 DTB
  的 CPU 节点数限制 CPU describer，避免向官方单核 Linux DTB 注入 CPU1 和
  双核 PLIC `interrupts-extended`。此前 Linux 按双 context 初始化并清掉
  RT-Smart 的 PLIC context 3 enable，导致 mailbox/IPCM 中断无法送达 CPU1、
  Linux 陷入 source 109 中断风暴。回归测试：
  `overlay_preserves_existing_phandle_properties`、
  `overlay_keeps_board_cpu_topology_and_existing_plic_irqs`、
  `overlay_keeps_k230_board_tree_and_relocates_finisher_phandle`。
- **PLIC**：K230 `auto_complete_claims` 模式不再使用 `smp_claim` owner 锁定
  共享 source（group0/source 109 由两核共享）；回归测试
  `test_auto_complete_claim_ignores_smp_owner`。
- **Free-running/MTTCG**：唤醒截止时间补充 CLINT `stimecmp` supervisor timer
  线；boot asset loader 将无路径的 initrd 地址当作可忽略 hint（SD-rootfs
  启动可省略 initrd）。
- **K230 测试接线**：双核 K230 回归脚本默认追加 `--mttcg`（x86-64 走 fast
  内存模型，其余架构回退 safe）；fast 模式现在允许配合 `--aux-uart-log` /
  `--aux-uart-input`。`k230-official-rt` 在 fast 引擎下全部标记与 census 在
  ~4e9 steps 内到达，默认预算调整为 6e9 steps 保留余量。

## Closeout evidence

执行：

```bash
PKG_CONFIG_PATH=<libslirp> HETERO_CC=<gcc-12-compatible> \
  ./run.sh test cpu-mod-closeout riscv-virt \
  --source-ref 4731e935079b87d4e6f96b7eff855351d24096d3
```

- 报告：`workspace/instances/riscv-virt/logs/cpu-mod-closeout/cpu-mod-closeout.{md,json}`
- 结果：**passed**，digest `fnv1a64:6344fec586fc3ff0`
- rhetsim：`4731e935079b87d4e6f96b7eff855351d24096d3`（tree clean）
- platform：`1b270b4ebf5b6d6a5e27729bf7187eab27569c74`
  （`platform_dirty=0`，pin、source 与 `env/versions.toml` 一致）
- 41 个步骤全部 passed：静态门禁与 CPU-MOD/5A/layer/component/arch
  合同（含各自 self-test）、`status_check`、`verify_lock`、`source_pin`、
  `fmt`、`clippy`、`a6_coverage`、`workspace_tests`（123s）、4 组动态夹具、
  host backend/profile/TCG/conformance 合同、`build_riscv`（79s）、
  `build_k230`、`cli_golden`、`isa_compliance`、`spike_difftest`、`boot`、
  `boot_no_jit`、`boot_matrix`、`smp_4_8_hart`、`smp_mttcg_fast`、
  `a2_cross_model`、`a3_qos`、`x86_smoke`（145s）、`a5_compat`（582s）、
  `k230_k4`（1807s）。
- 9 项 exit criteria 全部 passed：`boot_dtb_dispatch`、`code_quality`、
  `compatibility`、`cpu_ck`、`dynamic_fixtures`、`host_backend_seam`、
  `profile_generalization`、`regression_matrix`、`static_arch_gates`。
- K230 K4 报告：
  `workspace/instances/canmv-k230/logs/k230-k4/k230-k4.{md,json}`；
  result **passed**，digest `fnv1a64:5b96c5735415933f`，14/14 步骤
  passed；RVV census 匹配冻结基线：AI 21 HIT / 0 TRAP
  `04aec37ce0ea9c0febb6c5f493952c6f7bcc69adb5b0f92d3ceb2911ff81ae38`，
  official RT-Smart 17 HIT / 0 TRAP
  `989392f3c0915d28535cb031b7abae8aa229d4f463a2be17314f18d06d135a70`。

## CI 与回归矩阵边界

- `.github/workflows/build.yml`
  - `source-gates`：控制流不变量、架构合同门禁、layer/component 依赖门禁
    与 CPU-MOD invariants 的 self-test + 正式检查。
  - `cli-golden`：CLI-UX P0 golden。
  - `cpu-fixtures`：运行 `runtime-cpu_as_unit`、`runtime-cpu_profiles`、
    `cli-arm_boot`、`plugin-abi`、`cli-plugin`、`ip-package`。
- `.github/workflows/boot-matrix.yml`（push main / 相关 PR / nightly）：
  已有 `isa`、`difftest`、boot-matrix；新增无 JIT Linux boot、4/8-hart SMP、
  4-hart MTTCG-fast smoke。完整 MTTCG 矩阵仍在 `mttcg.yml` nightly/手动作业。
- `.github/workflows/x86-smoke.yml`（self-hosted KVM runner）：x86 KVM smoke
  + hetero 驱动/启动（`X86_SMOKE_REQUIRE_DRIVER=1`）；`hetero-uapi.yml`
  改为按 `env/versions.toml` pin 获取 UAPI。
- **K230 K4**：依赖 K230 SDK/镜像与长时启动，保留在 closeout/self-hosted
  门禁（`scripts/tests/k230-k4.sh` 优先使用调用方 `RHETSIM_SRC`）；hosted
  CI 不承载 2.6G SDK/镜像缓存。
- **A2/A3**：closeout 纳入代表性 `cli-cross_model`（A2 cross-model）和
  `runtime-qos_runtime`（A3 QoS boundary DMA），同时保留既有
  `a2-closeout.sh`/`a3-closeout.sh` 完整门禁。

## 限制与后续

- 动态夹具与语义 profile 表只延长 `RiscvCpuProfile.execution` 指向的现有
  ISA 执行基线；新增不同扩展组合仍需实现对应执行语义，不是只加字符串。
- K230 K4 与完整 A2/A3/A6/A7 closeout 仍是独立重门禁；D3 closeout 通过
  代表性子集和既有 `a5_compat` 覆盖兼容路径。
- D4（锁策略、文档/CLI 漂移、模型语义与源码卫生）已完成，证据见
  [`d4-closeout.md`](d4-closeout.md)。

## 相关

`cpu-as-unit-refactor-plan.md`、`d2-cpu-arm-closeout.md`、`d4-closeout.md`、
`post-review-work-plan-2026-12-18b.md`、`docs/status/coverage.md`。
