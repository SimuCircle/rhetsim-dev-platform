---
name: rhetsim-framework-review
description: 2026-12-14 架构评审 of rhetsim b0586dd — layering/CK/control-plane judgment, dual-path and boundary risks, P0-P2 closing plan
metadata:
  type: project
---

# RhetSim 新框架架构评审（2026-12-14）

**评审对象：** `repos/rhetsim` @ `b0586dd`（`dev`，2026-12-14）；平台锁文件
pin 同为 `b0586dd`（平台提交 `a121df1`）。对照基线：`377f697`（v0.3.1）。
**范围：** 顶层分层、Component Kit（A1–A5）、域/边界/电源模型、控制面
（5A）、组件链接与测试/CI 组织。
**方法：** 静态审阅代码、文档、CI、脚本与分支/标签状态；未在本机执行
`cargo build/test` 或 guest 启动，结论以结构证据为准。
**结论：** 方向和分层合理，是“组件/IP 平台”目标下的正确重构；但当前是
半迁移态，双路径与几条边界尚未收口。合理性取决于 P0 收口是否完成，
否则会退化为“新的单体 + 一层抽象”。

## 1. 现状摘要

- 自 `377f697` 起 **111 个提交、334 个文件、+44,912/−8,294**；51 个
  workspace crate、约 131k 行 Rust。
- 分层迁移完成：`foundation/`（契约与复用机制）、`simulator/`
  （产品机制）、`components/`（设备/IP）、`entry/`（组合根）、`tests/`；
  旧 `crates/`、`tools/rhetsim-cli` 已移除。
- A1–A5 落地：catalog + linkme 自注册、scoped registry、域 realize、
  Channel 边界、电源管理、active child、BootSequencer、PCIe FLR、
  DMA port、model family/fidelity、TimingCoordinator、metrics 契约、
  conformance harness、组件模板。
- 5A 控制面进行中：`rhetsim-control` 的 Request/MachineProvider/execute；
  x86 quick 已走 manifest 路径，RISC-V quick 仍走 entry 本地 builder。
- 集成测试集中到 `tests/rhetsim-tests`；CI 含 fmt/clippy/build/test、
  组件依赖检查与组件模板构建。
- 版本：v0.4.1 = `de358c8`（2026-12-10），落后 dev HEAD 22 个提交；
  `main` 只承载已合并里程碑。

## 2. 合理之处

1. **依赖方向正统且可检查。** `components/`、`simulator/` 只依赖
   `foundation/`，`entry/` 只做组合根；`scripts/check-component-deps.sh`
   把这条规则变成机械门禁。foundation 保持依赖倒置底座是组件独立演进
   的前提。
2. **Component Kit 抽象正确。** `ComponentClass` + catalog + registry
   统一 builtin/external，A7 的 C ABI 设计考虑周全（append-only 结构、
   不跨 allocator free、panic 隔离、版本协商、static/dynamic
   conformance parity）。这是“组件即 IP”的基础设施。
3. **域/边界/电源/启动序列数据化。** 平台拓扑、Channel、Power、boot
   plan 变成声明式数据，直接对应真实用例（x86 + DPU、K230 双核、active
   child、热插拔）。这是相对 QEMU C 初始化模型的真实差异化。
4. **控制面抽取方向正确。** `Request` 与 CLI 解耦、`MachineProvider`
   只产出 manifest、`execute` 接管 realizer 与 scheduler，entry 从
   4400 行单体显著变薄。
5. **大重构有行为门禁。** 平台侧 a2–a5 closeout、boot matrix、dc-1/em-1
   等测试为“行为保持”提供证据，不是裸重构。

## 3. 问题与风险

### R1（高）双路径与双拓扑源

- **证据：** `entry/rhetsim-cli/src/quick.rs` 仍按 `MachineKind` 在
  entry 内路由；RISC-V 分支直接调用 entry 本地 `build_manifest`，只有
  x86 分支调用 `provider.build`（全仓库唯一调用点）。
  `simulator/rhetsim-control/src/providers.rs` 注释自述预设
  “mirror the historical quick.rs manifest builder”。quick 预设（Rust）
  与 `platforms/reference/*/machine.toml` 是两份拓扑事实源。
- **影响：** 改设备地址/内存布局要改两处，必然漂移；“control 是唯一
  编排层”名不副实，entry 仍保留平台策略。
- **收口：** 完成 5A——RISC-V quick 也走 `provider.build`，删除 entry
  的 `build_manifest`，让 provider 成为唯一 quick manifest 来源；补
  “quick manifest ≡ reference TOML”语义测试。

### R2（中高）foundation 边界膨胀

- **证据：** `foundation/rhetsim-component` 已 6410 行、17 个模块，
  含 boundary / power / scope / dma / irq / regs 等平台机制语义；
  A7 只计划动态化设备类组件。
- **影响：** “policy-free foundation”规则难以判定，foundation 可能变成
  “所有东西都往里放”的新核心。
- **收口：** 明确判定标准：boundary/power/scope 属于稳定契约还是
  simulator 机制；后者应上移或拆出，不能只靠命名维持边界。

### R3（中）manifest 是潜在 god crate

- **证据：** `simulator/rhetsim-manifest` 约 9095 行，`data/`、
  `realize/`、`plans/` 三合一，且依赖 `rhetsim-component` 与 catalog。
- **影响：** 数据层与实例化层的生命周期、依赖方向不同；manifest 会
  成为“什么都依赖”的枢纽。
- **收口：** 按文档计划抽 `rhetsim-realizer`（P2）；在此之前先用模块
  可见性/依赖测试隔离 `data/` 与 `realize/`，避免 API 无边界扩散。

### R4（中高）组件链接与依赖规则覆盖缺口

- **证据：** `linkme` 自注册 + `entry/rhetsim-builtin/src/lib.rs` 的
  `pub use` anchor（只锚 11 个）+ CLI 直接依赖约 41 项；
  `scripts/component-deps-migrated.txt` 只覆盖 4 个已迁移组件
  （依赖检查输出 “4 component(s) ok”）。
- **影响：** 新增组件可能没链接进最终二进制、没进 catalog 或没跑
  conformance，形成静默缺口。
- **收口：** 增加 CI 机械检查：每个 workspace 组件恰好被 builtin 或
  CLI 链接一次，且 catalog 中存在对应 class；同时把依赖规则覆盖到
  全部组件。

### R5（中）`MachineKind` 是执行路由枚举

- **证据：** `simulator/rhetsim-control/src/provider.rs` 的 provider
  契约返回 `RiscvQuick` / `X86Kvm`，entry 据此分支。
- **影响：** 每增加一种机器（K230 双核、active child、DPU、hotplug），
  枚举会膨胀，最终在 entry 变成新的 switch。
- **收口：** 在 manifest/plan 中表达执行路线，由 control 解释；
  provider 只描述机器，不编码路由策略。

### R6（中）Unit 锁模型性能未量化

- **证据：** `Arc<Mutex<Box<dyn Unit>>>` 的单位锁模型贯穿
  realization/调度/MMIO 分发；MTTCG 已是 free-running hart 线程。
- **影响：** 8-hart + 加速器场景下锁开销与扩展性未知；A7 的
  `host_locked`/`thread_safe` 设计说明团队已意识到，但缺少预算。
- **收口：** 在 ABI 冻结前加 MTTCG 并发开销基准（如 8-hart 下调度/
  MMIO 吞吐阈值），把结论写进 A7 决策记录。

### R7（低）文档与发布漂移

- **证据：** `rhetsim-control/src/execute.rs` 顶部仍写 “scheduler/run
  loop stays in the entry crate for now”，实际 `execute()` 已创建
  `Scheduler`；README 写 8 种 Bus，`rhetsim:docs/archive/legacy/01-architecture.md` 写 10 种；
  旧 `docs/05-roadmap.md`（现归档为 `rhetsim-dev-platform:docs/memory/archive/sim-legacy/05-roadmap.md`）状态停在 2026-12-01；v0.4.1 落后 dev 22 个提交。
- **影响：** 不影响架构判断，但会误导评审与新贡献者。
- **收口：** 收口时做一轮文档同步，并把 roadmap/README 纳入发布检查。

## 4. 收口建议与验收标准

| 优先级 | 动作 | 验收标准 |
|---|---|---|
| P0 | RISC-V quick 改走 `provider.build`，删除 entry 的 `build_manifest`，`MachineKind` 路由收敛为 plan 数据 | entry 内 `build_manifest` 与 `MachineKind` 分支为 0；quick manifest 与 reference TOML 语义等价测试通过；既有 boot matrix 全绿 |
| P1 | 组件链接/依赖规则全覆盖；conformance 入 CI；明确 foundation 的 policy-free 判定标准 | 每个 workspace 组件都有链接+catalog 检查；`component-deps-migrated.txt` 覆盖全部组件；新组件模板随 CI 自动验证 |
| P2 | 抽 `rhetsim-realizer`；给 Unit 锁模型加 MTTCG 并发预算 | manifest crate 只保留数据职责；8-hart MTTCG 开销基准有阈值与回归对比 |

## 5. 待决策

1. **单一拓扑源实现方式：** provider 直接加载 `platforms/reference` TOML，
   还是 quick 与 reference 共享同一 Rust builder？
2. **foundation policy-free 判定：** boundary/power/scope 是稳定契约，
   还是应归入 simulator 机制层？
3. **realizer 拆分时机：** 按计划等 P2，还是先用模块可见性隔离、等
   CPU/hotplug 边界稳定后再拆？
4. **Unit 并发预算：** 8-hart MTTCG 下可接受的调度/MMIO 开销阈值是多少？

## 6. 未验证项

- 本机未运行 `cargo fmt/clippy/test --workspace`；CI 配置存在，但本次
  未取运行结果。
- 平台侧 a2–a5 closeout、boot matrix、dc-1/em-1 未重跑；R1 的行为影响
  需用这些门禁确认。
- 性能判断（R6）为结构推断，尚无基准数据。

## 7. 相关

[[simulator-review]]（2026-12-07 旧基线）· [[architecture-work-plan]] ·
[[component-platform-vision]] · [[manifest-authoring-model]] ·
[[platform-model]] · [[ip-model]]
