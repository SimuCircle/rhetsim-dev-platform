# 分层迁移记录（2026-12，归档快照）

> 来源：模拟器仓库 `rhetsim:docs/` 清理前的历史内容（基线 commit `a95b6c9`）。当前设计/规范以对应文档和 dev-platform `docs/status/roadmap.md` 为准。
> 原文：`rhetsim:docs/architecture/layering.md` §8–§11（迁移部分）。

## 8. 重命名 / 移动 / 删除

| 现在 | 之后 |
|---|---|
| `crates/rhetsim-riscv-isa` | `foundation/rhetsim-cpu-profile` |
| `rhetsim-tcg/frontends/riscv` | `components/cpu/rhetsim-cpu-riscv/src/frontend/` |
| `crates/rhetsim-compat` | `simulator/rhetsim-qemu-adapter` |
| `crates/rhetsim-components` | `entry/rhetsim-builtin` |
| `crates/rhetsim-component-test` | `tests/fixtures/conformance` |
| `components/cpu/rhetsim-cpu-mock` | `tests/fixtures/mock_cpu` |
| `apps/` | `entry/` |
| `crates/` | `foundation/` + `simulator/` |
| `rhetsim-platform`（proposed） | future `rhetsim-realizer` |
| `rhetsim-exec-*`（proposed） | 不建 |

## 9. 迁移阶段

每个阶段保持 `cargo build` / `cargo test` 可运行；行为变更只能出现在明确
标出的阶段。

1. **Phase 0 — 文档**：本文件；处理 stale 的
   `docs/INDEX.md`（重写或删除）；更新
   `docs/design/simulator-control-flow.md` 的旧 crate 名。
2. **Phase 1 — 机械重命名/移动**：
   - `crates/` → `foundation/` + 新建 `simulator/`；
   - `apps/` → `entry/`；
   - `rhetsim-riscv-isa` → `rhetsim-cpu-profile`；
   - `rhetsim-compat` → `rhetsim-qemu-adapter`；
   - `rhetsim-components` → `entry/rhetsim-builtin`；
   - `rhetsim-cpu-mock` / `rhetsim-component-test` → `tests/fixtures`；
   - 更新 workspace `Cargo.toml`、path deps、脚本、文档。
3. **Phase 2 — frontend 归位**：`rhetsim-tcg/frontends/*` 移入对应 CPU
   组件；`rhetsim-tcg` 去掉 ISA 依赖。
4. **Phase 3 — runtime 边界**：`rhetsim` bin 移到 entry；
   `CpuExec`/`MttcgHart`/`ExecutionBackend` trait 上提 foundation；
   per-arch adapter 留在 CPU 组件。
5. **Phase 4 — manifest 模块化**：内部 `data/`、`realize/`、`plans/`；
   等接口稳定后再抽 `rhetsim-realizer`（P2）。
6. **Phase 5 — 新 crate**：`rhetsim-control`、`rhetsim-hotplug` 随对应
   功能实现创建，不只是移动。
   - **Phase 5A — 控制面抽取（完成）**：把 quick/manifest 的选择、
     manifest 构造、realizer 装配和 scheduler 运行收敛到
     `rhetsim-control`；entry 只保留 argv → `Request` 与前端渲染。
     批次与验收见 `docs/design/simulator-control-flow.md` §6：
     5A.1 骨架（完成，`5201b6b`）、5A.2 provider/接线（完成，
     `7a4dd81`…`b0586dd`）、5A.3 entry 收口（完成，`33e9cb4`）、
     `boot/root` 拆分（`ec4b345`）、`create_unit` 清理（`512a091`）、
     `5a-closeout` 门禁（`./run.sh test 5a-closeout`）。
   - Phase 5 的 hotplug 部分不在 5A 范围，按 A7/H1 计划另立。
   - **Phase 5B — CPU 模块化收口（完成，`fdb0d1f`…`cea38af`）**：宿主后端接缝
     （`call_conv`/`native_backend`、aarch64 后端）、CPU profile 泛化、
     RISC-V/ARM CPU CK 化、boot/DTB 按 arch 分派；验收见
     `docs/design/cpu.md` §7 与 `./run.sh test cpu-mod-closeout`。
7. **Phase 6 — tests 布局**：L1/L2/L3 目录、fixtures、target 命名、测试集。
8. **Phase 7 — dev-platform**：脚本/文档中的路径（`crates/`、`apps/`）同步；
   pin 到迁移后的 rhetsim 提交。

## 10. 未定项

- x86 flat payload 是普通 unit config，还是 provider/backend 变体；
- scenario 作为 Provider 的时间点（A6/A7）；
- runtime 的 `rhetsim` bin 迁到 entry 后具体放在哪个 crate；
- `rhetsim-cpu-aarch64` 组件的时间点；
- `rhetsim-realizer` 的抽取时间（P2）；
- `rhetsim-cpu-profile` 的 `platforms/` TOML override（S2，future）；
- `rhetsim-qemu-adapter` 的 QMP 是否以后并进 `rhetsim-control`；
- monitor / 控制面 API 细节；
- timing / CPI / cache coherence 模型。

## 11. 决策索引

| ID | 决策 |
|---|---|
| LAYER-TOP | foundation / simulator / components / entry（原 apps）/ tests / tools / platforms |
| LAYER-DEPS | entry→simulator+components→foundation；simulator→foundation；components→foundation |
| LAYER-FOUNDATION | core、component、component-macros、fdt、tcg、cpu-profile |
| LAYER-SIMULATOR | manifest、realizer(future)、runtime、hotplug、dtb、control、qemu-adapter |
| LAYER-COMPONENTS | CPU（riscv/arm/aarch64/x86）+ 设备目录 |
| LAYER-ENTRY | cli、builtin（原 components） |
| LAYER-TESTS | L0 内联；L1/L2/L3 分目录 |
| LAYER-FIXTURES | tests/fixtures（conformance、mock_cpu）横切 |
| LAYER-RENAMES | riscv-isa→cpu-profile、compat→qemu-adapter、components→builtin、apps→entry |
| LAYER-REMOVED | exec-* 不建；platform→realizer(future)；cpu-mock/component-test→tests |
| LAYER-MIGRATION | Phase 0–7 |
| LAYER-5A | Phase 5A 控制面抽取：Request/MachineProvider/execute、entry 收口、5A closeout |
| LAYER-5B | Phase 5B CPU 模块化收口：宿主后端接缝、profile 泛化、CPU CK 化、boot/DTB 分派 |
| LAYER-OPEN | 第 10 节未定项 |
