# RhetSim 模拟器积木架构与组件可插拔评审报告（2026-12-22）

> 状态：评审记录 · 2026-12-22
>
> 评审基准：`rhetsim` @ `72cc7fb067ebacf132299cb2f962a9b71c4e498f`
> （dev-platform `docs`/`env/versions.toml` 当前 pin，与检出 HEAD 一致）；
> dev-platform @ `7dd1799`。
>
> 范围：模拟器源码的积木架构、组件可插拔、插件/IP 边界与架构计划
> （`PLAN-REL` / `PLAN-MASTER` / 子项目计划）的对照。未特殊说明时源码
> 路径相对 `repos/rhetsim/`，计划/文档路径相对 `rhetsim-dev-platform/`。
>
> 方法：源码与架构文档静态阅读；实际运行四套架构/依赖门禁：
> `check-layer-deps.sh`（61 checked / 69 workspace packages ok）、
> `check-component-deps.sh`（36 crates ok）、`check-arch-contracts.py`
> （architecture contracts OK）、`check-doc-crates.py`（doc crate lists OK）。
> 本次为只读架构评审，未修改源码，未运行 `cargo test --workspace`。
>
> 关联：上一轮源码评审
> [`2026-12-22-simulator-review.md`](2026-12-22-simulator-review.md)；
> 规划与计划 [`../plans/roadmap.md`](../plans/roadmap.md)、
> [`../plans/master-plan.md`](../plans/master-plan.md)、
> [`../plans/decisions.md`](../plans/decisions.md)。

## 1. 总体判断

**积木底座和分层纪律已经比较扎实，运行时
`ComponentClass → ComponentCatalog → Realizer` 主链路成立；但“组件即插件
即 IP、运行时可插拔”目前只对启动时加载的简单 MMIO/IRQ/DMA 设备成立。**

具体说：

- 分层依赖、`Unit` 生命周期窄接口、类型化 `CapabilityTable`、A1 模型证据
  门禁、`ComponentClass` 元数据与 conformance harness 都已形成真实契约，
  不是文档概念。
- 动态插件 ABI v1 的边界防御成色高；上一轮评审 §3.3 的三个插件边界问题
  （class 表 stride 无上界、`RhUnitOpsV1` 裸函数指针、角色集合三处漂移）
  在当前 pin 已确认修复。
- 但以下关键接缝尚未闭合：
  1. 控制面 Session `ip load/unload` 只改元数据，不进入运行时 catalog，
     live 计数还是启动时快照；
  2. 外部插件 DMA 直接走域内 `MemBus`，绕过 `DmaPort` /
     `TranslationDomain` 契约；
  3. 外部 IP 无法提供 `SystemDescriber` / `ComponentBehavior` / 非功能
     `ModelDesc`，且 v1 只有响应式 MMIO 操作，无法承担需要 DT/ACPI
     描述、定时/异步完成或解析时序模型的真实 IP；
  4. 快速机器预设、内嵌平台表和 K230 profile 组合仍是 Rust 代码耦合，
     manifest 架构归一化也不接受 `aarch64`。

## 2. 做得好的地方

### 2.1 分层与依赖方向有真实门禁

- `entry/rhetsim-cli` 不直接依赖 components，只依赖 foundation、
  simulator 与 `rhetsim-builtin` 组合根
  （`entry/rhetsim-cli/Cargo.toml:18-32`）。
- `rhetsim-builtin` 用 `pub use` 锚点 + `linkme` 自注册，组件 crate 无需
  提供手工 `register()` 函数（`entry/rhetsim-builtin/src/lib.rs:10-37`）。
- `check-layer-deps.sh` / `check-component-deps.sh` 基于真实 Cargo
  metadata，覆盖 foundation/simulator/components/entry/tools 与组件
  class/model/model-api/support 角色，并带 negative self-test。

### 2.2 `Unit` 与 `CapabilityTable` 契约收敛干净

- `Unit` 只保留身份和生命周期 9 个方法
  （`foundation/rhetsim-core/src/unit.rs:369-412`），`UNIT-001`/`UNIT-002`
  棘轮禁止把能力方法加回 `impl Unit`。
- 能力通过 `unit_capabilities!` 注册到类型化 `CapabilityTable`，
  `UnitCaps::of(&dyn Unit)` 从注册视图派生
  （`foundation/rhetsim-core/src/capability.rs`）。
- `RealizeCtx` 提供的是泛化视图：`mem_bus`、`dma_ports`、
  `translation_domains`、`irq_domains`、`irq_router`、`registry`、
  `shared_providers`、`shared_timers`、`world`
  （`foundation/rhetsim-core/src/unit.rs:78-104`），没有把具体加速器类型
  塞进核心。
- `check-arch-contracts.py` 对 platform/CLI 层的具体 kind 字面量、架构
  dispatch、类型逃逸和 `Unit` API 增长都有静态规则。

### 2.3 `ComponentClass` 元数据与 A1 证据门禁统一

- `ComponentClassBuilder::build` 统一执行 `check_behavior` + `check_models`
  （`foundation/rhetsim-kit/src/class.rs:1089-1250`）。
- `ComponentCatalog::builtin()` 合并 `MODEL_PROVIDERS` 后再次执行
  `check_models`，防止 model provider 注入后形成“声明高 fidelity 但无模型
  证据”的空壳（`foundation/rhetsim-kit/src/catalog.rs`）。
- `ComponentBehavior` 把 boot requirements、system description、attach
  role、companions、memory semantics、model family 声明化
  （`foundation/rhetsim-kit/src/behavior.rs`），让 generic 层尽量不匹配
  kind 字符串。
- conformance harness 自动覆盖 metadata/models/config/realize/reset/
  unrealize/fidelity/multi-instance/cross-model
  （`simulator/rhetsim-component-conformance/src/conformance.rs:82-118`）。

### 2.4 插件 ABI v1 的边界防御质量高

- `RhUnitOpsV1` 使用 `Option<fn>` 表示可选/必填回调，避免 C 插件 NULL
  函数指针变成宿主 UB（`foundation/rhetsim-plugin-abi/src/lib.rs:482-527`）。
- loader 有 `MAX_PLUGIN_CLASSES`、class stride 上限、总表范围与
  `isize::MAX` 校验（`foundation/rhetsim-plugin-host/src/loader.rs:17,172-205`）。
- host 回调通过 live `HostEnv` registry 解析 opaque userdata，不直接解引用
  插件提供的指针；error buffer 只写 host 当前线程安装的 buffer
  （`foundation/rhetsim-plugin-host/src/host.rs`）。
- C 头与 Rust 常量的角色/能力/错误码有逐项一致性测试
  （`tests/unit/rhetsim-plugin-abi/tests.rs:339-405`）；有 C/Rust 插件模板、
  panic 隔离、静态/动态 timer class parity 测试
  （`tests/plugin/abi.rs`）。

### 2.5 架构文档总体诚实

- `rhetsim:docs/architecture/component-kit-abi.md` 明确写了 ABI v1 不含
  CPU/exec/boundary/composite/PCIe 和 `ComponentBehavior`，
  `rhetsim:docs/architecture/ip-model.md` §3.1 明确写了 v1 动态插件只能
  声明 `Functional`。这避免了把长期愿景直接写成现状。

## 3. 主要问题

### 3.1 P1：Session `ip load/unload` 只改元数据，未接入运行时 catalog 与 live 计数

- `IpLoadCommand` / `IpUnloadCommand` 只调用 `IpSession::load/unload` 并
  记录事件，没有修改任何组件 catalog
  （`simulator/rhetsim-control/src/ip_commands.rs:136-197`）。
- `Session` 与 IP 相关的字段只有 `ip: Option<IpSession>`，没有可变的组件
  注册表（`simulator/rhetsim-control/src/session.rs:245`）。
- 实际运行时使用的 catalog 是构建平台时传入的不可变
  `ComponentCatalog`，随后被包成 `Arc`
  （`simulator/rhetsim-control/src/execute/build.rs:56-64`、
  `simulator/rhetsim-control/src/execute/hotplug.rs:120`）；slot/component
  热插拔也使用这份 `Arc`。
- `IpSession::load` 只是把 `LoadedIp` push 进 `self.loaded`
  （`simulator/rhetsim-ip/src/session.rs:113-161`）；`IpSession::unload`
  的 busy 判断使用构造时传入的 `live_kinds` 快照
  （`simulator/rhetsim-ip/src/session.rs:20,197`），快照在
  `prepare_ip_session` 中于会话开始时生成一次
  （`entry/rhetsim-cli/src/monitor/metadata.rs:23-35`），之后不随 hotplug
  更新。
- 启动时 `--plugin`/`--ip` 的类来自进程级 `OnceLock<ProcessIps>`
  （`entry/rhetsim-cli/src/composition/plugins.rs:25-56`）；`catalog()` 每次
  重建只插入这批启动类（`entry/rhetsim-cli/src/composition/catalog.rs:40-62`）。

影响：

- 运行中 `ip load` 返回成功，但类不会进入当前 Session 的 catalog，
  `component add` / slot plug / 后续拓扑变更无法选择它；
- 运行中新增实例后，`ip unload` 可能按旧 `live_kinds` 放行；但预加载 IP
  被 Session unload 后，进程级 `STATE` 仍持有它，catalog 也仍然认识它的
  kind；
- `tests/cli/ip.rs:340-430` 只验证返回值、事件与 evidence，没有验证
  “load 后实例化”或“有活跃实例时 unload 被拒绝”。

文档契约与之不符：`rhetsim:docs/architecture/ip-model.md:94,160` 写 load
是把 IP 注册进 `ComponentCatalog`；`rhetsim:docs/architecture/component-kit-abi.md:245-247`
写 `ip load/unload` 改变当前 Session registry，且 live unit 时拒绝 unload
（`busy`）。

**建议**：Session 持有可更新的 catalog 视图（例如
`Arc<RwLock<ComponentCatalog>>` 或 Session overlay，由 realizer/hotplug/
slot 共享）；unload 时实时查询运行时 kind 实例数；补“运行中 load → 组件
实例化 → unload busy → 移除实例 → unload 成功”的端到端测试。

### 3.2 P1：动态插件 DMA 绕过 DmaPort / TranslationDomain，角色不约束 DMA

- `RhHostUnitV1` 只提供原始 `dma_read(addr, ...)` / `dma_write(addr, ...)`
  回调（`foundation/rhetsim-plugin-abi/src/lib.rs:434-476`），没有 DmaPort、
  TranslationDomain、stream 或带翻译的 `GuestMem` 句柄。
- `PluginUnit::realize` 保存 `ctx.mem_bus`（域内直接 MemBus）
  （`foundation/rhetsim-plugin-host/src/unit.rs:245-262`），未使用
  `RealizeCtx.dma_ports` / `translation_domains`。
- host 的 `host_dma_read/write` 直接调用
  `bus.read_bytes/write_bytes(addr, ..., env.world)`
  （`foundation/rhetsim-plugin-host/src/host.rs:220-312`）。`env.world` 是域
  security world，只做 world 级检查，不做 TranslationDomain 的 IOVA 翻译
  与 stream 权限检查。
- `DMA_INITIATOR` 只是 class descriptor 的展示角色；host DMA callback 对
  所有插件 unit 开放，不检查角色。`tests/plugin/abi.rs:126` 的 DMA 测试只
  在 TestPlatform 直接 RAM 上做 copy，没有 IOMMU boundary 场景。

文档契约要求跨域 DMA/设备 DMA 经 `DmaPort` / `TranslationDomain`
（`rhetsim:docs/architecture/domain-execution-boundary-contract.md:33,217`；
`rhetsim:docs/design/memory-dma-iommu.md:134`）。`rhetsim:docs/design/security.md:223-225`
承认插件是受信任 native 代码，但这不能消除“静态/动态同契约”和 IOMMU
隔离语义上的缺口。

**建议**（二选一并写进契约）：

1. ABI v2（或 v1 追加可选回调）为插件提供 DmaPort / translation-domain
   绑定接口，由 host 在 `realize` 时按所属 boundary 注入；未声明
   `DMA_INITIATOR` 的类拒绝 DMA；补 IOMMU/security world 下的静态-动态
   parity 测试；或
2. 明确 v1 插件 DMA 只支持无 TranslationDomain 的 identity/root 域，并在
   realize 时对存在 DmaPort/TranslationDomain 的域直接拒绝带 DMA 角色的
   插件，避免静默绕过。

### 3.3 P1：外部 IP 无法完整参与真实平台启动与模型语义

文档在 ABI §3 已承认部分限制，但产品成功标准和顶层计划尚未反映其影响。

- 插件转换器构造 `ComponentClass` 时只设置
  kind/category/version/roles/caps/fidelities/singleton/source/profiles/
  config_validator/unit_factory/schema
  （`foundation/rhetsim-plugin-host/src/class.rs:273-292`），没有设置
  `behavior`、`system_describer`、`models`。
- ABI v1 支持角色仅 MMIO device、IRQ source、DMA initiator、memory，caps
  仅 addressable、IRQ source
  （`foundation/rhetsim-plugin-abi/src/lib.rs:111-137`）。插件不能是 IRQ
  sink/provider、timer source、console、shutdown sink、boot protocol、
  system describer、composite、executable 或 timing model。
- 生成 DT/ACPI 只调用带 `system_describer` factory 的 class；没有 factory
  的插件 unit 直接跳过，没有通用 fallback 节点
  （`simulator/rhetsim-realizer/src/system_desc.rs:74-101`；
  `simulator/rhetsim-realizer/src/boot_prepare.rs:303` 同样走 describer
  overlay）。因此外部 IP 即使 MMIO/IRQ 正常，guest Linux/OVMF 也无法通过
  生成的 DT/ACPI 发现它。
- ABI v1 的 unit vtable 只有 create/destroy/validate/realize/reset/
  mmio_read/write/mmio_size（`foundation/rhetsim-plugin-abi/src/lib.rs:482-527`），
  没有 tick/定时调度/异步完成回调，也没有
  quiesce/unrealize/shutdown/power/snapshot。`tests/fixtures/plugin-timer/src/lib.rs`
  与 `tests/plugin/abi.rs:16-52` 的 timer 只在 MMIO 读时同步 IRQ，时钟推进
  后不读状态就不会主动拉 IRQ——不能替代真实的自动到期定时器。
- 动态插件没有 `ModelDesc` / `ModelEvidence` 字段，只能声明 Functional；
  GPGPU/DPU/Corundum 这类需要解析时序模型的 IP 无法以动态插件交付。

这与 `rhetsim:docs/architecture/platform-model.md:17` 的成功标准（“一个
crate/IP 包，不改核心/CLI，conformance 通过”）以及
`docs/plans/master-plan.md:36` 的“共性底座 ✅ Component Kit/插件/IP”存在
口径差距。更准确的现状是：**内置 ComponentClass 能力完整；外部 ABI v1
仅支持显式 manifest 中的简单响应式设备。**

**建议**：在 `REL-M0` 明确并冻结 IP 边界决策：

- 若首发期 DPU/GPGPU/Corundum/CPU 都作为内置参考模型交付，就在计划与
  文档中明确“v1 外部 IP 仅限简单设备”，把 ABI v2 单列后续工作流；
- 若外部 IP 生态是首发目标，ABI v2 至少需要覆盖
  `SystemDescriber`/`ComponentBehavior`、`ModelDesc`/evidence/metrics、
  DmaPort/IOMMU、时间/异步完成，以及 PCIe endpoint/composite/executable
  中的必要部分，不能仅停留在“留待后续”。

### 3.4 P2：机器/平台 quick 预设与 profile 组合仍代码耦合；manifest 不支持 `aarch64`

执行期 realizer 是通用的，但“声明式机器配置”目前只覆盖执行期；扩展点
和组合根仍依赖 Rust 代码：

- `simulator/rhetsim-control/src/builtin_presets.rs` 共 882 行，包含大量
  具体 kind 字面量和机器特定构造逻辑：RISC-V CPU/DRAM/PLIC 识别
  （`:255,304-460,501,540`）、x86 服务/CPU 配置（`:658-676`）、
  virtio-pci/DPU 条件拼接（`:695-815`）、PCI IRQ wiring（`:842` 起）。
- `Overrides.x86` 挂了 12 个 `riscv_soc_*` 字段
  （`simulator/rhetsim-control/src/request.rs:227-283`）；DPU Gen1 布局
  调整很可能需要改共享请求结构体和 `build_x86_manifest`。
- 架构门禁把 `builtin_presets.rs` 明确列入 ARCH-001 排除名单
  （`scripts/check-arch-contracts.py:34-36`），这部分 kind 硬编码不会被
  静态检查发现。
- `entry/rhetsim-builtin/src/profile.rs:15-41,97-98` 直接 downcast 到
  `rhetsim_kpu_k230_perf::PerfSnapshot` /
  `rhetsim_ai2d_k230_perf::PerfSnapshot`，`profile_composers()` 硬编码返回
  `PipelineComposer`；ARCH-005 的 roots 不包含 `entry/rhetsim-builtin`
  （`scripts/check-arch-contracts.py:66`）。`rhetsim:docs/architecture/layering.md:160`
  “entry 不引用具体加速器/性能模型类型”的表述过于绝对（至少
  `rhetsim-builtin` 不是）。
- `embedded_platforms.rs` 是编译期表，CPU 平台只有
  riscv-virt/canmv-k230/visionfive2/c908/x86-kvm，设备只有 sapphire/hetero
  （`simulator/rhetsim-manifest/src/data/embedded_platforms.rs:40-104`）；
  `normalize_arch` / `supported_arches` 只接受 `riscv64`、`x86_64`
  （`:149-174`），`layers.rs:309-316` 会直接拒绝 `arch = "aarch64"`。
  ARM CPU 组件和 ARM flat-manifest 测试存在（如
  `tests/cli/arm_linux_boot.rs:112`），但 ARM 平台声明路径走不通。
- RISC-V quick machine 也是 `RISCV_PROVIDERS` 固定 3 项
  （`builtin_presets.rs:47-60`），新增 Spinel 或 ARM M6g quick machine 都
  需要改 Rust 代码。

**建议**：

- 把 quick provider 的预设/选项降为声明式 overlay（或可注册 provider），
  让机器 topology 回到 manifest 数据，`builtin_presets.rs` 只保留通用
  字段覆盖；
- 让 `ProfileComposer` 走自注册（linkme/registry）或由组件 capability
  暴露，避免 builtin 直接 downcast 具体模型类型；
- 把 `aarch64` 的 `normalize_arch` / `supported_arches` / embedded platform
  表扩展显式写入 `PLAN-ARM-M6G`（当前计划写了
  `platforms/cpu/server/m6g-metal/`，但未列出 manifest 架构归一化与
  embedded platform 表的改动）；Spinel 同样需要有平台声明入口；
- 为 `builtin_presets.rs` 与 `profile.rs` 加“只允许数据/薄胶水”的行数或
  内容限制，避免例外长期变成第二套平台逻辑。

### 3.5 P2：Config schema 校验文档与代码不一致

- `rhetsim:docs/architecture/component-kit-abi.md:76,175-176` 写的是
  “host 先按 `RhClassDescV1` 中声明的 schema 校验 JSON，再把 config bytes
  传给 create/validate_config”。
- 实际代码中 `ComponentClass::validate_config_value` 只调用
  `config_validator` 或内置 validator（`foundation/rhetsim-kit/src/class.rs:695-706`）；
  插件转换器只在插件提供 `validate_config` 回调时调用它，没有
  `validate_config` 时任何 JSON object 都直接返回成功
  （`foundation/rhetsim-plugin-host/src/class.rs:332-343`）。`schema` 仅被
  解析成 JSON object 存进 `schema_json`；host 没有 draft-07 schema
  validator，`--plugin` 加载路径也不跑 conformance。
- `check_config` 只做一次针对 `additionalProperties == false` 的未知字段
  探测（`foundation/rhetsim-kit/src/conformance.rs:872-887`）；它能拦住
  `ip install` 中 schema 严格但缺少 validator 的包，但拦不住 `--plugin`
  直接加载的同类插件。

**建议**：要么在 host 补真正的 JSON Schema 校验器（或在 schema 与
`validate_config` 缺失时在 loader 拒绝），要么把文档改成“schema 用于
工具/发现，实际校验依赖 `validate_config`；未提供时 host 只保证 object
形态”，并补对应负向测试。

### 3.6 P2：Conformance 覆盖不均，内置组件证据门槛反而不如外部 IP

- 当前有 51 处 `register_component!` 注册点（32 个文件），但共享
  conformance 套件只有 8 个内置 class 使用：UART、DMA、cpu-riscv、
  cpu-arm、PLIC、NPU、perf-KPU、perf-AI2D
  （`tests/components/*/conformance.rs`）。
- virtio 各设备、GICv3、CLINT、memory 类、bus-pci、DPU、GPGPU、K230
  系列、media、SDHCI 等没有走 `Conformance` harness（可能有各自模块测试，
  但没有统一的 metadata/models/config/realize/reset/unrealize/fidelity/
  multi-instance 证据）。
- 外部 IP 的 `ip install` 必须通过 `Conformance` + digest 门禁
  （`simulator/rhetsim-ip/src/conformance.rs`），而内置组件没有 CI 要求
  “每个注册的 class 必须有 conformance 套件或显式 waiver”。

**建议**：加 CI inventory 门禁：扫描 `register_component!` 的 kind 与
conformance 覆盖，要求新增 class 至少接入自动用例或加入显式豁免清单；
优先补 GPGPU、DPU、virtio、GICv3、CLINT、memory、bus-pci。这样
`rhetsim:docs/architecture/ip-model.md:196-203` 的“内置与外部同一套
conformance 路径”才不只是结构同构。

### 3.7 P3：进程级插件状态与 unload 语义残留

- `composition/plugins.rs` 的 `OnceLock<ProcessIps>` 只允许初始化一次，
  重复调用返回 “already initialized”
  （`entry/rhetsim-cli/src/composition/plugins.rs:25-56`）；
  `EXTRA_CLASSES` 也是进程级 `OnceLock`
  （`entry/rhetsim-cli/src/composition/catalog.rs:12-16`）。
- 启动时 `--plugin`/`--ip` 的 `LoadedPlugin`/`LoadedIp` 永久保存在
  `STATE` 中，没有 CLI 卸载路径；`ip unload` 也不会释放 `STATE.ips` 的
  `Arc`，因此 `rhetsim:docs/architecture/component-kit-abi.md:97-99` 的
  “最后一个 `Arc<PluginLibrary>` 释放时 `dlclose`”对启动期加载的插件
  不成立。
- 对单进程 CLI 一次运行可以接受，但会限制测试复用、SDK 内嵌多场景以及
  后续多实例 daemon。至少应在文档中明确启动插件是进程生命周期，或提供
  session-scoped 动态注册表/可重置的 composition context。

### 3.8 P3：文档与计划口径漂移

- `repos/rhetsim/docs/INDEX.md:66-68` 仍把“路线图与计划”指向
  `rhetsim-dev-platform:docs/status/roadmap.md`，没有指向本轮建立的
  `docs/plans/{roadmap,master-plan,decisions,projects/*}`；模拟器文档中也
  尚未出现 `PLAN-REL`、`REL-M*`、`PLAN-GPGPU` 等引用。
- `docs/plans/master-plan.md:36` 把“Component Kit/插件/IP”整体标为 ✅，
  建议拆分：
  - ✅ Component Kit / 内置 ComponentClass / starter 插件 ABI v1（简单设备）
  - ◐ 运行时 Session IP 注册（当前只记录元数据）
  - ✗ 外部 IP 的 DT/ACPI、ModelDesc/evidence、DmaPort/IOMMU、
    composite/PCIe/CPU ABI
- `PLAN-ARM-M6G` 的 `ARM-S0`–`ARM-S6` 与当前 ARM CPU 状态基本吻合，但需
  把 manifest `arch` 归一化、`supported_arches`、embedded platform 表和
  quick provider 扩展列入 `ARM-S1`/`ARM-S4` 交付物；否则
  `arch = "aarch64"` 会在 manifest 层直接失败。
- 上一轮评审 §3.7 标为 🔍 的 `embedded_platforms.rs`/组合根相关结构项，
  与本次发现的扩展性问题同源，可在后续计划中合并处理。

## 4. 与架构计划/发布计划的对照

| 计划项 | 对照结论 |
|---|---|
| `PLAN-REL` 6 场景 / `PLAN-MASTER` 基线 | 场景 3/4/5/6 的源码现状描述总体准确；但“共性底座 ✅ Component Kit/插件/IP”偏乐观，应拆分表述 |
| `REL-M0` 契约冻结 | 建议增加两个明确出口：① Session IP 注册表与 live 计数契约；② ABI v2 边界决策（哪些首发 IP 必须外部化） |
| `REL-M2`/`REL-M3` Corundum/DPU | 现有内置 composite/Rust factory 路线可行；但 `build_x86_manifest` 的 DPU 快速模式拼接与新布局强耦合，DPU Gen1 三 function 布局需同步决定是否把 quick preset 重构为声明式 overlay |
| `REL-M4` GPGPU | 当前 GPGPU 是内置 `Executable` 组件（只有 execution/transaction/metrics capabilities，`components/accel/rhetsim-gpgpu-hetero/src/lib.rs:133-141`），无 PCIe function、无 system describer；计划已识别这些缺口。需在 `DEC-001` 一并决定其是内置参考 IP 还是需要可插拔 IP 交付；后者需 ABI v2 |
| `REL-M6` ARM server | `PLAN-ARM-M6G` 已覆盖 OVMF/ACPI/fw_cfg/PSCI/ACPI describer；但需补 manifest `aarch64` 平台声明支持（当前 `embedded_platforms.rs:149-174` 直接拒绝）和平台发现/快速模式入口 |
| `REL-M7` Spinel | manifest 层 RISC-V 路径可用，但新增 `spinel` embedded platform / quick machine 仍要改 `embedded_platforms.rs` 与 `builtin_presets.rs`；建议延后 quick 预设，先以 scenario/manifest 文件方式交付 |
| `REL-M8` hardening | 建议把“所有注册组件 conformance 覆盖门禁 + schema 校验门禁 + arch allowlist 收敛”加入发布硬化 |

## 5. 建议优先级

1. **先修 P1-1（Session IP registry）**：改动集中在 `rhetsim-control` /
   `rhetsim-ip` / CLI composition，风险可控，修复后“运行时可插拔 IP”才
   真正成立。
2. **做 ABI 边界决策（P1-2 / P1-3）**：在 `REL-M0` 明确 v1 外部 IP 是否
   只支持 identity DMA、显式 manifest、无 DT/ACPI/模型证据的简单设备；
   如果首发要外部 IP 生态，单列 ABI v2 工作包，而不是在现有描述符上零散
   补丁。
3. **收平台扩展口（P2-1）**：把 ARM/Spinel 的 manifest 架构和平台声明支持
   补上，并逐步把 quick preset / profile composer 从 Rust 硬编码改成数据
   或注册项。
4. **补质量门（P2-2 / P2-3）**：schema 校验口径修正或实现；conformance
   覆盖 ratchet；让“内置组件”与“外部 IP”拥有同等证据门槛。

## 6. 说明

- 本次评审是只读源码/文档审阅，未修改模拟器源码；所有门禁运行结果基于
  评审时检出的 pin `72cc7fb0`。
- 上一轮 2026-12-22 源码评审
  [`2026-12-22-simulator-review.md`](2026-12-22-simulator-review.md)
  聚焦正确性、guest 可控崩溃/卡死、调度与资源上限；本报告聚焦积木架构、
  组件可插拔、插件/IP 边界与架构计划对齐，不重复其已收口问题。
