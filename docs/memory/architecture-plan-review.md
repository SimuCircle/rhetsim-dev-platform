---
name: architecture-plan-review
description: 2026-12-16 架构规划评审 + 源码核查 — 核心契约冻结正确；fidelity 证据义务/交叉校验/QoS/时钟粒度 A 组修正项；源码依赖方向/双注册表/per-machine adapter 对照
metadata:
  type: project
---

# 架构规划评审（2026-12-16）

**评审对象：** rhetSim 架构与设计文档：`rhetsim:docs/architecture/`
（`domain-execution-boundary-contract.md` frozen v1、`platform-model.md`、
`ip-model.md`、`layering.md`、`overview.md`）、
`rhetsim:docs/design/`（`simulator-control-flow.md`、`evidence.md`、
`hotplug.md`），以及 `docs/status/coverage.md`、`docs/reference/vision.md`
与 `docs/memory/plans/strategy.md`。

**参照实现：** `repos/rhetsim` @ `265e21a`（平台 pin，2026-12-16）。
**方法：** 静态审阅规划文档；§2 为源码核查——全 workspace 依赖图扫描
（含 workspace/path/dev 依赖分辨）+ 关键点对照。未重跑测试与 closeout。
**与 [[rhetsim-framework-review]] 的关系：** 该评审看实现状态
（双路径/组件链接等），本评审看规划本身——契约与设计是否完整、自洽，
并以源码核查验证文档与实现的一致性。

**结论：** 架构规划整体合理，核心抽象冻结得对，无需大改。但
"性能模型可替换"这条商业差异化（strategy 三大差异化之一）在架构上
欠债：fidelity 声明没有证据义务、功能/性能交叉校验没有契约、QoS/timing
契约缺失（A 组）。源码侧：依赖方向只有一处认账的例外（control→bus-pci），
控制流不变量在代码里真实成立；真正的问题是一处文档与代码的原则级矛盾
（machine-profile 原则 vs `composition/adapters/em1.rs` per-machine
adapter）和 core 内部契约/机制边界的未决。

## 1. 合理之处（确认成立）

1. **Domain/Scope/Boundary 三分是核心洞察。** 契约 I1"Domain 无执行"
   （组合与执行分离）是 QEMU 类工具从未想清楚的问题；12 条不变量用
   MUST/MUST NOT 冻结，I5（Boundary 恰好两侧、Fabric 建模为
   Domain+端口）避免了 N 侧边界的陷阱，I11 确定性优先。
2. **抽象用真实拓扑验证过。** 契约 §7 给出 5 个参考拓扑
   （DC-1/2/3、EM-1/2）的 Domain/Scope/Boundary 映射表——抽象是从
   真实用例反推的，不是臆造；§9 conformance 要求必须仅用契约表达并
   验证这 5 类用例。
3. **证据两层模型诚实且正确。** `evidence.md` 的 canonical/observed
   两层 timeline、digest 只覆盖确定性字段、`replayable` 标志——区分了
   "位级可复现"与"不变量可查"，没有假装 KVM host 时间也是确定性的。
4. **产品模型成熟。** `platform-model.md`：两类用户 +
   "软件用户默认路径不出现 plugin/ABI/registry/domain 这些词"的硬规则 +
   install/load/add 三段语义（insmod 类比）+ v1 非目标明确（不做
   daemon、不做商店、不做 CPU 热插拔、AI agent API 等控制面稳定后再做）。
   并主动承认"最大风险不是技术，是生态冷启动"。
5. **控制流不变量进 CI 且源码真实成立。** `simulator-control-flow.md`
   §6：公共流程禁止 machine 名字、禁止手写 argv 解析、设备构造必须经
   ComponentClass、后端选择只看 Manifest 声明。源码核查确认：生产代码
   无 machine 名字分支（quick.rs 中的 "x86-kvm" 全部在 `#[test]` 内）、
   Provider 是纯数据产出（`provider.rs` 注释与代码一致）、
   `execute.rs` 是唯一编排层、manifest 运行时依赖干净（组件依赖全部
   在 `[dev-dependencies]`）。
6. **hotplug 与冻结契约的交互已解决。** 契约 I9"热插拔另议"的坑由
   `hotplug.md` 填上（H2 语义：power off 停 scope/丢状态，unrealize
   只在物理 unplug；O1 container 持唯一强引用）。
7. **catalog 注册有测试防静默漏链。** `rhetsim-builtin` 的 31 个
   `pub use` linkme 锚 + 10+ 注册测试（模型族、composite、caps/roles），
   linkme "不链接即不注册"的机制被正确理解并测试覆盖。

## 2. 实现对照：源码核查（2026-12-16）

### 2.1 依赖方向扫描

规则：`entry→simulator+components→foundation`、`simulator→foundation`、
`components→foundation`。全 workspace 扫描（区分 dependencies/
dev-dependencies/workspace/path）结果：

- **唯一真违规（运行时）**：`rhetsim-control → rhetsim-bus-pci`
  （simulator→components）。`layering.md` §2 明确认账（"使用 PCI
  host/slot 契约类型处理 hotplug，后续可再抽象到 foundation 契约"），
  代码证据：`execute.rs` 直接 `use rhetsim_bus_pci::...`。
- **组件间依赖三类，需成文区分**：
  - Composite 展开（`accel-dpu` → 8 个组件、`composite-npu` →
    sram/npu、`hotplug-virtio-pci` → pci/virtio-*）：结构性合理——
    Composite 必然依赖其组装物，但 layering.md 未成文此规则。
  - 协议族/配对（`virtio-*` → virtio、`virtio-*` → bus-pci、
    `perf-kpu` → accel-kpu、`io-sdhci` → disk-image）：合理。
  - CPU 携带机器装配（`cpu-arm` → gicv3+mem-dram、`cpu-x86` →
    bus-pci+virtio）：存疑。riscv 的 mem-dram 仅测试用（
    `cpu.rs:5928` 在 `#[test]` 内，干净）；arm 硬连线 GIC 按 CK 哲学
    应改为 manifest 组合；x86 的 pci/virtio 依赖是声明式重构
    （`265e21a` 系列）正要移除的对象。
- **测试夹具进产品**：`cli → rhetsim-cpu-mock`（`composition/
  catalog.rs` 有注释自认妥协）；`rhetsim-test → cli`（layering §6 已
  承认，共享 frontend 库）。`manifest → 6 个组件` 疑点排除——全部在
  `[dev-dependencies]`。
- 组件 → `rhetsim-component-conformance` 均为 dev 依赖（conformance
  harness），符合 fixtures 设计。

### 2.2 双注册表与 CK 迁移中间态

- **31/36** 个组件 crate 已依赖 `rhetsim-kit` 并注册进
  `ComponentCatalog`；**28/36** 仍同时依赖 `rhetsim-core`。
- 两个注册表并存：core 的 `UnitRegistry`（`Arc<Mutex<Box<dyn
  Unit>>>`）与 component 的域作用域 registry（内部包着前者）；
  `execute.rs` 同时 import 两者。
- `component-deps-migrated.txt` 的"只依赖 component"标准仅 4 个达标
  （uart/npu/dram/plic）。
- 判断：**符合设计**——layering.md 规定 core 承载 Unit/MemBus/IRQ
  等契约，组件依赖这些契约正当；现状是"注册层迁移完成、运行基板仍
  留 core"的中间态，不是混乱。但 core 内部契约/机制边界未划清
  （见 §3 B 组与 §6）。

### 2.3 entry 机制量与文档矛盾

- `cli/src/boot/` 9 模块 + `composition/` 约 3k 行：child domain
  boot、BootSequencer 接线、执行 runner。`simulator-control-flow.md`
  §5 源码映射承认这是预期落点；`layering.md` §6 却说 CLI"不实现
  设备/执行引擎"——**两份文档对 entry 的厚度描述不一致**。
- **原则级矛盾**：`composition/adapters/em1.rs` 是 per-machine 运行时
  适配器——K230 的 little/big 域共享 DRAM/CLINT/PLIC，运行时无法作为
  独立机器执行，适配器把 authored 拓扑"折叠"回 K230 双核 boot。这与
  machine-profile 原则（"所有 machine 差异都是声明式配置，无
  per-machine handler"）直接矛盾，也是 A4（共享设备/时钟域粒度）的
  源码级实证：架构支持真正独立的域（DC-1），不支持共享设备的域
  （K230）。

### 2.4 链接纪律

- linkme 锚定机制正确且被理解透彻（builtin `lib.rs` 注释 + 注册测试）。
- 24 个组件同时被 builtin 与 cli 直接依赖——冗余无害（linkme 多重
  链接安全），但框架评审 R4 的"恰好链接一次 + 机械检查"未落地；
  `rhetsim-cache`、`rhetsim-io-dma` 两个组件未被任何 entry 链接，
  无脚本能发现此类静默缺口。

## 3. A 组：契约级缺口（决定商业差异化是否成立）

### A1（高）fidelity 声明缺"证据义务"

- **证据：** `ip-model.md` §3 的 fidelity 枚举含 `cycle_accurate`，但
  平台没有周期级基础设施；conformance 验证的是功能行为（realize/MMIO/
  IRQ/DMA/reset），**不验证性能声明的真实性**。`strategy.md` 自己写了
  "没有 RTL/硅后校准的性能模型只是'看起来像'"——架构里没有任何机制
  阻止"看起来像"。
- **影响：** "性能模型可替换"是三大差异化之一；没有证据义务，任何
  厂商都可以宣称 cycle_accurate 而无对拍数据，差异化退化为口号。
- **修正方向：** `ModelDesc` 的 guarantees 绑定证据类型（RTL 对拍数据、
  校准方法论、置信区间）；conformance 对性能声明做与功能行为同级的
  准入；fidelity 越高的声明，要求越重的证据。

### A2（高）功能/性能交叉校验没有契约

- **证据：** vision §5 承诺"功能/性能结果可交叉校验"，但全仓库文档
  没有定义校验什么、在哪比较、允许什么偏差。perf-kpu/perf-ai2d 等
  perf 组件已存在（机制有，契约无）。
- **影响：** 交叉校验是"可替换"的前提——没有它，把 functional 换成
  perf 模型就是赌命，用户在两种 fidelity 之间切换没有安全网。
- **修正方向：** 定义 cross-validation 契约：同一 manifest 下两种
  fidelity 的 canonical 事件序列比对（MMIO/IRQ/DMA 完成顺序）+ 声明式
  偏差包络 + checker 中的比较点。

### A3（中）QoS/timing 契约缺失

- **证据：** 契约 §5.3 的 `Qos` capability 只有一行名字（带宽/延迟/
  队列/仲裁）；coverage.md QoS 行全 `◐`；`docs/design/` 下无 timing/QoS
  设计文档。
- **影响：** 性能模型的生效机制就是 timing/QoS 注入——没有这个契约，
  每个 perf 模型都是 ad hoc 实现，A2 的交叉校验也无从落地。
- **修正方向：** 补 timing/QoS 设计：事件排序语义、延迟注入点、仲裁
  模型、与 TimingCoordinator/ClockDomain 的关系、fidelity 级别的默认
  参数。

### A4（中）时钟粒度需要明确（per-scope vs per-domain）

- **证据：** 契约 §3.2 Domain 的时钟引用是 `ClockDomainId`（由绑定的
  ExecutionScope 提供），§4.3 scope 拥有 ClockDomain 推进——即同一
  scope 内多域共享时钟。真实 SoC 同执行上下文混频是常态（MCU 100MHz
  + AP 1GHz）；coverage.md 记 EM-1 的 little/big 运行时折叠为 passive。
  **源码实证**：`entry/rhetsim-cli/src/composition/adapters/em1.rs`
  的运行时折叠正是这一限制的产物（§2.3）。
- **影响：** 异构建模的逼真度长期受限；共享设备/时钟的域只能用
  per-machine adapter 绕过，与 machine-profile 原则冲突。
- **修正方向：** 二选一并写进契约：支持 scope 内 per-domain
  ClockDomain（含比例关系）与共享设备域的通用组合规则，或明确冻结
  "v1 单 scope 单时钟、共享设备域走 adapter"并列入限制表（后者
  不推荐作为长期状态）。

## 4. B 组：设计级补强（按产品优先级）

### B1（最急）scenario 契约欠细化

- **证据：** `platform-model.md` §2 的 `scenario.toml` 标注"后续细化"。
  场景是五个用户可见词之一、产品主交付物——AI 平台的 agent 跑的就是
  场景；其**预期 marker**（demo/CI 判定"跑通了"的依据）是 AI 工作台
  核心循环的承重部分。
- **修正方向：** 提前定 schema：machine 引用 + boot + 参数 + 预期
  marker 判定规则 + 跨版本引用语义 + 证据里记录实际库版本的方式。

### B2（中）五层组合机制缺优先级单一事实源

- **证据：** 组合机制叠了五层：author/expanded manifest、layers
  （`manifest/src/data/layers.rs`）、embedded layered configs
  （`640cd80`）、machine→board→soc TOML 层次、scenario 包装。每层都有
  理由，但没有一份跨层覆盖优先级表和对应 validator 测试。
- **影响：** 组合爆炸式的 precedence bug；作者无法预知覆盖结果。
- **修正方向：** 一份 authoring model 文档：优先级表（scenario
  override vs board.toml vs embedded layer 谁赢）+ 每层组合的 validator
  测试。

### B3（低）Passive Domain 的升级路径未定义

- **证据：** 契约 §3.5 Passive 无 ExecutionScope、MUST NOT 含可执行
  Unit；EM-2 的 MCU 是 Passive，coverage.md 记"MCU 固件不在当前交付
  范围"。真实场景 MCU 要跑固件。
- **修正方向：** v1 可以不做，但规划应写明升级方向（mailbox 驱动执行
  或轻量 Local 后端）与限制。

### B4（低）叙事措辞与设计对齐

- **证据：** `overview.md` §1 写"每次运行产出确定性时间线、checker
  结果与可复现证据"——不带限定词；`evidence.md` 的两层模型是对的。
  KVM/HostDriven 跑出的证据是 observed + 不变量，不是位级可复现。
- **修正方向：** 营销/总览措辞对齐为"canonical timeline（确定性
  scope）"；非确定性 scope 的证据表述为 observed timeline +
  不变量检查。产品信任问题，说错一次客户记一次。

### B5（低）插件威胁模型写进 security doc

- **证据：** `ip-model.md` §3 诚实标注"v1 不做签名/在线分发；native
  插件是受信任的进程内代码"。但 `design/security.md` 未见明确威胁模型
  说明：panic 隔离 ≠ 安全隔离，插件 .so 可读宿主内存/文件。
- **修正方向：** security doc 写明 v1 插件威胁模型（受信代码，隔离只
  防崩溃不防恶意），防止用户对"IP 市场"安全性产生错误预期。

## 5. 已评审确认无需修正

- 双路径/双拓扑源：已收敛（`MachineKind` 与 entry `build_manifest` 已
  移除，quick 走 Provider，见 [[rhetsim-framework-review]] R1 的收口）。
- 热插拔与冻结契约的交互：`hotplug.md` 已定义（见 §1.6）。
- 确定性分级：`evidence.md` 两层 timeline 已覆盖 A 组以外的大部分
  证据语义。
- IP 包信任模型：v1 边界（本地库、无签名、受信进程内代码）划定合理，
  仅需 B5 的文档补强。
- 控制流不变量：源码核查确认生产代码成立（§2.1/§2.2）；
  manifest 对组件的依赖全部为 dev 依赖，运行时干净。
- control → bus-pci：`layering.md` §2 已认账，抽象时机并入 §6。

## 6. 优先级与建议动作

| 优先级 | 项 | 动作 |
|---|---|---|
| 1 | A1 fidelity 证据义务 | 扩展 ModelDesc + conformance，把性能声明纳入证据体系 |
| 2 | A2 交叉校验契约 | 定义 functional/perf canonical 事件比对 + 偏差包络 |
| 3 | A3 QoS/timing 契约 | 新增 `rhetsim:docs/design/timing-qos.md`，定义注入点与仲裁 |
| 4 | B1 scenario 契约 | 细化 scenario.toml schema 与预期 marker 判定 |
| 5 | A4 时钟/共享设备域 | 契约明确 per-domain clock 与共享设备域组合规则，或冻结限制表；决定 em1.rs 折叠机制的去向（提炼为通用能力或承认 v1 adapter） |
| 6 | B2 组合优先级 | authoring model 优先级表 + validator 测试 |
| 7 | 源码：control → bus-pci 抽象 | PciHost/slot 契约上移 foundation，simulator→components 违规归零 |
| 8 | 源码：文档对齐 | layering.md 与 control-flow.md 的 entry 职责描述统一（承认 boot/composition 是 entry 预期机制）；composite→leaf 依赖规则成文 |
| 9 | 源码：链接纪律 | "恰好一次"机械检查 + `cli → cpu-mock` 白名单；覆盖未链接组件（cache/io-dma）的发现 |
| 10 | 源码：core 契约/机制边界 | 划清 core 内部契约 vs 机制，决定 component-deps-migrated.txt 的最终判据 |
| 11 | B3/B4/B5 | Passive 升级路径说明；措辞对齐；插件威胁模型 |

其中 A1/A2/A3 相互依赖：A3 是机制基础，A2 定义比对语义，A1 定义
性能声明的准入——建议作为一个批次设计，而不是逐条打补丁。第 5 项
（A4/em1.rs）与第 7–10 项（源码收口）可并行推进。

## 7. 相关

**后续评审：** [[code-architecture-review-2026-12-17]]（基于当前代码
`e7ea136` 的对照评审，更新了本文 A/B 项与源码项的状态）。

[[rhetsim-framework-review]]（实现状态评审，本评审的互补）·
[[simulator-review]]（2026-12-07 旧基线）· [[platform-model]] ·
[[ip-model]] · [[architecture-work-plan]] · [[component-platform-vision]] ·
[[manifest-authoring-model]] · [[machine-profile]]（em1.rs 与之矛盾的
原则）
