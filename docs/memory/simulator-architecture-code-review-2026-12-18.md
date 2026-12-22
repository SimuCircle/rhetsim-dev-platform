---
name: simulator-architecture-code-review-2026-12-18
description: 2026-12-18 全仓架构+代码评审（rhetsim dev @ 5ad37f3、dev-platform @ 5724ed7）：CLI 单二进制迁移未收尾致测试/发布/门禁断裂；MemBus/DMA 安全边界未闭合；AI2D/NPU/SDHCI guest 可触发 panic/OOM；MTTCG fence_epoch 与冷 FENCE.I 丢 JIT 失效；A2/A3 运行时接线缺口与元数据迁移残余
metadata:
  type: project
---

# 模拟器架构与代码评审（2026-12-18，rhetsim 5ad37f3）

**评审对象：** `rhetsim` `dev` @ `5ad37f3`（dev-platform `main` @ `5724ed7`，即
"拉取 dev 平台和模拟器最新" 后的状态）。
**范围：** 全仓架构对照（`docs/architecture`、`docs/design`）+ 代码质量/
正确性/安全/测试门禁；另核查 dev-platform 侧集成、发布与门禁脚本。
**方法：** 只读静态评审（6 个并行深度分区 + 交叉核查）+ 实际运行门禁与
`cargo test --workspace`。除实际执行项外，结论均为当前源码与
`git diff a9d1f09..5ad37f3` 静态核查；未运行平台 boot / KVM 系统测试。
**基线/相关：** [[simulator-review-2026-12-18]]（`e16b6b6`）、
[[rhetsim-code-review-2026-12]]（`a9d1f09` 全仓代码评审）、
[[code-architecture-review-2026-12-17]]、[[source-review-2026-12-17]]、
[[post-review-work-plan-2026-12-18]]。

## 验证状态与规模

| 检查 | 结果 |
|---|---|
| `cargo fmt --check` | 通过 |
| `cargo clippy --workspace --all-targets -- -D warnings` | 通过 |
| `scripts/check-layer-deps.sh` + `--self-test` | 通过（23 checked / 69 packages） |
| `scripts/check-component-deps.sh` | 通过（36 crates） |
| dev-platform `check_5a_invariants.py` + `--self-test` | 通过（39 entry files；33 registration crates / 54 symbols；lock policy 扫描 345 files） |
| `./run.sh status check` | 通过 |
| `RHETSIM_REQUIRE_KVM=1 cargo test --workspace --no-fail-fast` | **失败**：228 目标中 227 通过、1 失败（`cli-subcommands::completion_generates_deterministic_shell_scripts`，7 通过/1 失败）；2 ignored；无 `RHETSIM_SKIP` 输出 |
| dev-platform `check_cli_ux_p0.py`（实际执行） | **失败**：`--help-all missing 'x86 manifest units'` |

生产源码规模（剥离顶部 `#[cfg(test)] mod` 块）：

| 指标 | 数值 |
|---|---:|
| 生产 `.rs` 文件 | 345 |
| 生产 LOC | 117,149 |
| `unsafe` token | 227（20 个文件；`SAFETY` 注释 46 处） |
| `.unwrap()` / `.expect(` | 71 / 133 |
| `panic!` / `unreachable!` | 11 / 10 |
| `todo!` / `unimplemented!` | 0 / 0 |
| `#[allow(clippy::too_many_arguments)]` | 37 |
| `rhetsim_kit::rhetsim_core::...` 嵌套路径 | ~47（step-10 已转换 480 处） |
| 最大生产文件 | `kpu-model-api/src/isa/table.rs` 3164、`foundation/rhetsim-pci/src/lib.rs` 2097、`cpu-riscv/src/cpu.rs` 1796、`accel-kpu/src/vm.rs` 1771、`cpu-x86/src/kvm.rs` 1393、`realizer/src/realizer.rs` 1371、`cpu-riscv/frontend/jit.rs` 1357、`cli/src/lib.rs` 1336、`cpu-riscv/frontend/jit/emit.rs` 1324 |

## 总体判断

**架构主干明显收敛，但本轮存在三类系统性问题：**

已成立的部分：

- 依赖方向门禁真实有效：零分层违规；`simulator` 生产依赖不指
  `components/entry/tests`；CLI 生产依赖只剩 foundation/simulator/
  `rhetsim-builtin`；`rhetsim-manifest` 不依赖 realizer。
- 组件注册 exactly-once 机制完整（linkme + builtin 锚点 + 运行时测试）；
  A1 主门禁落到 `ComponentClassBuilder::build` 与
  `ComponentCatalog::builtin()`，`--plugin`/`--ip` 不能声明无证据的非
  Functional 模型。
- 控制流路由基本收敛：quick/manifest/scenario 共享
  `run_document -> execute`；具体 machine 名只留在 provider 层。
- `3acce54` 抽出了共享 `FreeRunningSpec`/`build_free_running_scope`/
  `build_domain_lifecycle`，boot 与通用路径 scope/lifecycle 组装大幅合并；
  `ExecutionScope` 共享 handle 作为生命周期权威的主路径成立。
- 锁恢复 helpers、`--self-test`、KVM required-mode、`pit_timer` required
  失败、`replayable`/metrics 确定性声明、`simulator->tests` 层泄漏、热点
  拆分与 legacy API 删除均已落地。
- 组件注册/插件库生命周期/IP 包路径与 digest 校验、disk-image、
  PLIC/CLINT/GICv3 核心状态机、KVM 设备拆分等区域质量较好。

仍未闭合的核心问题：

1. **CLI 单二进制迁移（`5ad37f3` + dev-platform `43314a3`）未完成**：
   直接打断模拟器测试、`run.sh`、发布链和约 25 处 dev-platform
   门禁/发布路径引用。
2. **"MemBus 统一强制 world/权限" 未实现**：默认 checker Off/Warn 下只读
   写入仍执行；`read_bytes/write_bytes` 无 world 检查；DmaPort 只查起始
   PA 一次；多条设备 DMA 直连路径和插件 host API 绕过 IOMMU/world。
3. **存在 guest 可直接触发的 host panic / OOM / 越权**：AI2D 寄存器
   decode、NPU 描述符分配、SDHCI 越界、通用 virtio-pci 丢中断+绕过
   IOMMU、MTTCG `fence_epoch` 跨 slice 丢失、解释器冷 FENCE.I 不清 JIT。
4. **元数据驱动迁移只完成主干**：具体 kind fallback 表进入 policy-free
   foundation；作者 manifest 的通用 `execute` 路径仍用无 catalog 的
   `expand()`/`validate()`；DTB、boot_prepare、validator、
   manifest_overrides、free_running 仍有大量 kind 判断；v1 插件 ABI
   无法声明 `ComponentBehavior`。
5. **A2/A3 运行时接线“已接上但语义未闭合”**：多单元指标/model 折叠、
   canonical 事件对 KPU/AI2D 为空、Fail 模式不写 evidence；A3 失败 DMA
   计费、通用路径 adapter 时钟冻结、`strict_priority` 退化 FIFO、全历史
   重放 O(n²)/内存无界。
6. **锁 poisoning 策略与文档不一致**：DPU 9 处、CLI 2 处生产代码仍用
   `if let Ok(lock())`/`match lock()` 静默降级，而
   `check_5a_invariants.py` 正则漏掉这些写法，门禁报 clean。

## Critical 发现

### C1. CLI 单二进制迁移未完成：测试红、`run.sh` 坏、发布链与大量门禁脚本断

- `rhetsim:entry/rhetsim-cli/Cargo.toml:10-12` 只剩
  `[[bin]] name = "rhetsim"`；`5ad37f3` 删除了 `rhetsim-cli` bin target。
- 实际测试失败：`rhetsim:tests/cli/subcommands.rs:440-500` 的 completion
  测试断言 `rhetsim-cli`；`entry/rhetsim-cli/src/completion.rs:18-25,245`
  按 `argv[0]` 生成，实际输出已是 `rhetsim`，因此
  `cargo test --workspace` 失败。
- `rhetsim:run.sh:6,13` 仍 `BIN=target/release/rhetsim-cli`、
  `cargo build --release --bin rhetsim-cli`，直接失败。
- 文档/选项表冲突：`entry/rhetsim-cli/options.toml:21-24` 同一 usage 块
  前面写 `rhetsim`、后面写 `rhetsim-cli`；实际 `--help` 混合两种名字，
  `--version` 首行仍是 `rhetsim-cli 0.1.0`（`Binary::Cli.key()`，
  `entry/rhetsim-cli/src/cli/mod.rs:35-38`），completion 输出
  `rhetsim`；`README.md:117`、`docs/design/cli-ux.md:48`、
  `docs/guides/quick-mode*.md`、`templates/*/README.md` 仍称
  `rhetsim-cli` 兼容名可用（实际无该二进制）。
- dev-platform 残留 25 处旧可执行路径/资产名引用：
  - `dev-platform:scripts/package-rhetsim-release.sh:73-74` 只复制
    `$pkg/rhetsim`（且重复两次），但
    `scripts/lib/write_release_manifest.py:144-146` 强制要求
    `root/rhetsim-cli`（`SystemExit`）；
    `scripts/lib/verify_release_manifest.py:77,124-125` 仍要求
    name/文件为 `rhetsim-cli`；`scripts/tests/sdk-release.sh:130,185,234`
    仍按 `rhetsim-cli-$VERSION-$arch` 校验。
  - closeout/门禁脚本仍找 `debug/rhetsim-cli`：
    `a6-closeout.sh:76`、`a6-evidence.sh:39-45`、`a6-replay.sh:36`、
    `a6-multi-instance.sh:47`、`cli-ux-closeout.sh:125`、
    `a5-closeout.sh:74`、`5a-closeout.sh:49`、
    `cpu-mod-closeout.sh:49-50`、`a5-preflight.sh:38-42`、
    `boot-sequence.sh:34`、`a7-plugin-abi.sh:71`、`a7-ip-package.sh:67`、
    `a7-slot-resources.sh:68`、`a7-external-boundaries.sh:64`、
    `a7-dynamic-topology.sh:66`。
  - `dev-platform:scripts/instance-build.sh:57`（`--reuse-existing`）仍找
    `target/release/rhetsim-cli`；`build-all.sh:201-202`、
    `instance-build.sh:98-99` 重复安装同一 `rhetsim`。
- `cli-ux` golden 脚本本身也已漂移：实际运行
  `check_cli_ux_p0.py` 报 `--help-all missing 'x86 manifest units'`
  （`dev-platform:scripts/lib/check_cli_ux_p0.py:123` 期望旧标题）；CI
  不运行 closeout/golden 门禁。

### C2. 内存/DMA 安全边界（world/只读属性/IOMMU）未按文档统一强制

文档承诺：`rhetsim:docs/design/security.md` §3 "MemBus 统一强制；每次
read/write 携带 initiator context（initiator id + world）；CPU、DMA、
设备 MMIO 走同一套检查"；§9 "插件通过 host API 访问 MemBus 时使用绑定
initiator 的 world"。

- `foundation/rhetsim-core/src/bus/mem_bus.rs:104-185`：`check_access` 在
  `checker_enabled=false` 或无 checker 时直接 `Ok`；对只读写入/不可读读取
  仅 `checker.report(...)` 后仍返回 `Ok`（Warn/Off 下越权继续执行）。
- `mem_bus.rs:260-321`：`read`/`write`/`read_bytes`/`write_bytes` 只查
  `visible_to`/checker，不接收 world、不调用 `check_security`；
  `read_bytes` 还先在 `:283-284` 执行 `vec![0u8; len]` 再查 mapping。
- `mem_bus.rs:427-447`：`check_security` 只查起点 `find(addr)`；
  `simulator/rhetsim-realizer/src/dma_port.rs:173-175,207-209,259-272`
  只对翻译后起始 `pa` 检查一次，跨 mapping 进入 Secure/Realm 的后续字节
  不检查；`HostMemory` 分支直接 `Ok(())`。
- 直连旁路：`components/virtio/rhetsim-virtio/src/mmio.rs:411`、
  `components/virtio/rhetsim-virtio/src/pci.rs:794`
  （`DmaPortGuestMem::from_mem_bus`）、
  `components/io/rhetsim-io-dma/src/lib.rs:103-160`（initiator 0、无翻译/
  security/checked_add）。
- `simulator/rhetsim-realizer/src/boundary_ext.rs:454-460` 的
  `SecurityBoundary::check` 与 MemBus 规则相反：`Secure => world !=
  NonSecure`，允许 Realm 访问 Secure；MemBus 拒绝 `Realm -> Secure`、
  允许 `Root -> Realm`。
- 插件 host API：`foundation/rhetsim-plugin-host/src/lib.rs:804-890` 的
  `host_dma_read/write` 直接 `bus.read_bytes(addr,len,0)`/
  `write_bytes(...,0)`，`HostEnv` 不保存 initiator/world，不调用
  `check_security`；与 `docs/design/security.md:214` 矛盾。Normal-world
  guest 可通过受信任插件设备对 Secure mapping 发起 DMA，绕开
  MemBus/DmaPort world 检查与 IOMMU TranslationDomain。

### C3. 通用 `PciHost` 路径的 virtio-pci 静默丢弃 MSI-X 且绕过 IOMMU

- `components/virtio/rhetsim-virtio/src/pci.rs:773-798`：对于 `host` 为
  通用 `rhetsim-pci::PciHost`（`rhetsim-bus-pci`/`PciHostUnit`）的
  virtio-pci，使用 `VirtioPci::new(..., DmaPortGuestMem::from_mem_bus(bus),
  Arc::new(NullMsiSender))`。
- `pci.rs:613-619` `NullMsiSender::send_msi` 直接 `Ok(())`；设备仍广告
  MSI-X capability（`:119-125`），guest 启用 MSI-X 后 `signal_vector`
  （`:366-389`）的完成中断全部被吞；`NullKicker` 使 host RX 仅能轮询。
- 该分支完全忽略 `self.iommu`：DMA 用 identity `from_mem_bus`，不经过
  `TranslationState`/Boundary DmaPort 与 security。
- 相关：`foundation/rhetsim-pci/src/lib.rs:817-835` 的
  `IrqSinkMsiSender::send_msi` 也是空实现，热插拔 slot fixture 的 MSI-X
  完成中断被吞；`pci.rs:384-388` 无论队列 vector 为何都以 `vector: 0`
  发送 MSI，多队列中断错路；MSI-X PBA 读取恒 0（`:499-523`），mask 解除
  后不重放。

### C4. Guest 可直接触发的 host panic / 无界分配

1. **AI2D 寄存器窗口 panic**：
   `components/accel/rhetsim-ai2d-model-api/src/job.rs:103-104`
   `u64::from(src[1]) - u64::from(src[0])` 无 checked 减法
   （debug/overflow-checks 下 `src[1] < src[0]` 直接 panic）；
   `:181-182` `clamp_index` 的 `limit as i64 - 1` 在巨大
   `src_stride/src_w` 下为负，`i64::clamp(0, negative)` 在 debug/release
   都 panic；入口为 guest 写 AI2D MMIO `REG_CALC_ENABLE_WORD`
   （`components/accel/rhetsim-accel-ai2d/src/lib.rs:365-381` 同步执行
   `job::execute`），perf 模型复用同一 `decode`
   （`components/accel/rhetsim-perf-ai2d/src/work.rs:20-22`）。
2. **NPU 描述符无界分配 / capacity overflow**：
   `components/accel/rhetsim-accel-npu/src/lib.rs:505-545` GEMM 只检查乘法
   溢出与长度下界，没有上限/DRAM 容量约束；guest 可让
   `read_bytes(input_addr, total_len)` 在 `MemBus::read_bytes`
   （`mem_bus.rs:283-284`）先执行 `vec![0u8; len]`（单次数 GB 甚至触发
   capacity overflow panic），`:545` `Vec::with_capacity(m*n)` 同样可被
   放大；softmax `:569-584` 的 `n`（u32）可请求 ~17GiB。相同模式：
   `components/storage/rhetsim-virtio-blk/src/lib.rs:106`、
   `components/char/rhetsim-virtio-console/src/lib.rs:169`、
   `components/char/rhetsim-virtio-rng/src/lib.rs:92` 按 guest 提供的
   `desc.len` 直接 `vec![0u8; len]`。
3. **SDHCI MMIO 越界 panic**：
   `components/storage/rhetsim-io-sdhci/src/lib.rs:27`
   `REG_SPACE=0x600`，`read/write` 只拦截 `offset >= SDHCI_REG_SIZE
   (0x1000)`（`:510,544`）；guest 访问 `0x600..0xFFF`（窗口 `0x5400`）
   落入 `_ => read_le/write_le(..., offset, ...)`（`:528,576`），
   `read_le/write_le`（`:132-143`）直接索引 `regs[off+i]`（长度 0x600）
   越界 panic。另 `:338,390,428-429` 用 guest 的
   block_size(12-bit)×block_count(16-bit) 可分配 ~256MiB，CMD17/18 还
   忽略磁盘读错误返回全 0。
4. **ARM Flat 后端地址溢出**：
   `components/cpu/rhetsim-cpu-arm/src/cpu.rs:198-247` `addr + size` 无
   checked 运算，guest `addr=0xFFFF...FFFE,size=4` 回绕后通过范围检查导致
   `memory[off+i]` 越界 panic（JIT helper 复用同路径）。

### C5. MTTCG 跨 scheduler slice 重建 `fence_epoch`，远程 FENCE.I 失效丢失（prior C7）

- `simulator/rhetsim-runtime/src/scheduler.rs:140-160` 每个 quantum 调用
  `run_free_running_slice` → `run_mttcg_boot`。
- `simulator/rhetsim-runtime/src/mttcg.rs:446,465-469` 每次进入都
  `Arc::new(AtomicU64::new(0))` 新建 `fence_epoch`，并对所有 hart 重新
  `enable_mttcg`；`components/cpu/rhetsim-cpu-riscv/src/cpu.rs:413-430`
  将每个 hart 的 `last_fence_epoch` 重置为当前值（0）。
- 场景：slice N 中 hart A 执行 FENCE.I 递增旧 epoch，hart B 尚未轮询；
  slice 结束后 epoch 被丢弃，slice N+1 重新从 0 开始，hart B 的
  `maybe_invalidate_remote_code`（`cpu.rs:568-586`）永远看不到变化，继续
  执行旧 JIT TB（自修改代码不生效）。
- 另 `components/cpu/rhetsim-cpu-riscv/src/mttcg.rs:28` 为每个
  `RiscvMttcgHart` 创建独立 `AtomicMonitor`（prior S2），多 hart
  AMO/LR/SC 不再共享串行化与 reservation epoch；现有 `mttcg_atomics`
  测试手工共享同一 monitor，绕过生产适配器。

### C6. RISC-V 解释器冷 FENCE.I 不失效 JIT cache

- `components/cpu/rhetsim-cpu-riscv/src/cpu/execute.rs:528-536`：解释器
  执行 `Instruction::FenceI` 只在 `self.mttcg.is_some()` 时调用
  `fence_i()`，单 hart 确定性模式完全不 flush JIT。
- `foundation/rhetsim-tcg/src/engine.rs:202-232,264-269` 默认
  `hot_threshold=64`：冷块前 63 次回退解释器
  （`cpu.rs:1686-1689`）。default 配置下 guest 修改已编译代码并在一个冷
  FENCE.I PC 执行 FENCE.I，不会调用 `jit.invalidate_all()`，随后跳回旧
  地址继续执行旧 TB；测试全部 `set_jit_hot_threshold(1)`
  （`cpu/tests.rs:694`），掩盖该路径。

## Major 发现

### 元数据驱动架构迁移未完成

- `foundation/rhetsim-kit/src/behavior.rs:140-159` 在 policy-free foundation
  中硬编码参考 IP kind 表，并作为 catalog 缺失时 fallback；
  `boot_role_of` 在 catalog 已提供但 class 未声明 behavior 时仍回退默认表
  （`:163-171`），会掩盖漏声明；与 `docs/architecture/layering.md`
  "foundation policy-free，不含设备 IP/产品策略" 冲突。
- **catalog 未贯穿作者 manifest 的通用执行路径**：
  `simulator/rhetsim-control/src/execute.rs:255-271` 对 Author document 先
  `Validator::new().validate(manifest)`（无 catalog）再
  `Expander::new().expand(manifest)`
  （`simulator/rhetsim-manifest/src/pipeline/expander.rs:88-99` 内部
  `synthesize_iommu_boundaries(..., None)`），之后才在 realizer 校验时用
  catalog；CLI `expand_document` 走 `to_expanded_with_catalog`
  （`entry/rhetsim-cli/src/lib.rs:1198-1208`）。自定义/插件类声明
  `behavior.translation_domain=true` 时，`inspect`/boot 路径合成边界而
  通用 `run` 路径不合成，同一 manifest 结果不同。自定义 memory 类在
  loader/无 catalog 校验下只产生 "unknown; overlap not checked" 告警
  （`tests/manifest/expanded_validation.rs:673-678` 固化了该降级）。
- **仍有多处具体 kind 判断**：
  - `simulator/rhetsim-dtb/src/riscv.rs:254,289-320,482`（CPU/DRAM/
    CLINT/PLIC/UART/virtio/sifive-test）；
  - `simulator/rhetsim-realizer/src/boot_prepare.rs:137-160,313-330`；
  - `simulator/rhetsim-manifest/src/pipeline/validator.rs:101-133,435-465`
    （x86 专用校验/要求）；
  - `simulator/rhetsim-control/src/manifest_overrides.rs:77-169`
    （`ensure_x86_machine_units` 按 `rhetsim-cpu-x86` 注入 9 个默认设备
    kind，且在通用 `execute` Author 路径对所有 x86 manifest 生效）、
    `:220,288,357,365,432,503`（sdhci/virtio/pci）；
  - `simulator/rhetsim-control/src/free_running.rs:61` 硬编码
    `BOUNDARY_VIEW_KIND = "rhetsim-boundary-channel-view"`；
  - `entry/rhetsim-cli/src/quick.rs:307-325` 仍用
    `CpuArch::from_unit_kind` 与 `boot_role_of(None, ...)`。
  - 具体失效场景：测试中声明的虚拟 UART/DRAM/CPU 类可通过 behavior
    metadata 过 `boot_plan`（`tests/manifest/boot_plan.rs:596-720`），但
    active-child boot 随后在 `boot_prepare.rs:330` 硬查
    `first_of_kind("rhetsim-io-uart")`、DTB 生成在
    `dtb/src/riscv.rs:289-320` 硬查具体 kind，自定义组件仍无法走通 boot；
    "新增组件只注册 class" 不成立。
- **外部插件 ABI 无法表达 behavior metadata**：
  `foundation/rhetsim-plugin-abi/src/lib.rs:401-430` 的 `RhClassDescV1`
  只有 kind/fidelities/caps 等，没有 boot role / memory semantics /
  model family / translation domain；`rhetsim-plugin-host` 构造的 class
  behavior 恒为默认。外部 IP/插件无法参与元数据驱动 boot 规划。
- `ComponentBehavior.model_family: Option<&'static str>`
  （`behavior.rs:28`）虽 derive `Deserialize`，但无法从普通拥有型 JSON/
  TOML 反序列化（`&'static str` 需 `'de: 'static`），与"可序列化纯数据
  contract"不符；behavior 与 caps/roles 无一致性校验（如 `BootRole::Dram`
  不要求 `ADDRESSABLE`）。
- A1 残余旁路：`foundation/rhetsim-kit/src/catalog.rs:94-100` 的公开
  `insert()` 不复检证据；`class.rs:570-615` 所有字段 `pub`，公开
  `add_model_provider`（`:681-717`）只做结构校验不跑
  `check_model_evidence`；`entry/rhetsim-cli/src/composition/catalog.rs:15-43`
  `register_extra_class` 直接插入。进程内 embedding/harness 可 build 后
  修改字段或 struct literal + `insert` 绕过 A1（builtin/`--plugin`/`--ip`
  主入口已覆盖）。

### A2 `--cross-model` 运行时接线缺陷

- **多单元/多模型族观测折叠**：
  `simulator/rhetsim-control/src/cross_model.rs:117-160` 用裸
  `sample.name` 作 `BTreeMap` key（不含 unit/domain id），多个同类 unit
  或 KPU+AI2D 共享 `jobs`/`failed_jobs`/`last_duration_ns` 时后者覆盖
  前者；`model_name` 只取第一个有 metrics_source 单元的模型名，
  `tolerances` 却拼接所有单元同 fidelity 的 tolerance。KPU
  （`performance-analytical`/`performance`/`performance-accurate`）与
  NPU（`analytical`/`loose`/`approximate`）同 manifest 时，observation
  只能携带一个 `model` 名，NPU tolerance 的 reference 找不到对应
  observation，必然误报 `cross_model_tolerance: references unknown
  model`；多实例同族则漏检/错检。
- **Canonical 事件对多 fidelity 组件实际覆盖很薄**：
  `CanonicalEventRecorder`（`control/cross_model.rs:62-76`）仅翻译
  `dma/mmio/irq|plic|clint` trace 类别；实际只有 NPU
  （`accel-npu/src/lib.rs:402,846`）、UART
  （`io-uart/src/lib.rs:249,425,495`）、PLIC emit trace。KPU/AI2D 多
  fidelity 负载根本不发 canonical trace 事件，`io_contract`/
  `preserves_invariant_metrics` 又被硬编码 true（`:154-155`），canonical
  比较在真实 KPU/AI2D 负载上是 `[] == []` 空比较；现有
  `tests/cli/cross_model.rs:62-127` 只测 idle workload + warn 模式。
- **未区分执行模式**：所有趟 observation 都强制比较 canonical 事件，未按
  已定决策（`post-review-work-plan-2026-12-18` 第 7 步：Deterministic 比
  canonical 序列，FreeRunning/KVM 只比 invariant metric/tolerance）区分；
  RISC-V boot/K230 实际走 FreeRunning/MTTCG，同负载多趟 trace 交错依赖
  宿主调度，可能假阳性；`--cross-model` 也不拒绝 `--mttcg`/KVM 文档。
- **Fail 模式无 evidence**：`entry/rhetsim-cli/src/cross_model.rs:194-196`
  在 `checker.check()` 返回 Err（Fail 模式下首个 violation，
  `control/checker.rs:76-90`）时立即 `?` 返回，后面的
  `CheckerBundle` 构造与 `write_cross_model_evidence`（`:197-213`）全部
  跳过；失败时既无 `checker.json` 也无 `cross_model` 摘要；仅
  `pass_index==0` 记录 `mem_violations`/`metrics`（`:90-94`），后续趟
  mem violation 与 metrics 被丢弃；若仅首趟 mem violation 而 cross=0，
  报错文案为 "cross-model checker failed with 0 violation(s)"
  （`:234-238`）。
- **多趟覆盖缺口**：`multi_fidelity_kinds`
  （`entry/rhetsim-cli/src/cross_model.rs:35-64`）在 author manifest 展开
  前扫描，漏掉 composite 子域中的多 fidelity 类（如 DPU 子域 DRAM，
  `components/accel/rhetsim-accel-dpu/src/component.rs:183,364`），DPU
  作者 manifest 可能被误拒；`apply_fidelity_for`
  （`entry/rhetsim-cli/src/lib.rs:1125-1133`）不更新 expanded
  `slot_templates`，但 kinds 扫描包含模板；多类 fidelity 集合不同时，
  未包含该 level 的类沿用旧 fidelity，observation 语义不成立。
- **quick mode 静默忽略**：`options.toml` 把
  `--checker`/`--cross-model` 标为 `both`，但 `lib.rs:290-294` 优先进入
  `quick::run`，`quick.rs:565-574` 固定 `CheckerMode::Off` 且无
  cross-model 分支；`rhetsim -machine ... --cross-model --checker warn`
  正常退出但只跑单趟、无 cross-model 证据/错误。`--fidelity`/
  `--fidelity-for`/`--kpu-model`/`--ai2d-model` 在 quick mode 同样被
  忽略；`--cross-model` 与 `--replay`/`--dry-run` 组合也先走 replay/
  inspect 分支被静默丢弃。

### A3 Timing/QoS 运行时接线缺陷

- **失败事务先计费**：`simulator/rhetsim-realizer/src/dma_port.rs:159-175,197-209`
  在 `translate`、`check_security`、目标访问之前就调用 `qos.submit`，
  translation/permission/security/target fault 的事务仍进入 adapter
  `submitted` 流，占用队列与服务时间、生成 `qos.completion`，后续合法
  事务可能被顶成 `Busy`（映射为 `TargetFault`）并掩盖真实 fault；`read`
  用 `request.len`、`write` 用 `data.len()`；所有 DMA 固定 `priority=0`，
  `strict_priority`/`class` 在边界 DMA 实际退化为 FIFO。
- **通用路径 adapter 时钟冻结**：`foundation/rhetsim-core/src/qos.rs:393-405`
  `submit` 仅用 `state.now_ns` 作 arrival，只有 `advance_ns`
  （`:441-448`）更新 `now_ns`；全仓只有
  `entry/rhetsim-cli/src/boot/platform/attach.rs:476-490,577-610` 把
  adapter 注册进 `TimingCoordinator` 并由 `device_poll` 推进/
  `drain_completions`。通用 non-boot 路径
  （`simulator/rhetsim-control/src/free_running.rs:507-531` 构建 scope 时
  `device_poll: None`）永不推进：`now_ns` 恒 0，`ready_ns>0` 的完成永不
  emit，`qos.completion` 永不记录；声明 `queue_depth=N` 时第 N+2 次
  DMA 起永久 `TargetFault`；`queue_depth=0` 时 `submitted` 无界增长。
  与 `docs/design/timing-qos.md:107-108` 声称"无 TimingCoordinator 的
  通用路径由事务流自身 arrival 推进 adapter"矛盾（代码无此实现）。
- **全历史重放与性能**：`qos.rs:349-354,364-365,418-433` 每次
  `submit`/`advance_ns` 对全部 `submitted` 重跑 `plan`
  （`DeterministicQos::plan` 内含排序/`pick_next`/`waiting.remove`），
  累计 O(n²)~O(n³) 且历史永不裁剪；长 DMA 负载可放大主机时间/内存。
- **`emitted` 前缀假设**：`replan` 用 `emitted` 下标跳过已完成前缀；
  `strict_priority` + 零服务时间/高优先级同 `now_ns` 新请求会改变前缀
  顺序，可能重复 emit 旧完成、丢失新完成（当前 DmaPort 固定 priority 0
  未触发，直接 API 可复现）。
- 其他：`FabricPortBoundary::with_qos` 创建两份独立 `DeterministicQos`
  （`boundary_ext.rs:95-103`），查询接口 `qos_plan` 与运行时 adapter 状态
  不一致；DMA 仍同步立即完成，QoS 只做旁路记账，无实际延迟/反压；
  `qos.completion` 使用 `record_observed`（非 canonical，不进 digest），
  且只在传 `--timeline` 时可见；`attach.rs:600` 时间线固定
  `ClockDomain::Sim`，未反映 per-domain clock；仅直接挂在 QoS FabricPort
  自身 `dma_ports` 的端口接入 adapter（`boundary_plan.rs:379-437`），挂
  在 TranslationDomain 等其它 boundary 的 DMA 端口不经 QoS。

### 运行时/调度/MTTCG 并发与语义

- **共享设备组时钟双重除法**：
  `simulator/rhetsim-runtime/src/mttcg.rs:394-398` worker 先按
  `steps / hub.active_harts()` 调 `platform.tick`，
  `simulator/rhetsim-control/src/free_running.rs:186-193` 的
  `DomainMttcgPlatform::tick` 又除以 `tick_divisor`；
  `entry/rhetsim-cli/src/boot/platform/attach.rs:548-557,723-729` 把
  `tick_divisor` 设为整个共享组 hart 总数。两个各 2-hart scope 共 4 hart
  时，Aggregate 只推进应有值的 1/4、Div 只有 1/2（每 scope 1 hart 时碰巧
  一致）。
- **共享设备组 wake/claim 竞态**：
  - `free_running.rs:76-113` 每次 `FreeRunningPlatformGroup::new` 对所有
    provider 调 `set_wake_hook` 覆盖旧 hook；generic
    `build_domain_scopes` 对每个共享设备域单独建组（`:477-501`），后建组
    覆盖先建组，先建 scope 的设备唤醒退化为 5ms 超时；各 scope
    `idle_advance=true`，parked scope 会在另一 scope 仍运行时推进共享
    CLINT mtime，违反 domain contract §3.4。
  - `mttcg.rs:471,747-748` 每次 slice 对共享 provider
    `set_smp_claim(true)` 并在退出时 `false`；
    `DomainMttcgPlatform::set_smp_claim`（`free_running.rs:203-207`）操作
    共享 PLIC 全局 bool。root 与 shared child scope 并发运行时，先结束的
    scope 关闭共享 PLIC 的 claim 排他，另一 scope 仍在执行，破坏 per-hart
    中断隔离。
  - root 与 `shared_primary` child 共享同一 `device_poll_fn` 并在各自调度
    线程并发调用（`scheduler.rs:621-648`、`attach.rs:763,1001`）；
    `device_poll_fn` 在拿 TimingCoordinator 锁前读 `clint.mtime()`
    （`attach.rs:585`），两线程可交错成 T1<T2 但 T1 后到
    `advance_to(T1)`，`sync_bus.rs:171-188` 返回 "time would move
    backwards"，触发 device_error/root_stop 整次运行误判失败。
- **Scheduler `max_steps` 与 `0=unlimited` 语义错误**：
  `scheduler.rs:627-632,665-671` 用提前写出的 `issued_limit >= max_steps`
  判预算耗尽，而非实际退休步数；首个 slice 因 `slice_pause`/idle 提前
  返回时仍按整 slice 累加 `issued_limit`，`--steps N` 可在实际远不足 N
  步时置 `machine_stop=true` 停掉所有 scope。
  `FreeRunningScope::max_steps` 文档写 `0=unlimited`（`:74`），但
  `limit=(0+slice).min(0).max(0)=0`，`mttcg.rs:570` `steps(0)>=0` 立即
  退出并 `machine_stop=true`。
- **free-running 存在时关闭 timed/event 模式**：`scheduler.rs:748-758`
  只要 `free_running` 非空就强制 `bus_timed=false`、`timed=false`；
  `run_quantum_with_slice` 只对非 free-running scope 的 unit 调
  `ExecutionBackend::exec`（`:707-719`），不推进 `SyncBus`/`TimingModel`，
  混合平台中 deterministic scope 的 timed 设备与 auto SyncBus 静默失效。
- **canonical timeline 污染**：`run_mttcg_boot` 每次 slice 都向 timeline
  写 t=0 的 canonical `mttcg.start`（`mttcg.rs:486-497,813-819`），
  scheduler 在递增 `now_ns` 写 `scheduler.quantum`
  （`scheduler.rs:723-729`）；timeline 不单调，canonical digest 随
  slice/quantum 数变化。
- **MTTCG WFI/wake 残留**：`mttcg.rs:274-300,363-385,615-710` 进入 WFI
  前未同步 IRQ/无 wake generation，设备在 worker park 前 raise IRQ 的
  notify 可丢失（5ms 超时掩盖，期间主线程可 `idle_advance` 把共享时钟
  跳到下一 timer deadline）；`components/cpu/rhetsim-cpu-riscv/src/mttcg.rs:66-79`
  `wake_deadline` 不含 PLIC 外部中断，仅等外部中断的 WFI 退化为 NOP
  忙等；`mttcg.rs:221,397` `active_harts` 初始 1 且只由主线程 200us
  轮询更新，Div 时钟首轮/WFI 切换期间除数错误，`steps < active_harts`
  时整数截断 0（`free_running.rs:186-190` 直接 return，timer 永不前进）。
- **自定义 `Platform` 生命周期旁路**：
  `simulator/rhetsim-realizer/src/realizer/platform_model.rs:385-418` 的
  public `start/pause/resume/stop/restart_scope` 仍直接改共享 state，不
  触发 scheduler 的 notify/resume/lifecycle 钩子（依赖调用方事后
  `sync_scope_power_transition`）；`Scheduler::pause()/stop()`
  （`scheduler.rs:797-810`）在 `run_quantum_loop` 只检查 `Terminated`，
  `Paused` 不生效。

### CPU/JIT/MMU/PMP/KVM

- **Sv39 TLB SUM/MXR 绕过**：
  `components/cpu/rhetsim-cpu-riscv/src/mmu.rs:211-253` TLB 只存 va_page +
  访问类型 mask，`check_perm`（`:139-178`）只在页表 walk 时执行；
  `cpu.rs:858-879` TLB 命中直接返回 PA；
  `cpu/execute.rs:402-426` 只在 SATP/MPRV/MPP/PMP 变化时 flush，写
  SSTATUS（SUM/MXR）不 flush，写 MSTATUS 也不检查 SUM/MXR 变化。S-mode
  置 SUM=1 访问 U 页缓存 TLB 后清 SUM=0，同 VA 仍命中放行；MXR 同理；
  JIT fast TLB（`cpu.rs:951-1006`）复用该状态。
- **PMP TOR 全空间匹配**：`components/cpu/rhetsim-cpu-riscv/src/pmp.rs:161-172`
  `pmpaddr[i]=0` 时 `end=(0<<2).wrapping_sub(1)=u64::MAX`，
  `start=prev<<2=0` → `start>end` 为假，返回 `(0,u64::MAX)` 匹配全地址
  空间，遮蔽后续条目；规范应为空区间。
- **Smepmp MML=1 写锁定错误**：`pmp.rs:69-104` MML=1 时 `locked` 初始
  true，但写 `value=0` 命中 `:87-89` 第二个条件（`value & L != L &&
  (value & RWX) != (W|X)`），`locked=false`，可清除已锁定表项；case
  10/15 的锁定共享模式判定也与 Smepmp 规范不符。
- **跨页 load/store 只翻译首页**：`cpu/execute.rs:82-137`、
  `cpu.rs:858-879,973-1006`、`frontend/jit.rs:642-832`、
  `jit/emit.rs:280-425` 对 `(va,size)` 只调用一次 `translate`；Sv39 下
  VA 页 1/页 2 映射不同 PA 时，跨页访问按首页 PA 连续读写，进入相邻 PA
  （可能未映射或设备），PMP 也只检查首页范围；对比 32-bit 取指已有
  跨页处理（`cpu.rs:1085-1104`）。
- **AArch64 解释器/JIT 语义不一致**：
  `components/cpu/rhetsim-cpu-arm/src/frontend/jit.rs:643-677`
  `UDIV/SDIV` 对 sf=false 仍把完整 64 位 X 传入 helper（高位脏数据泄漏
  到 W 结果；如 X0=0x1_0000_0000，W0=0，W0/2 应为 0，JIT 得
  0x8000_0000）；`LSRV` sf=false 对 64 位值右移后再截断；解释器
  `cpu.rs:250-258` 32 位 ASR 未先符号扩展低 32 位，LSR #imm 未掩码；
  解释器逻辑立即数 `AndImm/OrrImm/EorImm` 用
  `read_gpr_or_sp/write_gpr_or_sp`（`cpu.rs:481-499`），R31 应作为
  XZR，`AND XZR,X0,#0xff` 会改写 SP，JIT 正确（`jit.rs:600-618`）。
- **KVM 有界切片/SMP 停止依赖一次性 SIGUSR1**：
  `components/cpu/rhetsim-cpu-x86/src/kvm/services.rs:78-116` 超时仅置
  `expired=true` 并 `pthread_kill(SIGUSR1)` 一次；`kvm.rs:929-996` 在
  `vcpu.run()` 前检查 `slice_expired`，若信号在检查后、ioctl 进入前被
  no-op handler 消费并合并，KVM_RUN 进入 guest 后无后续信号，纯循环
  guest 永不返回；SMP 路径 `kvm/smp.rs:288-323` 同样只发一次信号后
  `join()`，vCPU 卡在 KVM_RUN 时 join 永久阻塞。应使用
  `set_kvm_immediate_exit(1)` 或重复投递直到观察到停止。
- **RISC-V 镜像加载吞错/ELF BSS 未清零**：
  `components/cpu/rhetsim-cpu-riscv/src/cpu.rs:349-365` `load_binary`
  Flat 模式越界直接截断、Bus 模式逐字节忽略 `bus.write` 错误；
  `:1458-1490` ELF 加载只按 `p_filesz` 拷贝，`p_filesz==0` 段跳过，
  从未按 `p_memsz` 清零 BSS。
- 其他次要：ISA/profile 约束偏松（bitmanip/cbo/XThead/FP 不按 CPU type
  门控，未实现 CSR 读返回 0，CSR funct3=4 no-op 不 trap，非法 AMO 不
  trap 且 MTTCG 默认 Add）；x86 fw_cfg guest 循环写 DATA_PORT 可无限
  `resize` 主机内存（`components/cpu/rhetsim-cpu-x86/src/fwcfg.rs:111-137`）；
  RISC-V JIT 在持有 `&mut JitEngine` 时从 `cpu_ptr` 重新构造
  `&mut RiscvCpu` 与裸指针 `fregs` 有别名/Stacked Borrows 风险且
  `SAFETY` 注释不足；KVM GuestMemory 用 `usize` 存 ptr 并手动
  Send/Sync，并发访问无同步。

### DMA/IOMMU/PCI/virtio/存储

- **virtio-iommu 忽略 MAP 权限位/尾部下溢**：
  `components/virtio/rhetsim-virtio/src/iommu.rs:86-111` MAP 读取
  `flags` 却固定 `IommuPerms::rw()`（`:106`）；`:93`
  `virt_end_inclusive.saturating_add(1)` 在 `u64::MAX` 漏最后一字节；
  `:183` `write_addr + u64::from(write_len) - 4` 未校验
  `write_len>=4`/checked_add，`write_len<4` debug 减法下溢 panic、
  release 写到描述符前 4 字节。
- **virtqueue/transport 校验缺失**：
  `components/virtio/rhetsim-virtio/src/virtqueue.rs:22-43` `read_chain`
  不校验 `index < queue_size`、`desc + index*16` 无 checked_add、允许
  间接描述符；`:51-101` avail/used 偏移无 checked_add，`head` 不校验
  `< size`，used ring 写失败被忽略仍推进 `last_avail`/used_idx；
  `pci.rs:260-326` driver_features 只写不读/不与 backend 求交，status
  仅写 0 复位，queue.size 任意 u16 无 2 的幂/上限校验，notify 不要求
  DRIVER_OK/FEATURES_OK。
- **TranslationDomain 语义失效**：
  - `foundation/rhetsim-core/src/iommu.rs:646-658` `translate_mappings`
    对重叠映射 `find_map`，前面 RO 权限不符会跳过并命中后面重叠 RW，
    权限绕过；
  - `iommu.rs:639-644` `mapping_contains` 要求整个 `[iova,iova+len)` 落在
    单个 mapping；DmaPort 一次性传整个长度（`dma_port.rs:242-257`），
    跨相邻页/块映射即 `TranslationFault`；
  - `simulator/rhetsim-realizer/src/boundary_plan.rs:130-143` 忽略
    manifest 的 `StreamDesc.domain`/`default_domain`
    （`expanded.rs:739-778`），全部 hardcode `DomainId(stream.id)`；
  - `expander.rs:322-416` 只按 `config.iommu` 合成 boundary，不处理
    `translation_domain` 覆盖；`validator/boundaries.rs:381-411` 却按
    覆盖 id 校验；`virtio/src/iommu.rs:262-271` realize 用覆盖 boundary，
    DMA port 指向的 TranslationState 与 virtio-iommu 编程状态不是同一份
    → DMA 永远 TranslationFault。
- **PCIe/DPU IOMMU 绕过与 FLR 错配**：
  `components/cpu/rhetsim-cpu-x86/src/kvm/services.rs:535-545` 给
  `PcieEndpointContext` 的 `guest_mem` 是 identity HostMemory；
  `components/accel/rhetsim-accel-dpu/src/component.rs:427` 将该 identity
  guest_mem 传给 `RiscvSocDevice` 与 bridge，配置 iommu 时 DPU 主功能/
  bridge/DMA 仍直接访问 host memory（只有 fn1 InnerVirtioBlk 用
  `endpoint_memory`）；`foundation/rhetsim-virtio-api/src/host.rs:77-81`
  的 `endpoint_memory` clone 共享 DmaPort 并 `set_stream(endpoint)`，多
  function 互相覆盖，且 `dma_port.rs:169-176,203-210,251,266,276` 多次
  读 `self.stream()` 存在 TOCTOU；`DPU component.rs:538-555`
  InnerVirtioBlk 对所有描述符统一 `IommuAccess::Read`，忽略
  `VIRTQ_DESC_F_WRITE`；`boundary_ext.rs:223-238,544-553` FLR 仅
  `reset_stream(self.stream)`（manifest stream id，通常 0），而运行时
  DmaPort stream 已重绑为 VIOT endpoint id，FLR 复位错 stream，DmaPort
  未禁用/清除映射。
- **PCI MSI-X/SR-IOV 门控**：
  `components/virtio/rhetsim-virtio/src/pci.rs:366-389` MSI-X 中断 vector
  恒发 0（多队列中断错路）；masked/address=0 时直接丢弃不置 PBA；PBA
  区域读恒 0（`:499-523`）；`foundation/rhetsim-pci/src/lib.rs:817-835`
  slot `IrqSinkMsiSender::send_msi` 空实现。
  `rhetsim-pci/src/lib.rs:1367-1390,1435,1486,1617-1666` VF 的
  config/MMIO 查询不检查 slot present/power_on，PF 所在 slot 断电/移除
  后 VF 仍可访问，违反 hotplug PW1。
- **virtio 网络 RX 在 KVM+IOMMU 下失效**：
  `foundation/rhetsim-virtio-api/src/iommu.rs:35-72`
  `AccessPlatformBackend` 未转发 `rx_queue()`（trait 默认 None，
  `virtio-api/src/lib.rs:98`），x86 KVM 配置 `iommu` 后
  `VirtioPci::poll_rx`（`pci.rs:526-530`）拿不到队列，host 网络帧/stdin
  永不驱动 RX。
- 其他延续性缺陷：`MemBus` 预分配、`io-dma` 无翻译/security/
  checked_add、`DmaPort` 不感知 domain 电源状态（`dma_port.rs:232-240`
  仅 enabled 标志）、PciHost ECAM 配置 256MiB/256 bus 与 `decode_ecam`
  固定 16MiB/16 bus 不一致、`MemBus::map` 不执行 `OverlapPolicy::Strict`。

### 组件/IP/插件/热插拔

- **热插拔 slot realize 环境脱节**：
  `simulator/rhetsim-control/src/execute.rs:97-121,583-593` 每步/初始化
  新建临时空 `IrqRouter::new()`/`UnitRegistry::new()`；
  `simulator/rhetsim-hotplug/src/lib.rs:508-517,732-741` 构造的
  `RealizeCtx` 的 `mem_bus/dma_ports/translation_domains` 恒 `None`，
  `env.host` 为 None 时 `attach_child` 直接跳过（`:273-286`）。slot
  endpoint realize 时解析不到 IRQ line/DMA/IOMMU，设备与 PCI host 脱节。
- **`domain: None` slot 绑定失效**：`execute.rs:443-444` 仅当有 slot
  声明 domain 才创建 `PciHost`；`:456-460` 跳过 `domain: None` slot。
  validator 接受无 domain slot（视为默认 root），但多个 slot 都无 domain
  时 `host=None`，plug 返回 `Completed` 却未绑定到 PCI host；若另有 slot
  声明 domain，则无 domain slot 因未 `pci.declare_slot` attach 失败。
- **IP conformance 门禁范围小于文档承诺**：
  `simulator/rhetsim-ip/src/lib.rs:678-715` 的 `run_conformance` 只调用
  `Conformance::new(...).config(...).run()`，不加任何 `case`/
  `cross_model`；`rhetsim-component-conformance/src/conformance.rs:78-124`
  自动用例只有 metadata/models/config/realize/reset/unrealize/fidelity/
  multi-instance，不访问 MMIO/IRQ/DMA/错误路径；I/O 语义错误、从不拉
  IRQ、DMA 写坏数据的插件仍可通过 `ip install`。与
  `docs/architecture/ip-model.md` §6 / `component-dev-guide.md:226` 的
  覆盖声明不符。
- **`ip load/unload` 对运行平台无效**：
  `simulator/rhetsim-control/src/ip_commands.rs:154-165` 只写/改
  `IpSession.loaded`，不更新运行中 catalog/platform；
  `entry/rhetsim-cli/src/monitor.rs:102-108` 的 live_kinds/reserved/
  catalog 在 session 前一次构建；`rhetsim-ip/src/session.rs:14-53`
  live_kinds 仅构造快照且无更新方法；`ip unload` 只移除 session，
  catalog/平台仍持类，busy 保护不覆盖运行期新实例。
- **插件 FFI 安全缺口**：
  `foundation/rhetsim-plugin-abi/src/lib.rs:175-180,193-199,245-273,281-288`
  `RhStr::from_str`/`RhErrorV1::with_buffer`/`set` 为 safe API 且生命
  周期不绑定；host 传给插件的 `RhErrorV1` 字段（message 指针/capacity/
  length）可被插件改写，host `take_error`
  （`plugin-host/src/lib.rs:390-394`）按插件改写后的指针/长度
  `from_raw_parts`；`plugin-host` 无任何 `catch_unwind`，host 回调是
  `extern "C"` 直接执行 Rust，插件 `mmio_size` 也无 Plugin API guard
  （`foundation/rhetsim-plugin/src/lib.rs:105-233` 缺少 guard；模板
  `templates/plugin-timer-rs/src/lib.rs:422-427` 直调），panic 跨 FFI
  边界可能 abort/UB；`plugin-host:824,862` DMA 硬编码 initiator 0（见
  C2）；`:960-979` create 返回有效 handle 但 error.code!=0 时未 destroy
  泄漏 unit。
- **中断控制器配置/边界**：
  `components/intc/rhetsim-intc-plic/src/lib.rs:78`
  words=(num_sources+32)/32 多留最高字，但 `pending_irq`/`claim`
  （`:197,240`）用 `num_sources.div_ceil(32)` 扫描，`num_sources` 为 32
  倍数（默认 64/测试 32）时 source ID == num_sources 的最高字永不投递；
  `components/intc/rhetsim-intc-clint/src/lib.rs:54-55,823-843` 与
  `intc-gicv3/src/lib.rs:46-67,51-52` 直接解析原始 JSON，factory 内
  `assert!`，`num_harts=0`/`num_cpus=0` 等可通过 validator 后在 realize
  panic（未用 ComponentConfig 校验）。
- **模型语义漂移**：KPU functional `failed_jobs` 恒 0 且 sample 硬编码
  （`components/accel/rhetsim-accel-kpu/src/lib.rs:428,484-503`），
  ModelDesc 声明的 20 项指标中 16 项 functional 未暴露
  （`KPU_METRICS:67-105`），与 perf 模型
  （`perf-kpu/src/device.rs:427-433`）在同负载下 invariant metric 不一致；
  AI2D functional 忽略 `intr_mask`
  （`accel-ai2d/src/lib.rs:372-391`、`job.rs:32-38`），perf 支持 mask
  （`perf-ai2d/src/device.rs:376-385`），且 perf `fail_job` 清空在途合法
  tile（`:414-423`），与 functional 同步完成语义不一致；I2C-DW `write`
  经 `read_register` 做 RMW，对 `IC_DATA_CMD` 命中
  `rx_fifo.pop_front()`（`components/io/rhetsim-io-i2c-dw/src/lib.rs:357-371,172`），
  流水线读会丢字节；GPGPU functional `last_duration_ns` 用 `stats.steps`
  （`cmd_proc.rs:236-244`）与 `FUNCTIONAL`（`latency_modeled=false`）
  冲突；NPU IRQ mask/pending 语义不完整
  （`accel-npu/src/lib.rs:828-834`）。
- 其他：DPU 4 个 child class 无 caps/roles/models
  （`accel-dpu/src/units.rs:356-368`）；Composite 端口 window 硬编码 0
  忽略 `CompositePortDesc.window_base/size`
  （`manifest/src/pipeline/composite.rs:180-187`）；热插拔 `step_power`
  直接 `power_child(false)` 不先 quiesce/复位
  （`hotplug/src/lib.rs:892-939`），`present+Off` slot 未通知 child；
  `submit_guest` 仍不执行 `guest_requests` 策略（`:655-663`）；slot
  virtio-pci 无 FLR capability（`virtio/pci.rs:112-137` 未
  `enable_flr`，`rhetsim-pci/src/lib.rs:474-488` 仅 pcie_cap 设置时
  latch）。

### 测试/门禁/CLI 行为

- **锁策略违规与门禁假绿**：
  `components/accel/rhetsim-accel-dpu/src/lib.rs:540,560,724,736,811,913,920,966,1012`
  使用 `if let Ok(...) = self.state.lock()`/`let Ok(...) else`/
  `.lock().map_or(...)`；`entry/rhetsim-cli/src/lib.rs:773-792`
  `match self.unit.lock()` 在 poison 时返回 `Loose`/`0`。违反
  `docs/design/runtime-safety.md:25-36`（明确禁止 `if let Ok` 静默跳过）。
  `dev-platform:scripts/lib/check_5a_invariants.py:39-45` 正则只匹配
  `.lock()/.read()/.write()/.get_mut()` 后接
  `.unwrap/.expect/.ok/.map/.map_err()` 以及 `wait/wait_timeout(...)`
  后接这些调用；漏掉 `if let Ok(lock())`、`match lock()`、
  `let Ok(...) else`、`.lock().map_or(...)`、`try_lock()`、带嵌套括号的
  `wait_timeout(guard, Duration::from_secs(1)).unwrap()`；`--self-test`
  （`:437-473`）仅注入 `get_mut().expect` 与 `wait().expect` 两个负例，
  门禁仍输出 clean 并 exit 0。
- **`--quantum 0` / scenario `quantum_ns = 0` 无限循环挂死**：
  `entry/rhetsim-cli/src/lib.rs:360-362` 接受 0；
  `simulator/rhetsim-runtime/src/scheduler.rs:1117-1126`
  `budget=remaining.min(0)=0`，`remaining.saturating_sub(0)` 不变，
  `while remaining > 0` 永不结束（monitor 路径 `monitor.rs:182` 已
  clamp 1，非 monitor 路径没有）；已用构建出的 HEAD 二进制复现
  （`rc=124`）。
- **`evidence show` 可被 `observed.artifacts` 绕过完整性校验**：
  `entry/rhetsim-cli/src/subcommands.rs:346-360,380` 读取
  `document.observed.artifacts` 并按 relative path 覆盖 canonical
  `artifacts` 记录；`simulator/rhetsim-control/src/replay.rs:207-216`
  计算 canonical digest 前删除 `digest/digest_alg/observed`，
  `evidence.rs:383-414` 真实 writer 只写 observed 记录；篡改
  `report.md`/`checker.json` 并在 `observed.artifacts` 注入同路径新
  bytes/sha256 后，`ReplayEvidence::load` digest 通过且
  `verify_artifacts` 使用注入值 → `evidence show` 退出 0 并报
  `digest_verified: true`/`artifacts_verified: true`；验证器不限制
  observed 路径只能是 timeline/metrics。
- **`conformance` 子命令假绿与 panic**：
  `entry/rhetsim-cli/src/authoring.rs:289-291`
  `reports.iter().all(...)` 对空 Vec 返回 true，零报告也 `passed`
  （`conformance: passed (..., 0 report(s))` 退出 0）；
  `RHETSIM_CONFORMANCE_DIR` 已设置时 `:238-246` 不清理旧目录，
  `read_reports`（`:160-194`）读取所有旧 `*-conformance.json`，复用
  上一次报告；`:197-204` `tail` 按字节切片 `&trimmed[start..]`，
  `:274-275` 输入来自 lossy UTF-8（可能多字节），截断点落在多字节字符
  中间会 panic（退出 101，`--error-json` 也无法输出）。
- **日志/追踪内联 `--flag=value` 静默忽略**：
  `entry/rhetsim-cli/src/cli/logging.rs:90-98` `flag_value` 只匹配
  `arg == flag` 取下一个元素，不处理 `=`；`build.rs` 的
  `validate_args_for` 与 `args.rs:45-60` 接受 `--flag=value`。实测
  `rhetsim validate <manifest> --log-file=/tmp/x.log` 退出 0 但文件未
  创建；`--log-level=debug`、`--trace=exec`、`--trace-file=...` 同样按
  默认运行。
- **Quick mode 仅在 `argv[1]` 检测**：
  `entry/rhetsim-cli/src/lib.rs:290-292`
  `quick::is_quick_flag_for(binary, &args[1])`；实测
  `rhetsim --batch -machine virt --print-manifest` 退出 2
  `missing manifest path`，而 `rhetsim -machine virt --batch
  --print-manifest` 成功；任何不 `selects_quick` 的前置选项
  （`--batch`/`--no-jit`/`--log-level`/`--checker` 等）都会退化。
- **skip 报告仍有静默跳过盲区**：
  `tests/runtime/linux_boot.rs:48-67`、`tests/runtime/opensbi_boot.rs:34-46`
  资产缺失只 `eprintln!("Skipping")` + return，不走 `support::skip`；
  `tests/components/cpu-riscv/spike_difftest.rs:452-474` 的
  `RHETSIM_SPIKE` 非文件/`RHETSIM_ISA_TESTS` 非目录、
  `isa_compliance.rs:175-178` 非目录只 eprintln/return；
  `tests/runtime/dpu_child.rs` inner-OS 两个测试依赖
  `RHETSIM_INNER_OS_DIR`（全仓 CI/scripts 未设置，恒 skip）；
  `tests/support/mod.rs:140-151` `skip()` 对 `RHETSIM_SKIP_REPORT`
  打开/写入失败用 `if let Ok` 静默忽略。CI 中 closeout/a6/a7/cli-ux
  门禁未被任何 workflow 调用，`dev-platform:.github/workflows/build.yml`
  的 source-gates 只跑 `check_5a_invariants.py`（不带 `--self-test`）；
  `scripts/tests/sim.sh:39-46` 不跑 5a self-test、不跑
  `check-component-deps.sh`，且在 `check-layer-deps.sh` 不可执行时静默
  跳过。
- `validate`/`evidence show` 未拒绝 run-only 检查 flag
  （`subcommands.rs:299,438` 未调用 `reject_inspection_flags`）：
  `rhetsim validate <manifest> --list-domains` 退出 0 并忽略 flag。
- `tests/support/mod.rs:165-168` 把 `RHETSIM_REQUIRE_KVM=false`/`no` 等
  非 `"0"` 非空值都当 required 开启。
- `tools/rhetsim-dbg/src/main.rs:3-7` 只打印 usage，任意参数退出 0；
  `tools/rhetsim-kpu-vm-run/src/main.rs:259,278,290,304` 对 L2 加载/dump
  写用 `.expect(...)`，权限/空间错误 panic 退出 101。
- 分层 gate 小盲区：`rhetsim:scripts/check-layer-deps.sh:160,171` 对
  foundation/simulator 只禁止 simulator/components/entry/tests，未禁止
  依赖 `tools/`；`check-component-deps.sh` 忽略 build-dependencies。当前
  无实际违规。

### 文档漂移

- `docs/design/timing-qos.md:107-108` 声称无 TimingCoordinator 的通用
  路径由事务流自身 arrival 推进 adapter（未实现，见 A3）。
- `docs/architecture/manifest-composition.md:105-108` 仍描述
  `--kpu-model/--ai2d-model` 写旧 `config.model` 与
  `normalize_legacy_fidelity`；实际 `0e16666` 已删除，
  `entry/rhetsim-cli/src/lib.rs:1137-1172` 只映射 fidelity 并读取
  `timing_profile`。
- `docs/design/evidence.md:200-206,237` 仍写 A2 运行时接线为后续项，
  与 `8a8ff67` 已落地矛盾。
- `simulator/rhetsim-control/src/run_dir.rs:15-16` 仍描述已删除的 legacy
  evidence 读取回退。
- `README.md:117,169-174,308`、`README.zh-CN.md`、
  `docs/design/cli-ux.md:48`、`docs/guides/quick-mode*.md`、
  `docs/guides/use-case-handbook*.md`、`templates/*/README.md`、
  `package-rhetsim-release.sh:90-95` 仍称 `rhetsim-cli` 兼容名/入口可用。
- `docs/design/security.md:214` 与实际插件 host DMA 行为矛盾（见 C2）。
- `docs/guides/component-dev-guide.md:226`、`docs/architecture/ip-model.md`
  §6 的 conformance 覆盖声明大于实际（见组件/IP 节）。

## 既往评审项状态（简要）

- **已修复/确认收敛**：A1 主证据门禁（builder + builtin catalog 合并
  provider 后复检；`--plugin`/`--ip` 被同一门禁拒绝非 Functional 无
  ModelDesc）；`simulator -> tests` 层泄漏消除；`3acce54` 共享 scope/
  lifecycle builder，boot/FreeRunning 重复大幅收敛（Option B 的
  RISC-V adapter 保留在 `attach.rs`，仍 `downcast::<RiscvCpu>`/
  `cpu_unit_ids` 只支持 `rhetsim-cpu-riscv`）；锁 helpers
  （`CondvarExt`/`get_mut_or_recover`/`wait*_or_recover`）与
  `reset_bus`/`i2c` 修复；`S13` replayable、KVM `deterministic` 声明、
  `pit_timer` required、`5a` legacy default-scope API、`run_dir` legacy
  fallback、`fidelity` legacy selector、`virtio-console/mmio` stub、
  热点首轮拆分、文档 layering cache 条目/class build 注释均已处理。
- **部分修复/仍开放**：
  - 12-18 #1 kind 特判：部分修复（仍有 `default_behavior` 在
    foundation、`manifest_overrides` x86/virtio、`execute` 作者路径无
    catalog 展开等）。
  - 12-18 #3 A1/A2/A3：A1 主体 fixed；A2/A3 已接线但存在上述语义缺口。
  - 12-18 #4 锁策略：helpers 已修，但 DPU/CLI 生产违规与门禁正则盲区仍
    开放。
  - 12-18 #6 测试/CI：required-mode/skip 主体改好，但静默 skip、CI
    不跑 closeout/golden、golden 文案失效仍开放。
  - 12-17 CPU/runtime：C7（fence_epoch）、S2（per-hart monitor）、
    S1/S3/S4（WFI/wake/Div）、S5（max_steps）、S8/S9/S12/S14 仍开放或
    部分开放。
  - 12-17 DMA/virtio/PCI：C4（通用 PciHost NullMsi）、C5
    （AccessPlatformBackend rx_queue）、C6（MemBus/DmaPort 安全）、
    D1/D2/D3/D4/D7/D8/D9/D11/D12、P1/P2/P7/P9/P10 等仍开放；DPU H11
    PF/VF FLR 部分修复，通用 virtio-pci/slot endpoint 仍无 FLR。
  - 12-17 插件/IP/热插拔：H1/H2/H4/H5/H7/H9/H10/H12/H13、P3/P4/P5/P8
    仍开放；H3/H6/H8/H11 部分修复。

## 建议修复优先级

**P0（阻断，先修）：**

1. 完成 CLI 单二进制收尾：修复/保留 `rhetsim-cli` 兼容 shim（或统一
   移除并更新全部调用点）；修复 `run.sh`、completion 测试；批量更新
   dev-platform 发布 manifest/verify/sdk-release、25 处旧可执行路径、
   golden 标题与文档；CI 加跑 closeout/golden/`--self-test`。
2. 收紧内存/DMA 安全边界：MemBus read/write/read_bytes/write_bytes 统一
   执行 world 与权限强制（Off/Warn 也不能放行只读写入/越权）；DmaPort
   检查整个翻译区间/逐块 security；修正 `SecurityBoundary::check` 与
   MemBus 规则一致；插件 host DMA 接入 DmaPort/initiator/world 或至少
   传绑定 initiator+security 检查。
3. 修复 guest 可触发 panic/OOM：AI2D `job.rs` checked 减法与
   `clamp_index`；NPU/virtio 描述符长度上限与 MemBus preallocation 前
   校验；SDHCI `0x600..0xFFF` 保护与数据长度上限；ARM Flat checked 运算。
4. 修复 MTTCG `fence_epoch` 跨 slice 持久化与共享 `AtomicMonitor`；修复
   RISC-V 冷 FENCE.I 必须失效 JIT 并覆盖默认 `hot_threshold=64` 测试；
   修复通用 PciHost virtio-pci 的 MSI sender/IOMMU 路由。

**P1（语义/契约闭合）：**

5. A2：按 unit 维度收集 observations/metrics/model（或明确单组件限制），
   区分 Deterministic/FreeRunning/KVM 比较规则并按
   `ModelDesc.guarantees` 消费；Fail 模式也写 evidence；补齐 KPU/AI2D
   canonical trace 或诚实降级文档；quick mode 拒绝/支持 `--cross-model`、
   fidelity 覆盖；补多单元/负向/多趟测试。
6. A3：DMA 成功翻译/安全检查后再提交 QoS（或明确 fault 事件规则）；
   generic/free-running 路径接入 adapter 时间推进与 `qos.completion`；
   传真实优先级/class；避免全历史重放（增量/裁剪或明确上限），修复
   Fail 事务计费与 `emitted` 前缀边界；更新/修正 timing-qos 文档。
7. 元数据驱动收尾：把 `behavior` 加入 v1 插件 ABI（或版本化扩展）与
   class/caps 一致性校验；清除 foundation 内置 kind 表或将 fallback
   限制到明确 reference 模式；所有作者 manifest 路径使用
   `expand_with_catalog`/catalog 校验；逐项迁移 DTB/boot_prepare/
   validator/manifest_overrides/free_running 的 kind 判断；A1 在
   `ComponentCatalog::insert`/`add_model_provider`/extra class 入口复检。
8. 运行时并发/调度：修复共享设备组时钟除法、wake hook 覆盖、`smp_claim`
   与并发 `device_poll`；`max_steps` 语义与 `0=unlimited`；free-running
   存在时 timed/event 路径；canonical timeline 单调性；MTTCG WFI/wake、
   Div active_harts、root lifecycle/shared stop；Sv39 TLB 权限失效、PMP
   TOR/Smepmp、跨页访问、ARM JIT/解释器语义对齐、KVM SIGUSR1 竞态、
   load_binary ELF/BSS。
9. DMA/virtio/PCI：virtio-iommu 权限/边界/覆盖配置一致；virtqueue 边界
   校验/used ring 失败处理/feature 协商；DPU IOMMU/FLR stream；MSI-X
   vector/PBA/slot sender；SR-IOV slot 门控；热插拔 realize env 与
   domain None 绑定；IP conformance 增加 MMIO/IRQ/DMA/错误路径用例；
   插件 FFI 错误缓冲指针/panic 隔离。

**P2：** 锁策略剩余违规修复并扩展 `check_5a_invariants.py` 正则/self-test
（`if let Ok`/`match`/`let else`/`map_or`/`try_lock`/嵌套
`wait_timeout`）；清理文档漂移、`run_dir`/README/CLI options 文案；
`conformance` 空报告/stale 目录/UTF-8 截断；`evidence show` observed
覆盖；`--quantum 0` 校验；logging `=` 形式；quick argv[1] 检测；skip
统一化；`tools/rhetsim-dbg`/`kpu-vm-run`；模型语义漂移
（KPU/AI2D/I2C/GPGPU/NPU）、DPU child caps、composite window；继续缩小
热点文件与 `too_many_arguments`（37），补 `SAFETY` 注释与 unsafe 卫生。

## 局限

本轮完成了完整门禁/测试与静态深审，但未重跑系统级 `boot`/`x86-smoke`/
MTTCG boot-matrix/bench；涉及运行期行为的条目（MTTCG 并发、A2/A3 多趟、
KVM 信号竞态等）为源码路径推导，建议按 P0/P1 逐项补最小回归后再合并。
