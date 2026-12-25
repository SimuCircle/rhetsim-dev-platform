# RhetSim 模拟器代码与架构评审报告（2026-12-25，ds-flash）

> 状态：评审记录 · 2026-12-25
>
> 模型戳：`ds-flash`
>
> 评审基准：`rhetsim` @ `1b8b7c534b86dfee00b53344b4d8d0c81067f215`
> （dev-platform `env/versions.toml` 当前 pin，与 `repos/rhetsim` 检出 HEAD 一致）；
> dev-platform @ `9a9060c`（`main`）。
> 范围：71 个 workspace crate，约 15.5 万行生产 Rust（529 个 `.rs`）、
> 9.5 万行测试（`tests/`）、2.0 万行文档；未特殊说明时路径相对 `repos/rhetsim/`。
> 方法：通读 `docs/architecture/*`、`docs/design/*`，重点阅读 `foundation/`
> （core/kit/tcg/pci/plugin）、`simulator/`（manifest/realizer/runtime/
> hotplug/control/external/ip）、`entry/rhetsim-cli`、`entry/rhetsim-builtin`，
> 并抽样 CPU/设备/插件/加速器与测试布局；对 CPU、设备/插件、
> control/CLI/external/tests 三个子系统做了并行只读深审，关键结论回读源码
> 复核。实际运行四套架构门禁及 `--self-test`（全部通过）。
> 本次为只读评审，未修改源码；**未运行**完整 `cargo test --workspace`、
> KVM/ARM 启动或外部适配器进程测试。
>
> 关联：上一轮源码评审
> [`2026-12-22-simulator-review.md`](2026-12-22-simulator-review.md)；
> 积木架构评审
> [`2026-12-22-pluggability-architecture-review.md`](2026-12-22-pluggability-architecture-review.md)；
> 交叉评审
> [`2026-12-25-simulator-review-ds-pro.md`](2026-12-25-simulator-review-ds-pro.md)。

## 1. 总体判断

**架构治理水平明显高于一般同规模 Rust 模拟器；当前主要矛盾不是"没有架构"，
而是契约面的扩张速度超过收敛速度。**

分层依赖、组件模型、Domain/ExecutionScope/Boundary 契约、确定性/证据链、
锁 poisoning 策略都有文档 + 静态门禁 + 测试支撑，且门禁带负例自测；核心
抽象（9 方法 `Unit` + 类型化 capability 注册表、`ComponentClass` +
catalog + model provider）已形成真实契约。另一方面：

- 编排层出现大模块与重复装配（`boundary_ext.rs` 2,709 行、`Session` 1,139
  行 / 35 字段、Realizer 6 个平行入口、两个并行执行引擎）；
- CLI 并未变薄（13,112 行），`SIZE-001` 预算与当前规模仅差约 14 行，实际是
  冻结现状而非驱动收敛；
- 若干契约先建后空置（Data/Reset/Power/Interconnect 总线、`coherence`、
  `network`、内存时序模型等），README 的"8 种总线 first-class"高于实际；
- 新代码正确性缺口高于既有测试覆盖：插件 FFI 错误缓冲区信任插件改写、
  ARM MTTCG/原子/内存序未完成却被暴露、evidence manifest digest 不含 CLI
  overrides、replay 路径未校验（RISC-V fast-TLB 页粒度 PMP 问题属潜伏代码
  缺陷，当前 direct-memory 无生产 setter，见 §3.2.3）；
- 测试与文档策略出现局部漂移（crate-local tests / inline tests 违例、
  MSRV 1.82 vs 实际使用 1.88 API）。

| 维度 | 评价 |
|---|---|
| 分层与依赖治理 | ★★★★☆ 门禁真实、带负例自测；存在正则/路径盲区 |
| 组件/IP 模型与插件 | ★★★★☆ 抽象成熟、测试强；插件 FFI 有高危隔离漏洞；部分契约未兑现 |
| 确定性 / 证据 / replay | ★★★★☆ 设计严谨；manifest digest、replay 信任边界有缺口 |
| CPU 执行后端 | ★★★☆☆ RISC-V 验证扎实；ARM MTTCG/原子/内存序缺口明显 |
| 模块内聚与体量 | ★★☆☆☆ realizer/control/CLI 存在大文件与重复装配 |
| 错误模型 | ★★★☆☆ foundation 良好，编排边界退化为 String |
| 测试架构与 CI | ★★★☆☆ 数量大但集中、不对称；CI 跳过大量 KVM/monitor |
| 文档一致性 | ★★★☆☆ 文档质量高，但存在 MSRV/策略/功能声称漂移 |

定位与最近几轮一致：**继续正确性与验证闭环收敛，不建议继续铺新平台面/新
抽象。**

## 2. 做得好的地方（"不黑"）

### 2.1 架构门禁真实有效

- `scripts/check-layer-deps.sh`（本次实测 63 checked / 71 workspace packages
  ok）、`scripts/check-component-deps.sh`（37 crates ok）、
  `scripts/check-arch-contracts.py`（ARCH-001..006、FOUND-001、UNIT-001/002、
  SIZE-001/002，本地实测 `architecture contracts OK`）、
  `scripts/check-doc-crates.py`（`doc crate lists OK`）全部带 `--self-test`
  并接入 CI；本次 `--self-test` 也全部通过。
- 依赖方向清晰：`rhetsim-core` 仅依赖 `thiserror` + `bitflags`（+可选 serde）；
  `rhetsim-kit` 作为组件 façade 并通过宏隐藏 `linkme`；simulator/control 不
  依赖具体组件；`entry/rhetsim-builtin` 只做链接锚点，组件用
  `register_component!` / `register_model_provider!` 自注册。
- `Unit` trait 已收敛为身份/生命周期 9 个方法（`foundation/rhetsim-core/src/unit.rs`），
  能力经 `unit_capabilities!` 宏注册到类型化 `CapabilityTable`
  （`foundation/rhetsim-core/src/capability.rs`），`UNIT-001`/`UNIT-002`
  棘轮防止能力方法回流。

### 2.2 组件/IP 模型与插件边界

- `ComponentClass` + `ComponentCatalog` + `ModelProvider` + conformance
  harness + 类型化 `ComponentConfig` derive（明确"schema 为工具文档，serde
  为运行时权威"，`foundation/rhetsim-kit/src/config.rs:1-35`）。
- 插件 ABI v1 对 hostile input 有较全面的长度/对齐/版本/指针校验与多层测试
  （`tests/plugin/` 覆盖畸形 descriptor、伪造 userdata/error 指针、非法
  stride、SemVer/ABI 版本、panic error code 等；`tests/plugin/abi.rs` 约
  2,100 行）。
- 设备侧 MSI-X 表、virtqueue 几何/链长/溢出校验、IP 包 digest + 安装门禁
  成色高。

### 2.3 确定性与证据体系设计

- canonical/observed 事件分层、SHA-256 canonical JSON、timeline 因果/关联、
  replay v1 校验、metrics/checker/evidence 分离、host 时间戳只进
  `observed`、evidence 相对路径与 artifact bytes/SHA-256 校验
  （`simulator/rhetsim-control/src/evidence.rs`、
  `foundation/rhetsim-core/src/time.rs`）。
- skip 白名单与报告门禁（`RHETSIM_SKIP_ALLOW` / `RHETSIM_SKIP_REPORT` +
  `scripts/check-skip-report.py`），CI 含 RISC-V compliance/difftest job。

### 2.4 运行时代码卫生

- 锁 poisoning 统一经 `rhetsim_core::sync` 的 `*_or_recover`（本次全仓
  grep 仅 29 处直接 `.lock()/.read()/.write()`，基本是测试 helper、
  `AtomicMonitor` 封装或 stdout 锁）；生产源码 0 个 TODO/FIXME。
- 146 个 `unsafe` 块附近约 140 个 SAFETY 注释，unsafe 集中在
  plugin/FFI、JIT、KVM、libslirp 等合理位置。
- manifest 严格 `deny_unknown_fields`（49 处），按文档形式分类（author/
  layered/expanded）并在结构校验阶段 fail-closed。

### 2.5 测试体量

- `tests/` 9.5 万行、2,126 个 `#[test]`；CI 跑 fmt、
  `clippy --workspace --all-targets -- -D warnings`、4 类门禁、构建、
  `cargo test --workspace` + RISC-V compliance job。RISC-V 有 Spike
  级 difftest、随机 JIT/解释器对齐测试与 MTTCG 原子测试。

## 3. 当前存在的问题

### 3.1 Critical/High：插件 FFI 与外部传输安全

#### 3.1.1 插件 host 错误缓冲区信任插件改写 → 越界写 / 任意地址写

- **证据**：`foundation/rhetsim-plugin-host/src/host.rs:169-187` 的
  `set_error` 只比较 `RhErrorV1*` 指针地址等于当前 host 安装的 error
  buffer，然后直接信任该结构内的 `error.message` 与
  `error.message_capacity`（上限 `RH_MAX_ERROR_BYTES = 4096`，
  `foundation/rhetsim-plugin-abi/src/lib.rs:29`）。调用方实际分配的均是
  512 字节栈缓冲：`host/src/unit.rs:138-139,215-216`、
  `host/src/class.rs:361-362`、`host/src/loader.rs:99-100`。
- **影响**：插件在一次 host→plugin 回调期间可以改写传入的 `RhErrorV1`
  字段，再调用 host 回调触发 `set_error`。实际拷贝长度为
  `min(message.len(), error.message_capacity)`；插件同时改写 `error.message`
  指针（可指向任意地址或栈缓冲尾部）并放行容量后，`copy_nonoverlapping`
  会将 host 错误消息写入插件指定的地址或越过 512 字节栈缓冲（单改
  `message_capacity = 4096` 在 host 消息超过 512 字节时同样会溢出）。这与
  `docs/design/runtime-safety.md` §2 声称的"伪造指针绝不解引用、容量不得
  超过 buffer 长度"矛盾。
- **建议**：host 在 TLS 中同时保存期望的 `message_ptr` 与 `capacity`，
  `set_error` 校验两者均等于 host 自己的值，并把容量上限改为实际 buffer
  大小（512），不要只信 `error.message_capacity`。

#### 3.1.2 External 适配器写超时被阻塞描述符细节绕过

- **证据**：`simulator/rhetsim-external/src/transport.rs:236-245,293-305,323-364`
  先 `poll(POLLOUT)` 到 deadline，然后对整段剩余 frame 调阻塞
  `libc::write`；整个 crate 没有任何地方把 socket/pipe 设为
  `O_NONBLOCK`（全 crate 无 `nonblocking`/`O_NONBLOCK`）。frame 最大
  `MAX_FRAME_PAYLOAD` 为 1 MiB，可超过管道/套接字缓冲。
- **影响**：对端不消费时 `write` 会阻塞超过配置超时；若超时后有部分写出，
  还会让流不同步。测试只覆盖小 frame。另：`transport.rs:100-112,169-204`
  等待 Unix socket 连接时不检查 `child.try_wait()`，适配器立即退出会傻等
  到超时；`terminate_child` 只杀直接子进程，未建进程组。
- **建议**：描述符设为非阻塞并循环 `write` + `poll`，或限制单次写并在
  超时后显式标记连接失败（关闭 transport 防 desync）；等待连接时轮询子
  进程退出；使用进程组清理；补大 frame + 不消费对端的超时测试。

### 3.2 High：CPU 执行模型正确性缺口

以下均为静态阅读确认的实现问题（未在本次评审中做运行时复现）：

#### 3.2.1 ARM MTTCG 未真正接线，但暴露 `mttcg_hart` 能力

- **证据**：`components/cpu/rhetsim-cpu-arm/src/engine/mttcg.rs:73` 的
  `enable_mttcg` 为空实现；ARM 独占状态只在本地 `state.exclusive`，
  没有 RISC-V 的共享 `AtomicMonitor`/`fence_epoch`；`invalidate_icache`
  只清本地 JIT（`cpu/ops.rs:249-322`）。ARM 仍暴露 `mttcg_hart`
  capability（`cpu/unit.rs:182-184`）。
- **影响**：same-value/ABA store 或监控粒度内其它字节的 store 可让过期
  STXR 保留成功；hart 间指令缓存失效不传播。运行时可以把未完成的 ARM
  后端挂在 free-running 引擎上。

#### 3.2.2 ARM JIT LSE 原子与内存序不一致

- **证据**：`engine/jit/helpers.rs:316-363` 的 `FP_HELPER_ATOMIC`/`CAS`
  只持有进程级 `lse_lock`，先 `mem_read_checked` 再 `mem_write_checked`
  （两次独立总线锁）；普通 load/store 与 DMA 不取该锁。
  `engine/jit/emit/memory.rs:252-297` 对 `Atomic`/`Cas` 显式
  `acquire: _, release: _`；`Ldapr` 无 DMB。ARM 解释器 `Ldar`/`Stlr` 不插入
  barrier，`exclusive_load(_acquire)`/`exclusive_store(_release)` 忽略标志
  （`cpu/ops.rs:265-322`、`isa/execute/memory.rs:338-380`）；RISC-V
  `Instruction::Amo { aq: _, rl: _ }` 同样丢弃并直接 `amo_checked`
  （`isa/execute.rs:548-595`）。
- **影响**：多 hart/MTTCG 下 JIT LSE 与普通 store 可交错导致丢失更新或
  CAS 基于过期值成功；release/acquire 语义在宿主重排下失效，JIT 与解释器
  行为也不一致。

#### 3.2.3 [潜伏] RISC-V JIT fast TLB 页面粒度，后续访问绕过 PMP/大小检查

- **证据**：`engine/runner.rs:48-68` 的 `fill_fast_tlb` 只缓存
  `va_page → addend`；`engine/jit/emit/memory.rs:7-60,79-145` 命中时仅检查
  页内不跨界与有无 LR reservation，不再校验 PMP 或映射权限。PMP 区域
  最小粒度可到 4 字节。**当前为潜伏缺陷（生产不可达）**：`set_direct_memory`
  只在 `foundation/rhetsim-core/src/boot.rs:132`（trait 默认实现）与
  `components/cpu/rhetsim-cpu-riscv/src/cpu/unit.rs:34-38` 定义，全仓无生产
  调用方；`dram_host_ptr` 初始化为 `None`（`cpu/state.rs:106`）且仅在
  `set_direct_memory` 内赋值，`enable_mttcg_raw` 亦无生产调用链，因此
  `fill_fast_tlb` 不会写入、fast TLB 命中路径当前不可达（与 ds-pro §6 确认
  的慢路径 `pmp::check` 包络修复不矛盾）。
- **影响**：若未来重新启用 direct-memory fast TLB，同页内不同偏移/大小的
  后续访问（跨子页 PMP 边界）可能绕过首次访问所做的 PMP 检查；guest 配置的
  子页 PMP 安全边界可被绕过。重新启用前必须修复。

#### 3.2.4 其他执行后端问题

- **ARM JIT 不受指令预算约束**：`engine/jit/frontend.rs:198-206` 调
  `TcgEngine::execute`（无界），而 RISC-V 在
  `engine/jit/frontend.rs:430-441` / `engine/runner.rs:253` 使用
  `execute_bounded`；ARM 单个 block 可超出 quantum 预算最多约 128 条指令。
- **JIT 编译失败 panic**：`foundation/rhetsim-tcg/src/host_backends/mod.rs:57-69,139-169`
  对 `declare_function`/`define_function`/`finalize_definitions` 全部
  `unwrap`，且 `enable_verifier=false`，与 `TcgEngine` 的 `fallbacks` 设计
  不一致；未支持/前端 bug 会把翻译失败变成进程 panic。
- **错误被吞掉**：ARM `mem_read` 使用 `unwrap_or(0)`、`mem_write` 忽略总线
  结果（`cpu/memory.rs:58-69`）；SVC 路径用 `mem_read` 重取指令，总线错误
  会退化为 `Undefined` 而非访问 fault。RISC-V `phys_read_mem` 同类。
- **验证不对称**：ARM 无随机 difftest、无 ISA compliance、无 MTTCG 测试；
  x86 KVM 测试在 CI 白名单中全部 skip（见 3.6.2）。
- **注释级 unsafe 契约**：RISC-V/ARM `jit_step` 从 `&mut self` 取裸指针，
  helper 内重建 `&mut Cpu` 而外层 `&mut self` 在 `jit.execute` 后仍被使用
  （`riscv/engine/runner.rs:161-215`、`arm/engine/runner.rs:90-145`）；x86
  `GuestMemory` 用 `usize` 存裸指针并跨 vCPU/DMA 非同步
  `copy_nonoverlapping`（`cpu-x86/src/kvm/memory.rs:25-111`）。
- **进程级信号/锁**：x86 KVM 用 `OnceLock` 永久替换进程 SIGUSR1
  （`cpu-x86/src/kvm/smp.rs:25-53`），嵌入式库使用会抢占宿主信号；ARM
  `lse_lock` 是进程级 `OnceLock<Mutex<()>>`（`arm/cpu/ops.rs:21-24`），
  多个 CPU 实例互相争用且无法按仿真隔离。

**建议**：在 ARM CPU 共享 monitor/epoch 与内存序补齐前，先移除或拒绝 ARM
的 `mttcg_hart` 暴露；补齐 aq/rl 语义；ARM JIT 改用 `execute_bounded`；
JIT 编译失败返回 `None` 回退解释器。（潜伏项）重新启用 RISC-V
direct-memory 前，将 fast-TLB 的访问大小/权限或 PMP 区域纳入 entry/命中
检查并补子页 PMP 测试（见 §3.2.3）。

### 3.3 High/Medium：证据与 replay 完整性

#### 3.3.1 manifest digest 不覆盖 CLI boot overrides

- **证据**：`entry/rhetsim-cli/src/boot/platform.rs:185-194` 只对
  `expanded` clone 应用 `apply_boot_overrides` 并保存为
  `RunPreparation.expanded`；`RunPreparation.document` 仍是原始文档
  （`boot/platform.rs:151-156,230-243`）。`monitor/metadata.rs:103-108` 的
  `manifest_digest(document)` 重新展开原始文档计算 digest；
  `run_document.rs:635` 用它生成 evidence metadata；
  `replay.rs:393-403` 用它校验 replay 输入。
- **影响**：manifest/scenario 路径上 `-m`、`--virtio-blk`、`--append`、
  firmware/kernel 等 CLI 覆盖改变实际拓扑，但 evidence 记录相同 manifest
  digest；replay 输入校验会放行与原始运行不同的覆盖组合，随后才以难解释
  的 timeline mismatch 失败。

#### 3.3.2 replay 加载 timeline 路径未做 bundle 边界校验

- **证据**：`simulator/rhetsim-control/src/replay.rs:328-342` 直接使用
  evidence JSON 的 `timeline.path`：绝对路径直接采用，相对路径直接
  `join` 到 bundle 目录，未调用同文件的 `safe_artifact_path`（`:596-609`）。
- **影响**：evidence digest 是无密钥 SHA-256 且可重算，构造的 evidence 可让
  `--replay` 读取并解析任意宿主文件作为 canonical timeline；与其他
  artifact 的路径安全策略不一致。

#### 3.3.3 replayability 忽略外部适配器边界

- **证据**：`simulator/rhetsim-control/src/execute.rs:51-63,106-123` 的
  `replayable_from_parts` / `BuiltPlatform::is_replayable` 只检查 scope 模式、
  free-running/KVM 与非确定性模型，不检查 `platform.boundaries()`。
- **影响**：带 `qemu`/`systemc`/`rtl` 外部进程适配器（含墙钟超时）的
  ExternalDomain 跑完仍可能标记 `replayable=true`，`--replay` 对其作出
  错误的确定性承诺。

#### 3.3.4 canonical timeline digest 双实现已分叉（转义差异）

- **证据**：`foundation/rhetsim-core/src/time.rs:687-703` 的手写
  `json_escape` 对 U+0008/U+000C 输出 `\u0008`/`\u000c`；而
  `simulator/rhetsim-control/src/evidence.rs:132,152` 使用
  `serde_json::to_string`（输出 `\b`/`\f`，已核对 serde_json 转义表）。
  replay 在 `replay.rs:521-528,386-398` 用后者重算 digest 并与 timeline
  header 的 `canonical_digest` 比较。
- **影响**：事件 detail/kind/correlation_id 含退格或换页符时，replay 会对
  合法 evidence 误报 `Integrity` 失败。根因是 canonical JSON/digest 存在
  两套实现。

**建议**：evidence manifest digest 改为基于实际应用过 overrides 后的文档
（并记录 overrides 摘要）；replay 对 timeline 路径复用 `safe_artifact_path`；
`replayable` 纳入 boundary kind/adapter；canonical JSON + digest 收敛到
core 的单一实现。

### 3.4 Medium：架构、内聚与分层漂移

#### 3.4.1 编排层大模块与 Realizer 入口重复

- `simulator/rhetsim-realizer/src/boundary_ext.rs` 2,709 行，混放 7 种
  boundary kind；`ExternalInner`（`:987-2168`）约 1,200 行把协议状态机、
  事件应用、指标、timeline、故障处理塞在同一 impl。
- `simulator/rhetsim-control/src/session.rs` 1,139 行，`Session` 结构 35 个
  字段（`:221-266`）混合命令队列、状态机、evidence metadata、timeline 关联、
  metrics/checker/slot/IP/catalog；`replay.rs` 1,012 行、`free_running.rs`
  889 行。
- `Realizer` 有 6 个平行入口（`realizer/mod.rs:122,158,217,227,243,362,375,436,451`、
  `realizer/domain.rs:47`），每个都重复 `expand_composites / check_expanded /
  plan_scopes / domain_plan / SharedPlan / BoundarySet / domain_worlds /
  SharedServices` 等约 60 行装配；`build_platform` 已 validate+expand 后
  进入 `realize_expanded_author` 还会再 `check_expanded`（`realize_with_dir`
  同样双重校验）。
- 两个并行执行引擎：批处理阻塞路径（`execute/run.rs:89-302`）与 Session 的
  `SchedulerRuntime`（`execute/runtime.rs:32-74,160-199`）各自建 scheduler、
  挂 scope/lifecycle、同步 boundary、推进 quantum；已经分叉（session 路径用
  `run_default`、hotplug step 在 Session 中 vs 阻塞循环内）。
- `entry/rhetsim-cli` 13,112 行（55 文件），含 quick 模式、authoring、
  profiles、replay 前端、monitor/QMP、boot 运行时、report 渲染；
  `boot/platform/hooks.rs` 845 行；`boot/platform.rs:56-156` 的
  `PreparedBoot`/`BootPlatformHooks`/`BootShared`/`RunPreparation` 是大型
  运行时状态。`scripts/check-arch-contracts.py:311-316` 的预算
  `ENTRY_CLI_SOURCE_LINE_BUDGET = 13126`、boot `3773` 与当前 `13112`/`3759`
  仅差约 14 行——ratchet 冻结的是现状。monitor 与 replay 的
  session/IP/run-dir/console/metadata 装配近乎重复
  （`monitor/runner.rs:96-167` vs `replay.rs:503-535,632-660`）。

**建议**：抽 `PreparedDocument/RealizePipeline` 消掉 Realizer 入口重复；
`boundary_ext` 按 kind 拆子模块；`Session` 拆成 evidence/command/runtime
绑定子结构；把 boot 运行时与 quick 产品逻辑迁回 control/realizer，CLI 只留
argv→Request 与渲染；预算改成递减目标；合并批处理/Session 执行引擎。

#### 3.4.2 Boundary 胖 trait 与 hotplug 类型擦除逃逸

- `foundation/rhetsim-kit/src/boundary.rs:435-545` 的 `Boundary` trait 有
  25 个方法（111 行），可选能力靠默认返回 `NotSupported`/`None` +
  `BoundaryCapabilities` 位图；与 `Unit` 已收敛为窄接口 + capability 注册表
  的方向相反。
- hotplug 用 `Any` 抹掉 `PciHost`：`simulator/rhetsim-control/src/execute.rs:203-216`
  把 `&mut PciHost` 转成 `&mut dyn Any` 放进 `SlotRealizeEnv`，组件侧
  `components/virtio/rhetsim-virtio/src/pci.rs:1120-1124` 再
  `downcast_mut::<PciHost>()`。这正是 `ARCH-005` 想禁止的类型逃逸，但门禁
  正则（`scripts/check-arch-contracts.py:60-65`）只匹配 `.downcast::<`、
  `.into_any(`、`.shared_handle(`，漏掉 `downcast_mut` 与 `as &mut dyn Any`。

**建议**：按 capability 拆 sub-trait 或把可选能力移出 `Boundary` 主 trait
（至少 power/security/qos/function-reset）；hotplug 提供类型化 PCI host
接口；ARCH-005 增加 `downcast_mut`/`dyn Any` 规则。

#### 3.4.3 架构相关策略泄漏进通用 control/CLI，override 硬编码单平台拓扑

- `simulator/rhetsim-control/src/builtin_presets.rs:128-134` 解析 x86
  `HdrS`/0x55AA 头，`:235-259` 维护硬编码 RISC-V profile 白名单，
  `:574-850` 构造 x86 quick manifest 拓扑（855 行 / 预算 866）；
  `request.rs:194-284` 把 `X86Overrides`、RISC-V-SoC 字段直接塞进通用
  `Overrides`/`Request`；`entry/rhetsim-cli/src/quick.rs:16` 内嵌
  RISC-V `DEFAULT_BOOTARGS`。这与 `docs/architecture/layering.md` 的"CPU
  profile 表归 CPU 组件、control 通用编排"不符，现有 ARCH 规则检测不到。
- `simulator/rhetsim-control/src/manifest_overrides.rs` 硬编码 PCI
  ECAM/MMIO 基址、INTx 行号、`plic-irq` 总线 id，并用"第一个非
  TimerSource 的 IrqProvider"当 PLIC（`:65-69,171-180`）；virtio-mmio
  设备的创建包在 `if let Some(plic)` 内（`:302-360` 等），没有 PLIC 的
  manifest 上 `--virtio-blk/--virtio-net` 被静默丢弃并返回成功；同一批
  PCI 窗口常量在 `execute/hotplug.rs:31-34` 重复。

**建议**：把 x86/RISC-V profile 归一、payload 分类、quick 拓扑与 device
override 下发到 CPU/board 组件的 `ComponentBehavior`/`MachineProvider`；
无 IRQ provider 时报错而非静默丢弃；统一 PCI 窗口常量来源。

#### 3.4.4 契约广度远超使用面（空置抽象）

- README 宣称 "Eight bus types … as first-class citizens"，但
  `DataBus`/`ResetBus`/`PowerBus`/`InterconnectBus` 只在 realizer 构造并存入
  `BusSet`（`realizer/domain.rs:481-499`、`realizer/platform_model.rs:8-14`），
  全仓无运行时消费者；`IrqBus` 也仅零星使用。
- `foundation/rhetsim-core/src/coherence.rs`（65 行）除 `lib.rs:11` 声明外
  0 引用；`network.rs` 0 引用；`dataflow` 仅被 `DataBus` 使用；
  `TimingModel` 只有 K230 的 KPU/AI2D perf 两个模型实现；
  `TransactionEngine` 仅 GPGPU 使用。
- `Dram`/`Sram` 声明 `Analytical/Loose/Approximate` 模型与 `ACCOUNTING`
  保障（`components/memory/rhetsim-mem-dram/src/lib.rs:446-464`），但
  `Dram::with_timing` 的参数在 `MemTarget` 读写路径从未被读取；
  `DramTransaction` 只有测试构造（`grep` 全仓仅 `tests/` 引用）；SRAM 同类
  声明无 timing 实现；内存 conformance 没有 cross-model 用例。

**建议**：标注 experimental/unimplemented 或删除/defer，并同步 README 与
descriptor；内存时序要么接线到访问路径，要么降级模型声明。

#### 3.4.5 架构门禁的结构性盲区

- `scripts/check-arch-contracts.py:142-159`：`strip_tests` 从第一个
  `#[cfg(test)]` 直接截断后续全部内容；`iter_sources` 跳过任何包含
  `/tests/` 或 `tests.rs` 的路径——放到后续模块或测试命名文件中的生产
  代码对所有 ARCH 规则与 SIZE 预算不可见；所有规则是单行正则（`:24-79`）。
- `scripts/check-layer-deps.sh` 的 `path_layer` 只识别 6 个顶层目录，其他
  顶层目录的 workspace crate 既不被检查来源也不被检查目标。
- `scripts/check-doc-crates.py` 只检查 crate 名 token 是否出现在文档中，
  不校验描述真实性。

**建议**：ARCH-005 加 `downcast_mut`/`dyn Any` cast；`strip_tests` 改为仅
剔除 `#[cfg(test)] mod ... { ... }` 块；layer gate 对未知顶层目录报错；
预算设递减目标（并记录基线日期）。

### 3.5 Medium：组件生命周期、模型声明与设备健壮性

- **Memory 类绕过 Unit 生命周期**：realizer 对 `ComponentFactory::Memory`
  只产出 `BuiltMemory { target, host }`（`realizer/domain.rs:259-306`），
  不把对象注册为 `Unit`；`Sram`/`Dram`/`Gddr` 实现的 `Unit::reset` 零填充
  永远不会被调用，conformance 也显式跳过 memory 类的
  reset/unrealize（`rhetsim-component-conformance/src/conformance.rs:126-130`）。
- **SDHCI 契约不一致且被豁免掩盖**：`Sdhci::kind() == "sdhci"`
  （`components/storage/rhetsim-io-sdhci/src/lib.rs:473-475`）而 class kind
  是 `"rhetsim-io-sdhci"`（`:629`）；`realize` 忽略 IRQ 查找失败
  （`:477-481`），设备可在中断未接的情况下运行；conformance 在
  `tests/conformance_coverage.toml` 被 waiver。
- **性能模型通过 conformance 但不产出结果**：KPU/AI2D perf 模型文档明言
  从不执行计算、不写 guest memory（`components/accel/rhetsim-kpu-k230-perf/src/device.rs:1-15`），
  却声明 `ModelGuarantees::EVENT_TIMED`（`provider.rs:68-71`，
  `io_contract=true`）；conformance 的 cross-model 检查只校验事件非空与
  声明指标，不能发现输出缓冲未写。
- **Conformance 覆盖**：`tests/conformance_coverage.toml` 为 23 covered /
  28 waived，waiver 包括 SDHCI、i2c、mailbox、rng、hotplug、K230 media、
  DPU children、x86 设备等。
- **virtio PCI DMA world 硬编码**：`components/char/rhetsim-virtio-rng/src/lib.rs:198-202,253-257`
  与 `virtio-console/src/lib.rs:350-354,407-411` 的 PCI 路径把
  `DmaPortGuestMem` 的 world 硬编码为 `SecurityWorld::Normal`，与共享
  `rhetsim-virtio/src/pci.rs:895-899,988-991,1041` 使用 `ctx.world`
  不一致；非 Normal 域下的 IOMMU DMA 会按错误 world 校验。
- **guest 可控无界增长**：virtio-iommu ATTACH/MAP 无上限
  （`components/virtio/rhetsim-virtio/src/iommu.rs:82-86,131-137`；core
  映射向量线性扫描 `foundation/rhetsim-core/src/iommu.rs:651-668`）；
  `Uart::push_input` 与非 console TX 输出无界
  （`components/io/rhetsim-io-uart/src/lib.rs:190-195,505-507`，virtio-console
  有 64 KiB 上限）；内存大小来自 manifest 直接 `vec![0u8; size]` 无上限
  （`mem-sram:231-236`、`mem-dram:468-479`、`mem-gddr:177-197`、
  `virtio-blk:250-252`）——manifest 视为可信，严重度低。
- **slirp 使用宿主墙钟**：`components/net/rhetsim-virtio-net/src/user.rs:65-69,488-495`
  用宿主 `Instant` 实现 libslirp 的 `clock_get_ns`，TCP 定时/重传依赖宿主
  调度，破坏确定性。

**建议**：内存类经 `Unit` 注册或提供显式 memory reset 契约；修正 SDHCI
kind/IRQ 并移出 waiver；perf 模型在 guarantees 中明确"纯延时/无数据面"或让
conformance 校验输出内存；virtio-rng/console 改从 `ctx.world` 读取 world；
为 IOMMU/UART 队列加容量上限；slirp 时钟接入仿真时间源。

### 3.6 Medium：测试架构、错误模型与运行时边界

#### 3.6.1 测试布局集中、公共 API 膨胀、政策已漂移

- 唯一 `rhetsim-tests` 包 + `autotests = false` + **292 个显式 `[[test]]`**
  与 72 个 dev-dependencies（`tests/Cargo.toml`）；全仓仅 5 个生产源文件有
  inline `#[cfg(test)]`。`tests/README.md` 明确禁止 crate 级 `tests/` 与
  inline 测试。
- 后果：只能测公开 API → CPU 组件暴露约 456 / 331 个 `pub` 项
  （`rhetsim-cpu-riscv` / `rhetsim-cpu-arm`，粗略统计），所有子模块 `pub`
  （`lib.rs` 注释称 "Compatibility module paths kept stable for external users
  and tests"）；私有逻辑无法单测；300 个测试二进制带来编译/链接与发现成本。
- 政策已被新代码打破：`simulator/rhetsim-external` 同时有 crate-local
  `tests/`（3 文件 14 个测试）和 5 个文件里的 13 个 inline `#[test]`
  （`frame.rs:170`、`transport.rs:1459`、`client.rs:459`、`message.rs:1037`、
  以及 `control/stdin_raw.rs:33`）；没有门禁检查。

#### 3.6.2 CI 覆盖盲区

- `.github/workflows/ci.yml:21-34` 允许 ~30 个 skip label，包括全部
  `x86 KVM ...` 测试与 monitor/dev monitor/guest poweroff CLI 测试；
  `check-skip-report.py` 只校验 skip label 在白名单内，不要求执行这些测试。
  `cpu-compliance` job 只覆盖 RISC-V ISA/Spike。
- 结合 3.2 的 ARM 测试缺口：ARM/x86 与真实 Linux/MTTCG 路径在 PR CI 中
  基本不执行，只在本地或受管主机验证。

#### 3.6.3 错误模型在编排边界 String 化

- 全仓仍有 **287 处 `Result<_, String>`**，集中在 control/hotplug/CLI/
  组件 conformance（如 `hotplug/container.rs` 18 处、`control/session.rs`
  12 处、`execute/hotplug_domain.rs` 11 处、`boot/platform/hooks.rs`
  11 处）；`SessionRuntime`（`session.rs:142-198`）、`PlatformHooks`
  （`execute.rs:277-315`）、`build_platform`（`execute/build.rs:59`）、
  hotplug container（`hotplug/container.rs:17-80`）均返回
  `Result<_, String>`。
- `foundation/rhetsim-core/src/error.rs` 还保留旧别名
  `OmniError`/`OmniResult`。

#### 3.6.4 隐藏环境变量、全局状态与内存/时间边界

- 生产热路径/状态路径散落未文档化的 `RHETSIM_*` 开关：
  `RHETSIM_VIRTIO_DEBUG`（`virtio-net/src/lib.rs:160,255,268,543,566`，
  逐包/逐访问查 env + eprintln）、`RHETSIM_X86_DEBUG`
  （`foundation/rhetsim-pci/src/host.rs:385,423,480,534`，每次 ECAM 读取）、
  `RHETSIM_INTX_DEBUG`、`RHETSIM_IOMMU_DEBUG`、`RHETSIM_SLIRP_DEBUG`、
  `RHETSIM_JIT_HOT`（`foundation/rhetsim-tcg/src/engine.rs:383`，改变编译
  阈值）、`RHETSIM_RVV_CENSUS`
  （`components/cpu/rhetsim-cpu-riscv/src/isa/rvv_census.rs:40`，OnceLock
  全局写文件）、`RHETSIM_JIT_STATS`。绕过 tracing/timeline；部分影响执行/
  时序但未进入 evidence。
- `Timeline.events: Vec<TimelineEvent>` 无上限（`foundation/rhetsim-core/src/time.rs:249`），
  而 `MemChecker` 4096（`checker.rs:106`）、Session 事件 4096
  （`session.rs:36`）；external boundary 每次 mem 访问记录 observed 事件，
  长跑可无限增长；`Session::push_event` 满时 `remove(0)` O(n)
  （`session.rs:1118-1129`）。
- `BusSet` 使用 `HashMap<String, _>`（`realizer/platform_model.rs:8-14`），
  `IrqRouter`/`SyncBus` 亦用 HashMap；当前消费点要么排序要么取单一元素，
  但破坏了仓库大量 `BTreeMap`/显式排序的确定性纪律。
- `MttcgTuning::ticks_to_ns` 用 `ticks * (1e9 / hz)`
  （`simulator/rhetsim-runtime/src/mttcg.rs:97-101`），timebase 不整除 1e9
  时有累积误差（当前 10 MHz 参考平台无影响；timebase 来自 DTB
  `entry/rhetsim-cli/src/boot/platform/prepare.rs:230`）；`boot/console.rs`
  多处 `timebase_hz / 1000` 同理。
- `Dram::host_info` 从 `RwLock` 读 guard 的 `&Vec<u8>` 取指针转 `*mut`
  （`components/memory/rhetsim-mem-dram/src/lib.rs:107-109,150-160`），JIT
  fast-TLB 直接写该指针；后续任意 `Dram::write` 取得 `&mut Vec` 会按 Rust
  别名规则使该裸指针 provenance 失效（单线程隐藏，Miri/Stacked Borrows
  会报；该 direct-memory/fast-TLB 路径当前为潜伏，`set_direct_memory` 无生产
  调用方，见 §3.2.3，重新启用前需一并修复）。建议改用 `UnsafeCell` 存储或
  一次性从 `&mut` 取指针且避免再创建别名。

**建议**：拍板测试布局政策（推荐允许 crate 内私有 inline 单测、跨 crate
行为测试留在 `tests/`），并加门禁（当前 `rhetsim-external` 已违规）；评估
合并/拆分 292 个 test target；为 ARM 增加基本 difftest/MTTCG 测试，为
KVM/monitor 配一个有 KVM 的 CI runner 或明确本地门禁职责；错误类型在
control/hotplug/CLI 边界统一并移除 `Omni*` 别名；隐藏 env 收口到 CLI
配置/`tracing` 过滤并记录进 evidence；Timeline 加容量上限或采样策略；
`Ticks→ns` 用 `u128` 计算。

### 3.7 Low：文档漂移与源码小重复

- **MSRV 不一致**：README 声称 Rust 1.82+（`README.md:8,48`），代码使用
  `slice::as_chunks`（1.88 稳定）至少 7 处：`foundation/rhetsim-core/src/digest.rs:95`、
  `foundation/rhetsim-fdt/src/dts.rs:50`、`foundation/rhetsim-fdt/src/lib.rs:187`、
  `components/accel/rhetsim-npu-selfdef/src/compute.rs:130`、
  `simulator/rhetsim-external/src/message.rs:1014`、
  `components/storage/rhetsim-disk-image/src/qcow2.rs:173,217`；各
  `Cargo.toml` 无 `rust-version`。CI 用 stable 所以未暴露。
- `rhetsim-manifest` 被描述为 data-only，但 `simulator/rhetsim-manifest/src/lib.rs:39-42`
  re-export `Boundary/ExecutionScope/PowerGrant` 等运行时契约类型（影响小，
  文档与导出 API 不符）。
- manifest 诊断通过错误文本启发式匹配 identifier/field 来附 `file:line`，
  找不到退回 `:1:`（`simulator/rhetsim-manifest/src/diagnostics.rs:20-60`），
  多层/重复标识符可能定位不准。
- 源码小重复：`simulator/rhetsim-dtb` 的 `lib.rs` 与 `overlay.rs` 重复
  `PendingProperty/phandle_key/node_at/SystemDescSink` ~100 行；FNV-1a 哈希
  在 `foundation/rhetsim-core/src/time.rs:676`、KPU report
  （`components/accel/rhetsim-kpu-k230-model-api/src/report.rs:81`）、
  K230 pipeline（`.../rhetsim-k230-pipeline-perf/src/pipeline.rs:89`）、
  AI2D report、qcow2、rhetsim-test report 各写一遍（`core::digest` 只有
  sha256）。
- `core/capability.rs` 1,100 行 capability 注册表 + 30 多个能力在表字段、
  宏分支、trait、`UnitCaps` 位图中多处重复声明；新增能力需改多处（虽然
  `UNIT-001` 保护了 `Unit` trait 稳定）。可考虑表驱动/生成宏简化。
- `quick_presets::require_device` 在缺失内嵌模板时 `panic!`
  （`simulator/rhetsim-manifest/src/data/quick_presets.rs:56-58`）——属于
  编译期数据不变量，但仍是生产路径 panic。

**建议**：声明 `rust-version` 并修正 README；对齐 manifest 层描述；诊断
长期改为 span 保留解析；清理上述重复；`core::digest` 提供统一 hash 工具。

## 4. 建议优先级（收敛路线）

1. **安全与正确性先修**
   - 插件 host `set_error` 校验 host 自己的 buffer 指针/容量（3.1.1）。
   - External transport 改非阻塞写 + 超时；等待连接时检查子进程退出；杀
     进程组（3.1.2）。
   - ARM 未完成 MTTCG/原子/内存序前不要暴露 `mttcg_hart`；补齐 aq/rl 语义
     与有界 JIT 执行（3.2）。（潜伏项：重新启用 direct-memory 前修复
     RISC-V fast-TLB 的 PMP/大小检查，见 §3.2.3。）
   - Evidence：manifest digest 覆盖实际 overrides；replay 校验 timeline
     路径；`replayable` 纳入 external boundary；统一 canonical JSON/digest
     实现消除 `\b/\f` 差异（3.3）。
2. **门禁补洞与体量收敛**
   - ARCH-005 加 `downcast_mut`/`dyn Any`；修 `strip_tests` 截断与
     `/tests/` 跳过；layer gate 未知顶层目录报错；SIZE 预算改为递减目标。
   - 拆 `boundary_ext.rs`、`Session`，统一 Realizer 入口与
     `PreparedDocument`，合并批处理/Session 执行引擎；把 boot/quick 产品
     逻辑从 CLI 移回 control/realizer（3.4.1-3.4.3）。
3. **契约收敛**
   - 处理未使用的 Bus/coherence/network/TimingModel/内存时序声明：删除、
     标注 experimental 或接线；
   - 以 capability 拆分 `Boundary` 可选能力；修正 SDHCI kind/IRQ、virtio
     PCI 的 `SecurityWorld::Normal` 硬编码；把 memory 生命周期纳入
     reset/unrealize 或明确豁免；让 perf 模型 guarantees 与行为一致
     （3.4.2、3.4.4、3.5）。
4. **错误与可观测归一**
   - 编排边界统一错误类型；隐藏 env 收口；Timeline 容量上限/采样策略；
     `Ticks→ns` 用 `u128`；`Dram` 原始指针改 `UnsafeCell` 模型
     （3.6.3-3.6.4）。
5. **测试与文档**
   - 拍板测试布局政策并加门禁；为 ARM 补 difftest/MTTCG 测试与 KVM/monitor
     CI 策略；修 README MSRV/8-bus 声称、manifest 层描述（3.6.1-3.6.2、3.7）。

## 5. 说明

- **实测门禁结果**：
  `scripts/check-layer-deps.sh` → `layer-deps: 63 checked package(s), 71 workspace package(s) ok`；
  `scripts/check-component-deps.sh` → `component-deps: 37 crate(s) ok`；
  `python3 scripts/check-arch-contracts.py` → `architecture contracts OK`，
  `--self-test` → `arch-contracts self-test: ok`；
  `python3 scripts/check-doc-crates.py` → `doc crate lists OK`；
  `bash scripts/check-layer-deps.sh --self-test` → `layer-deps self-test: ok`。
- **未执行**：`cargo test --workspace`、`cargo clippy`、`cargo fmt`、真实
  Linux 启动、Spike/riscv-tests difftest、KVM/ARM 启动、外部适配器进程
  测试。3.2 的 CPU 正确性结论来自源码静态阅读；建议按项补复现/回归测试后再
  收口。
- 评审为只读：未修改 `repos/rhetsim` 与 dev-platform 源码；本报告与
  `docs/README.md` 索引行是唯一产出。
- 行号基于 `rhetsim @ 1b8b7c53`；后续修复后行号可能漂移，以代码语义为准。
