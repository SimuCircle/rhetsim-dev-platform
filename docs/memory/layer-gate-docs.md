---
name: layer-gate-docs
description: step 11 门禁与文档收敛：layer 依赖检查脚本、CI 接线、layering/realizer、quick-mode/x86-kvm/覆盖矩阵口径
metadata:
  type: project
---

# 门禁与文档收敛（声明式收敛第 11 步）

rhetsim `4d02f3d`（基于 `c7d8241`），本地 dev 已快进并推送 `origin/dev`；
dev-platform pin 更新为 `4d02f3d` 并随本批推送。本批 dev-platform 同步覆盖
矩阵、sim 测试接线与 memory 记录。

## layer 依赖门禁

- 新增 `scripts/check-layer-deps.sh`（executable，基于 `cargo metadata
  --no-deps`，支持 `--manifest-path`），检查 workspace 依赖方向：
  - `foundation/` 任何依赖种类不得指向 `simulator/`、`components/`、
    `entry/` 或 `tests/`。
  - `simulator/` 的 normal/build 依赖不得指向 `components/` 或 `entry/`
    （dev-dependencies 允许把具体组件当测试 fixture；`rhetsim-ip` 仍可依赖
    测试支撑 `rhetsim-component-conformance`）。
  - `entry/rhetsim-cli` 任何依赖种类不得指向 `components/` 或 `tests/`；
    production path 依赖只允许 foundation、simulator 与
    `rhetsim-builtin`（tools 仅可 dev-dependency）。
  - `rhetsim-manifest` 任何依赖种类不得指向 `rhetsim-realizer`。
- 输出 `layer-deps: 22 checked package(s), 68 workspace package(s) ok`。
- CI `.github/workflows/ci.yml` 在 `check-component-deps.sh` 后新增
  `Layer dependency rule` 步骤；dev-platform `scripts/tests/sim.sh` 在
  `cargo test --workspace` 前调用该脚本。

## 文档口径收敛

- `docs/architecture/layering.md`：明确 foundation/simulator/CLI/manifest
  依赖规则与两个门禁；`rhetsim-realizer` 表述为已落地的当前实现（不再
  future/待拆分）；`LAYER-DEPS` 决策行同步。
- `docs/guides/quick-mode.md` 与 `quick-mode.zh-CN.md`：quick mode 口径改为
  control 的 `MachineProvider` 预设 + manifest overrides + 统一 `execute`
  路径；实现位置指向 `control/providers.rs`/`execute.rs`、manifest slot
  schema、CLI `quick.rs` 与 `rhetsim-builtin` 生产 catalog/boot façade；
  x86 KVM 限制说明显式 ComponentClass 单元/PIO/KVM service。
- `docs/design/x86-kvm.md`：后续扩展中 DPU child domain 更新为真实
  child-domain units + FreeRunning scope/lifecycle；决策表新增 `X86-PAUSE-A`
  （ExecutionScope 单一权威、realtime pause 契约、flat bounded host slice）。
- dev-platform `docs/status/coverage.md`：DC-1 口径更新为 x86 machine core
  资源/显式 Unit/PIO/KVM service/无 `builtin_devices` 旁路/有界 slice/pause，
  DPU child domain 为真实 units + FreeRunning lifecycle（无 `DpuRunGate`），
  说明统一 `Manifest -> Realizer -> Scheduler/execute` 路径与依赖门禁。

## 验证

`scripts/check-layer-deps.sh`、`scripts/check-component-deps.sh`（37 crates）、
`cargo fmt --all -- --check`、`./run.sh status check`、
`./run.sh test a6-coverage` 均通过。

相关：[[declarative-convergence]]、[[entry-control-layering]]、
[[x86-builtin-units]]、[[kvm-pause-resume]]。
