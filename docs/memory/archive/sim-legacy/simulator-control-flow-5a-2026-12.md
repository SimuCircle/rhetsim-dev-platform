# 控制流现状与 5A 迁移记录（2026-12，归档快照）

> 来源：模拟器仓库 `rhetsim:docs/` 清理前的历史内容（基线 commit `a95b6c9`）。当前设计/规范以对应文档和 dev-platform `docs/status/roadmap.md` 为准。
> 原文：`rhetsim:docs/design/simulator-control-flow.md` §2、§6、§7 及迁移状态说明。

## 2. 现状问题

当前公共流程里存在三处具体 machine 逻辑，以及三套执行路径：

| 位置 | 现状 | 问题 |
|---|---|---|
| `quick.rs::try_run` | `if config.machine == "x86-kvm" { return x86::run(...) }` | 公共 quick 流程里出现具体 machine |
| `QuickConfig::machine_name` | `match machine { "virt"…, "k230"…, "x86-kvm"… }` | 新增 machine 要改 CLI |
| `QuickConfig::cpu_profile` | 同一 `match` 决定默认 CPU | machine 和 CPU 策略写死在 CLI |
| `quick.rs` RISC-V 路径 | 合成 manifest → `boot_plan` → `boot_riscv_linux` | 正确方向，但只覆盖 RISC-V |
| `x86.rs` quick 路径 | 直接 `KvmCpu::new_*` → run | 绕过 Manifest/Realizer/ComponentClass |
| manifest 模式 x86 | `rhetsim-cpu-x86` ComponentClass | 与 quick x86 是两套构造 |
| `main.rs` | 同时做模式分发、machine 选择、manifest 加载和运行 | “命令”和“machine”混在一起 |

结果：`quick`、manifest、x86 quick 是三套动作；同一个 x86 单元有两套构造方式。

## 6. 5A 迁移批次与验收

5A 是 `docs/architecture/layering.md` 迁移 Phase 5 的控制面部分，拆成三个批次；
下面的 Step 4 是 A3 欠账，不阻塞 5A closeout。

### 5A.1 — Request / Provider 骨架（完成，`5201b6b`）

- 引入 `Request`、`ManifestSource`、`Overrides`、`MachineProvider`。
- 把 `machine_name` / `cpu_profile` 的 match 移入 Provider。
- quick RISC-V 行为不变；manifest 模式行为不变。
- 只做接线，不改执行路径。

### 5A.2 — x86 quick 走同一 execute（完成，`12a0124`、`b0586dd`）

- `x86-kvm` 变成 MachineProvider，产出带 `rhetsim-cpu-x86` unit 的 Manifest。
- quick 的 flat payload / bzImage 启动资产映射为 domain boot；`riscv_soc_*`
  / inner OS 参数归 DPU endpoint 组件（见 `docs/design/x86-kvm.md`）。
- 删除 `quick::try_run` 里的 `if machine == "x86-kvm"` 和 `x86.rs` 的直接
  KVM 执行路径；KVM 作为 HostDriven 后端由 execute 选择。
- 验收：quick x86 与 manifest x86 使用同一个 ComponentClass 构造和同一个
  运行入口；现有 x86 测试保持通过。

**状态（2026-12-14）：** provider 与 manifest 路由已落（`12a0124`、
`b0586dd`），`x86.rs` 已移除；entry 的 `MachineKind` 分支已在 5A.3
移除（`33e9cb4`）。

### 5A.3 — main/execute 收敛（完成，`33e9cb4`、`ec4b345`）

- `main.rs` 只做 argv → Request 和 Inspect/execute 分发。
- `boot/root.rs` 收敛为 runner；machine 装配和循环拆分为
  `boot/root/{config,machine,run,mod}.rs`（`ec4b345`）。
- `Inspect`（print/list/flatten/schema）与运行共享同一个 Manifest 来源。
- RISC-V quick 也走 `provider.build`；删除 entry 的 `build_manifest`；
  `MachineKind` 路由从 entry 移除。
- 验收：quick、x86 quick、manifest 三种来源都经过
  `rhetsim_control::execute`；`Scheduler` 只在 control 中创建。

### Step 4 — 组件化收尾（A3 欠账，非 5A 阻塞项；完成，`512a091`）

- 删除 `composition/catalog.rs` 的 `create_unit` 大 `match`（`512a091`）。
- CLINT/PLIC/UART/DRAM/i2c/K230 媒体等迁成 ComponentClass。
- `execute` 完全由 catalog 驱动。

### 5A closeout — 门禁与验收（`scripts/tests/5a-closeout.sh`）

- 把第 5 节的不变量加入 CI/closeout（machine 名字、`create_unit`、
  entry 内 `build_manifest` / `MachineKind` 分支的 grep 检查）。
- `provider.build` 是 quick manifest 的唯一来源；quick 与
  `platforms/reference` 的拓扑等价测试通过。
- RISC-V quick / x86 quick / manifest 三种来源都经过 `execute`。
- 现有 boot matrix、riscv-virt/x86 smoke 与 a5-closeout 兼容回归全绿。
- 新增 `./run.sh test 5a-closeout`（脚本随 5A.3 实现）：输出 steps.tsv、
  JSON/Markdown 与 digest；A6 的证据门禁接在 `execute` 出口。

## 7. 已解决的待决策（指向）

1. `MachineProvider` 注册表：`rhetsim-control`（LAYER / CP-P1）。
2. `rhetsim-platform` → `rhetsim-realizer`（future，P2；LAYER）。
3. x86 flat payload：domain boot，不是 unit config（X86-BOOT-A）。
4. scenario 作为 Provider：v1 骨架，`ScenarioProvider` 在 control
   （CP-SC1）。
5. `rhetsim-exec-*`：不建；per-arch adapter 在 CPU 组件（LAYER-REMOVED）。

实现细节（JSON-lines、`scenario.toml` schema、x86 boot family 范围等）见
各自决策文档的“未定项”。
