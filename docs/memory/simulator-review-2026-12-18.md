---
name: simulator-review-2026-12-18
description: 2026-12-18 模拟器源码与架构评审（rhetsim e16b6b6、dev-platform 9e48aca）：分层收敛后剩余 simulator 层 kind 特判、boot 双路径、A1–A3 运行时门禁未闭合、锁策略漏网与门禁盲区
metadata:
  type: project
---

# 模拟器源码与源码架构评审（2026-12-18）

**评审对象：** `rhetsim` `dev` @ `e16b6b6`（step 10 门禁/拆分完成后），
dev-platform `main` @ `9e48aca`（评审时为本地 HEAD；后随 pin 流程推进）。
**范围：** 源码实现质量 + 代码 vs 架构文档对照；只读静态分析、规模统计与
调用点核查，未修改任何文件。
**基线：** [[source-review-2026-12-17]]、[[code-architecture-review-2026-12-17]]
与 [[post-review-work-plan-2026-12-17]] 的 10 步已全部完成；本文记录完成后
的剩余问题与下一步。

## 验证状态（评审时）

- `cargo test --workspace`（`RHETSIM_REQUIRE_KVM=1`）、`cargo check --workspace
  --all-targets`、`cargo fmt --check` 通过；
- `scripts/check-layer-deps.sh`（23 包）、`scripts/check-component-deps.sh`
  （36 crate）、dev-platform `check_5a_invariants.py` 通过；
- `./run.sh status check`、`./run.sh test a6-coverage`、`./run.sh test smoke`
  通过；定向 clippy（core/kit/manifest/runtime/realizer/control/cli/builtin/
  plugin*/tests/test）`-D warnings` 通过。

规模（生产源码，去除尾部 test 模块，含注释）：

| 指标 | 数值 |
|---|---:|
| 生产 `.rs` 文件 | 342 |
| 生产 LOC | ~117.4k |
| `unsafe` token | 259（20 个文件；`SAFETY` 注释 46 处） |
| 生产 `.unwrap()` | 66 |
| 生产 `.expect()` | 88 |
| `panic!`/`unreachable!` | 12（多为 decoder/build.rs/组合根不变式） |
| `rhetsim_kit::rhetsim_core::...` 嵌套路径 | 550 |
| `#[allow(clippy::too_many_arguments)]` | 40 |
| 最大生产文件 | `kpu-model-api/src/isa.rs` 3336、`cpu-riscv/frontend/jit.rs` 2669、`cli/src/lib.rs` 2578、`pci/src/lib.rs` 2100、`realizer/src/realizer.rs` 2013 |

## 总体判断

相比 2026-12-17 两份评审，step 0–10 收敛明显：分层与依赖门禁有效、生产
catalog 排除 fixture、quick/manifest/scenario 共用 `run_document -> execute`、
公共流程不再按 machine 分支、组件注册有 exactly-once 静态+运行时检查、
evidence/A1 evidence/A2 tolerance/A3 QoS 基础契约齐全、锁 poisoning 策略与
插件 ABI 校验落地、五个热点文件完成第一轮拆分。

剩余问题集中在三类：**通用 simulator 层回吸具体 machine/IP 策略**、
**boot/FreeRunning 双路径仍有实质重复**、**部分新增契约只完成 API/测试契约
而未进入运行时门禁**；另有锁策略漏网点、legacy 路径与测试门禁盲区。

## 主要发现

### 1. [高] 通用 simulator 层仍硬编码具体 machine/组件 kind

与“组件即插件、新增 machine/组件不修改公共流程”冲突：

- `rhetsim:simulator/rhetsim-manifest/src/pipeline/expander.rs:466`
  `synthesize_x86_machine_units` 直接展开 9 个 `rhetsim-x86-*`/
  `rhetsim-bus-pci` kind；`:429` 按 `rhetsim-io-virtio-iommu-pci` 注入
  boundary；`:464` 为 author sugar。
- `rhetsim:simulator/rhetsim-manifest/src/plans/boot_plan.rs` 默认 RISC-V
  boot 策略按具体 kind 查找 CPU/DRAM/CLINT/PLIC/UART（`:302`、`:423-431`、
  `:451`、`:516-539`、`:695-723`）。
- `rhetsim:simulator/rhetsim-manifest/src/pipeline/validator.rs:694,777` 用
  kind 字符串判断内存组件并解析 `size`。
- `rhetsim:simulator/rhetsim-control/src/manifest_overrides.rs:86-453` 多处
  按具体 kind 注入/改接 x86 设备、virtio-blk/net、PCI、PLIC 等。
- `rhetsim:simulator/rhetsim-control/src/providers.rs`（1406 行）同时包含
  RISC-V/x86 quick manifest 构造器（`build_x86_manifest` `:566`）。
- `rhetsim:entry/rhetsim-cli/src/frontend.rs:513,526` `--kpu-model`/
  `--ai2d-model` 硬编码 `rhetsim-accel-kpu`/`rhetsim-accel-ai2d`；
  `quick.rs:319` 按 `rhetsim-mem-dram` 查找。

**影响：** 新增 memory/accelerator/board 往往仍要改 `rhetsim-manifest` 或
`rhetsim-control`；“新增组件只注册 class”目前不成立。
**建议：** 给 `ComponentClass`/descriptor 增加声明式行为元数据（内存容量
解析、boot 角色、machine-core 默认设备集、override 目标等）；x86/RISC-V
特定展开与 boot 策略下移 provider/entry/platform 数据；validator 只依赖
class capability，不依赖 kind 名称。

### 2. [高] Boot 与 FreeRunning 双路径仍是两套组装逻辑

`rhetsim:docs/architecture/layering.md` 已标为 Option B 边界，但重复程度仍高：

- `rhetsim:simulator/rhetsim-control/src/free_running.rs:240+` 通用
  `build_domain_scopes` 独立组装 `FreeRunningScope`/`MttcgConfig`/lifecycle。
- `rhetsim:entry/rhetsim-cli/src/boot/platform/attach.rs`（973 行）自行组装
  root/child scopes、console/hooks/power，`downcast::<RiscvCpu>`（`:167`）、
  `into_mttcg_hart_boxed`（`:635,862`）。
- `rhetsim:entry/rhetsim-cli/src/boot/platform.rs:37` 直接依赖
  `rhetsim_builtin::boot::{Clint, Plic, RiscvCpu, SiFiveTest}` 具体类型。

**影响：** root/active child/shared-device/MTTCG/reboot/console/power 特性需
在两条路径同步实现，且当前对默认 `MttcgMode`、steps、console、timeline、
lifecycle 的处理已不完全一致。
**建议：** `control::free_running` 接受 boot adapter 提供的 hooks/console/
boot context，CLI 只提供 RISC-V 配置适配；若短期坚持 Option B，至少补双
路径 parity 回归测试并收敛共享 scope builder。

### 3. [高] A1/A2/A3 契约的运行时门禁尚未闭合

**A1：高 fidelity 证据义务存在旁路**

- `ComponentClassBuilder::build`（`rhetsim:foundation/rhetsim-kit/src/class.rs:980`）
  只做结构约束，不调用 `check_models`；后者仅在 conformance
  （`simulator/rhetsim-component-conformance/src/conformance.rs:81`）与
  builtin 测试（`entry/rhetsim-builtin/src/lib.rs:104`）执行。
- `--plugin` 路径（`rhetsim:entry/rhetsim-cli/src/composition/plugins.rs:29-68`）
  只 `load_plugin` + `insert_into`，不走 conformance；
  `plugin-host/src/lib.rs:654-672` `convert_class` 可接受非 Functional
  fidelity 并构造无 `ModelDesc` 的 class。
- “非 Functional fidelity 无模型声明直接拒绝”只对 `Conformance::run`/
  `ip install` 成立，对原始 `--plugin` 与 `register_extra_component_class`
  不成立。

**A2：`CrossModelChecker` 未接入运行时 evidence**

- `rhetsim:simulator/rhetsim-control/src/checker.rs:50` 的
  `CrossModelChecker`/`cross_model_violations` 无生产调用点。
- `BuiltPlatform.checker` 仍只有 `Option<Arc<MemChecker>>`
  （`execute.rs:184`），`checker_snapshot` 只聚合 MemChecker violations
  （`execute.rs:803-813`）；运行时 `checker.json`/Fail 门禁不会产生
  `cross_model_*` 规则。coverage 中“进入 CheckerBundle Fail 门禁”的表述
  （dev-platform `docs/status/coverage.md` A2 段）目前强于实现。

**A3：QoS 只有边界 contract/test double，未接执行路径**

- `FabricPortBoundary::qos_plan`（`rhetsim:simulator/rhetsim-realizer/src/boundary_ext.rs`）
  有测试但生产运行时无调用点；`docs/design/timing-qos.md` §7 也承认尚未
  自动接入每个 MMIO/DMA 事务。
- coverage 称 `Boundary::qos_plan` 提供“执行语义”，易被误读为 fabric 流量
  已受 QoS 约束。

**建议：** `ComponentClassBuilder::build` 或 `ComponentCatalog::insert` 统一
跑 `check_model_evidence/check_models`，或让 `--plugin` 也走 conformance
gate；把 `CrossModelChecker` 接入 runtime 观测收集与 `CheckerBundle`，否则
降级为库 API 并修正 coverage；QoS 接 timed adapter 或明确标 `◐`。

### 4. [中高] 锁策略有漏网点，且与文档不一致

step 10 门禁只查 `.lock()/.read()/.write()` 后接 `.unwrap/.expect/.ok/.map*`：

- `rhetsim:foundation/rhetsim-core/src/bus/reset_bus.rs:56,63`：
  `Condvar::wait/wait_timeout(...).expect("ready signal mutex poisoned")`
  仍会 panic，与 `docs/design/runtime-safety.md`“Condvar wait 同样用
  `into_inner()` 恢复”矛盾。
- `rhetsim:components/io/rhetsim-io-i2c-dw/src/lib.rs:126-128`：
  `self.inner.get_mut().expect("i2c state lock")` 同样是 `LockResult` panic
  路径，不在门禁正则覆盖。
- 门禁未覆盖 `tools/` 目录与 `Mutex::get_mut`/Condvar wait 形式。

**建议：** 加 `get_mut_or_recover`/Condvar wait 恢复包装并修复上述两处；
扩展 `check_5a_invariants.py` lock policy 扫描（`get_mut`、Condvar，决定
`tools/` 是否纳入）；补一个刻意 poison 后继续运行的回归测试。

### 5. [中] 剩余热点文件、API 卫生与 legacy 路径

- 热点仍大量存在：`kpu-model-api/src/isa.rs` 3336、
  `cpu-riscv/frontend/jit.rs` 2669、`cli/src/lib.rs` 2578（多个 inline
  `#[cfg(test)]` 模块）、`pci/src/lib.rs` 2100、`realizer/realizer.rs` 2013、
  `cpu-riscv/src/cpu.rs` 1797、`accel-kpu/src/vm.rs` 1774。
- 550 处 `rhetsim_kit::rhetsim_core::...` 嵌套路径与 40 处
  `#[allow(clippy::too_many_arguments)]`，API ergonomics 可再整理。
- compatibility 路径仍在扩大维护面：`run_dir.rs` legacy evidence path、
  `scheduler.rs` legacy default scope API、`fidelity.rs` legacy model kinds、
  `expander.rs` x86 author sugar、`virtio-console/src/mmio.rs` 的
  `MmioConsole` legacy stub（仅测试使用却作为生产 `pub mod mmio` 暴露）。
- 文档漂移：`rhetsim:docs/architecture/layering.md:256` 仍列已归档的
  `cache/`；`foundation/rhetsim-kit/src/class.rs:960-962` 的
  “Validate and finish the class.” 文档注释挂在 `composite()` 而非
  `build()` 上。

### 6. [中] 测试/CI 门禁仍有盲区

- `rhetsim:tests/components/cpu-x86/pit_timer.rs:84-86`：required 模式下
  `/dev/kvm` 可用但 `pit_available()` 为 false 时仍静默 `return`，与“KVM
  runner 上不再静默跳过”不完全一致。
- dev-platform `.github/workflows/x86-smoke.yml:7-9,26` 仍是 opt-in
  （`X86_SMOKE_ENABLED` + schedule/manual），KVM 必跑门禁只在启用变量后生效。
- `tests/runtime/dpu_child.rs`、`spike_difftest.rs`、`isa_compliance.rs` 在
  外部资产/环境缺失时跳过且无统一 skip 报告。
- `a6-closeout.sh` 与 `5a-closeout.sh` 的 clippy 各自只覆盖部分 crate；
  manifest/realizer/runtime/components/plugin 无统一 clippy gate。
- dev-platform `check_5a_invariants.py` 无 `--self-test` 负例，来源等价检查
  对固定调用次数/路径较敏感，后续重构易误报。

### 7. [中] 插件 ABI 与 unsafe 安全边界

- step 10 已补结构大小/指针/长度上限与 C 插件 malformed descriptor 测试，
  但 `unsafe` 总量仍约 259 token，`SAFETY` 注释覆盖不足（尤其
  `rhetsim-plugin-host`、`rhetsim-plugin`、`rhetsim-plugin-abi`、两个 CPU
  `frontend/jit.rs`）。
- `rhetsim:foundation/rhetsim-plugin-abi/src/lib.rs:193-210`
  `RhStr::to_str/to_string_lossy` 对裸指针内容返回 `&'static str`，安全封装
  侧易产生悬垂引用；建议返回绑定调用生命周期的引用或 owned `String`。
- 尚无覆盖 `unsafe` 生命周期契约 API 设计约束或 JIT/KVM 的负向安全用例。

## 建议优先级

1. **先补运行时契约闭合**：A1 builder/catalog/`--plugin` 校验、A2
   `CrossModelChecker` 进 runtime evidence、A3 QoS 明确标记或接线——这决定
   证据门禁是否可信。
2. **收敛分层泄漏**：`rhetsim-manifest`/`rhetsim-control` 的具体 kind/machine
   特判迁移到 class metadata 或 provider/entry。
3. **消除 boot/FreeRunning 双路径**：统一 scope 构造与 lifecycle，CLI 仅
   保留 RISC-V adapter。
4. **清理锁漏洞与门禁盲区**：`reset_bus`/`i2c`、`pit_timer` required skip、
   x86-smoke opt-in、clippy 覆盖、gate self-test。
5. **再做源码卫生**：继续拆分 `isa.rs`/`jit.rs`/`realizer.rs`/`pci/lib.rs`/
   CLI `lib.rs`，清理 legacy alias 与嵌套 re-export 路径。

## 相关

[[source-review-2026-12-17]]、[[code-architecture-review-2026-12-17]]、
[[post-review-work-plan-2026-12-17]]、[[architecture-plan-review]]、
[[declarative-convergence]]、[[machine-profile]]、[[layer-gate-docs]]、
[[component-dependencies]]、[[simulator-review]]。
