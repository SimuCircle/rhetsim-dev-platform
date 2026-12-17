---
name: source-review-2026-12-17
description: 2026-12-17 模拟器源码与源码架构评审（rhetsim e7ea136）：CLI boot 双路径、simulator→tests 泄漏、确定性元数据、遗留占位与巨型文件热点
metadata:
  type: project
---

# 模拟器源码与源码架构评审（2026-12-17）

**评审对象：** `rhetsim` `dev` @ `e7ea136`。
**范围：** 源码实现质量与源码自身的模块/依赖/契约结构；评审为只读
静态分析 + 代码规模/调用点统计，未修改文件。
**与 [[code-architecture-review-2026-12-17]] 的关系：** 该文侧重
代码 vs 架构文档对照；本文侧重源码结构、模块所有权、实现卫生与测试门禁。

## 总体判断

源码架构主干清晰：`foundation → simulator → components → entry` 的 crate
边界基本成立，组件对象模型统一，运行时核心已从 manifest/CLI 拆出，生产源码
无 `TODO/FIXME/XXX`。主要问题是 CLI 仍承担一套 RISC-V boot runtime、
`rhetsim-ip → tests` 依赖泄漏、确定性元数据不一致、遗留占位/空注册 API、
以及多个超大源文件。

规模（含测试，粗略）：

| 区域 | Rust LOC |
|---|---:|
| foundation | ~22.9k |
| simulator | ~31.3k |
| components | ~69.4k |
| entry | ~16.2k |
| tests | ~30.1k |
| 合计 | ~140.5k |

包数量：foundation 13、simulator 8、components 37、entry 2、tests 6、tools 2。

## 已做得好的部分

- `scripts/check-layer-deps.sh`（22 checked / 68 packages）与
  `scripts/check-component-deps.sh`（37 crates）通过。
- `rhetsim-manifest`（声明/展开/校验）、`rhetsim-realizer`（realize/
  boundary/power/boot 准备）、`rhetsim-runtime`（scheduler/MTTCG）、
  `rhetsim-control`（Request/Provider/execute/Session）职责基本对应。
- 绝大多数组件统一为 `ComponentClass` + `ComponentCatalog` +
  `register_component!`；生产 catalog 不再包含 mock CPU/hotplug fixture。
- 生产源码没有 TODO/FIXME/XXX；主要错误路径使用 `OmniResult`/
  `ComponentError`；`unsafe` 主要集中在插件 ABI、JIT、KVM、DRAM 和
  virtio-net 网络边界。

## 主要发现

### 1. [高] CLI 承载 RISC-V boot runtime，与 control FreeRunning 形成两套实现

- `entry/rhetsim-cli/src/boot/platform.rs` 约 2,276 行生产代码；
  `entry/rhetsim-cli/src/lib.rs` 3,039 行（生产/测试交错）。
- `entry/rhetsim-cli/src/boot/platform.rs:394-405` 的
  `boot_services_required()` 分出 firmware/platform boot 两条路径。
- RISC-V 路径硬编码 `rhetsim-cpu-riscv`（`:576-580`）、从 domain 取出并
  `downcast::<RiscvCpu>()`（`:876-899`）、自行组装 MTTCG harts/
  `FreeRunningScope`/hooks（`:1211-1392`），并经 CLI `load_image`
  （`entry/rhetsim-cli/src/lib.rs:83-105`）加载 big-core 固件
  （`platform.rs:1265`）。
- `simulator/rhetsim-control/src/free_running.rs:130-289` 已有基于
  `Unit::into_mttcg_hart`/`HartIrqProvider`/`ConsoleIo` 的通用 FreeRunning
  构建器；且其 `:23` 硬编码 `INNER_TIMEBASE_HZ = 10_000_000`，`:260-267`
  用它填充所有 scope tuning，没有从 manifest/DTB/provider 推导。
- `entry/rhetsim-builtin/src/boot.rs:4-7` 只是重导出具体 `RiscvCpu`/
  `Clint`/`Plic`/`SiFiveTest`，满足了依赖门禁但未消除 CLI 对具体 RISC-V
  类型的耦合。

**建议：** 统一 FreeRunning/boot 组装入口，收进 control/foundation 契约；
或正式承认 entry 持有 RISC-V boot runtime，拆分 `platform.rs` 并同步文档门禁。

### 2. [高] simulator 对 tests 的生产依赖泄漏

- `simulator/rhetsim-ip/Cargo.toml:9` 生产依赖
  `rhetsim-component-conformance`；`simulator/rhetsim-ip/src/lib.rs:18,692`
  在 IP install conformance gate 中使用 `Conformance`。
- `tests/rhetsim-component-conformance/Cargo.toml:10` 依赖
  `rhetsim-realizer`。
- `scripts/check-layer-deps.sh:95-104` 只 forbid simulator → `components`/
  `entry`，未 forbid `tests`。

### 3. [中高] 确定性契约在源码中自相矛盾

- `components/cpu/rhetsim-cpu-x86/src/lib.rs:51,72` 的
  `ModelDesc::new("kvm", FidelityLevel::Functional)` 默认
  `deterministic: true`（`foundation/rhetsim-kit/src/class.rs:115-121`），
  与 HostDriven/observed、`docs/design/evidence.md:127-129` 冲突。
- `simulator/rhetsim-control/src/metrics.rs:364-373` 直接消费该字段，模型
  不存在时也默认 `true`。
- `entry/rhetsim-cli/src/monitor.rs:523-540` 的 `replayable` 只排除 KVM
  与 `--mttcg` flag，未检查 manifest 的 `execution.local = "free_running"`；
  而 contract 中 FreeRunning 是 best-effort、不承诺全局 digest。
- RISC-V/ARM CPU ComponentClass 没有显式 `ModelDesc`，`model_for()` 返回
  `None`，放大“缺省确定性”的问题。

### 4. [中] 旧迁移痕迹与占位 API

- 20 个 crate 导出空 `pub fn register() {}`（如
  `components/cache/rhetsim-cache/src/lib.rs:62`、
  `components/io/rhetsim-io-dma/src/lib.rs:11`、
  `components/cpu/rhetsim-cpu-riscv/src/lib.rs:28`），实际注册已由
  `linkme`/`register_component!` 完成。
- `rhetsim-cache`、`rhetsim-io-dma` 未 ComponentClass 化，不在
  `rhetsim-builtin` 锚点依赖中；`DmaEngine` 仅测试直接构造。
- `ComponentSource::Legacy` 保留在 `foundation/rhetsim-kit/src/class.rs:195`，
  源码无使用点。
- `components/accel/rhetsim-accel-kpu/src/bin/kpu-vm-run.rs` 是维护工具二进制
  却放在组件 crate 内。
- `simulator/rhetsim-manifest/src/realize/` 实际包含 expander/validator/
  loader/composite，不是 Realizer；manifest 已不依赖 realizer，模块名有误导。

### 5. [中] 关键不变量与 KVM 测试自动化覆盖弱于文档

- `docs/design/simulator-control-flow.md:153-164` 声称 CI/门禁有 grep 与
  来源等价检查；实际只有 `scripts/lib/check_5a_invariants.py`，仅在
  `scripts/tests/5a-closeout.sh:117` 调用，不在常规 CI。
- 脚本的机器名正则仅 `"(x86-kvm|k230|virt)"`
  （`check_5a_invariants.py:27`），不覆盖 `canmv-k230`/`riscv-virt`/
  `visionfive2`；也无 quick/manifest/scenario 来源等价、backend 选择等检查。
- x86 KVM 测试在 `/dev/kvm` 不可用时直接 `return` 跳过
  （`tests/cli/x86_kvm.rs:37-40` 等 20 处），普通 `cargo test --workspace`
  表现为通过；KVM 专用 workflow 在 dev-platform 是 opt-in 自托管 runner。

### 6. [中] 超大热点源文件

按生产代码粗估（排除尾部 `#[cfg(test)]`）：

| 文件 | 约生产行数 | 问题 |
|---|---:|---|
| `components/cpu/rhetsim-cpu-riscv/src/cpu.rs` | ~5,900（总 10,152） | 解释器/状态/CSR/向量/快照同文件 |
| `components/accel/rhetsim-kpu-model-api/src/isa.rs` | ~3,333 | ISA 定义单文件 |
| `simulator/rhetsim-manifest/src/realize/validator.rs` | ~2,699 | 巨型校验器 |
| `components/cpu/rhetsim-cpu-riscv/src/frontend/jit.rs` | ~2,668 | JIT codegen |
| `components/cpu/rhetsim-cpu-x86/src/kvm.rs` | ~2,494 | KVM host/vCPU/run loop/映射 |
| `entry/rhetsim-cli/src/boot/platform.rs` | ~2,276 | boot runtime/hooks/console/MTTCG |
| `foundation/rhetsim-pci/src/lib.rs` | ~2,096 | PCI 契约/配置/root complex |
| `simulator/rhetsim-realizer/src/realizer.rs` | ~1,806 | Realizer/Platform/构建 |
| `simulator/rhetsim-control/src/session.rs` | ~1,587 | Session 状态机/命令/evidence |

建议按职责拆内部模块，保持公开 API 不变。

### 7. [低] API 与错误处理卫生

- 生产源码约 160 处 `.unwrap()`、268 处 `.expect()`（粗略静态计数，大量为
  锁毒化处理）；GICv3、virtio-console 等外设有较多直接 unwrap。一次 panic
  可能退出整个模拟器，建议统一锁错误/poison 处理策略。
- `unsafe` 约 229 处，集中在 `foundation/rhetsim-plugin-host`（57）、
  `rhetsim-plugin-abi`（27）、`rhetsim-plugin`（26）、CPU JIT/KVM、
  DRAM、virtio-net；约 46 条 `SAFETY` 注释，整体边界可辨认，但插件
  host/ABI 是最应优先补安全契约测试的区域。
- `#[allow(clippy::too_many_arguments)]` 广泛出现在 `boot/platform.rs`、
  `realizer.rs`、`execute.rs`、`jit.rs`、`replay.rs`，建议部分内部函数
  改为 context struct。
- `rhetsim_kit::rhetsim_core::...` 嵌套路径源码出现约 489 次，kit 的
  re-export/API ergonomics 可再整理。
- `docs/architecture/ip-model.md:116,188`、`platform-model.md:175` 仍写
  `ComponentRegistry`/`ComponentDesc`/`list-kinds`，实际类型为
  `ComponentCatalog`/`ComponentDescriptor`。

## 建议收敛顺序

1. 统一/正式划分 RISC-V boot runtime 与 control `free_running`；修复
   `rhetsim-ip → conformance` 层泄漏并收紧 `check-layer-deps.sh`；修正
   `ModelGuarantees`/`replayable`/metrics canonical。
2. 清理空 `register()`、未用 `ComponentSource::Legacy`、`cache`/`io-dma`
   占位；迁移 `kpu-vm-run` 到 `tools/`；重命名 manifest 的 `realize` 模块。
3. 把 control-flow 不变量与来源等价检查接入常规 CI；增加组件注册/
   exactly-once 链接检查；让 KVM 集成测试在 KVM runner 成为必跑门禁。
4. 拆分超大热点文件（`boot/platform.rs`、`riscv/cpu.rs`、`validator.rs`、
   `x86/kvm.rs` 优先）。

相关：[[post-review-work-plan-2026-12-17]]、[[code-architecture-review-2026-12-17]]、[[architecture-plan-review]]、
[[rhetsim-framework-review]]、[[declarative-convergence]]、
[[machine-profile]]、[[layer-gate-docs]]。
