# RhetSim 模拟器源码评审报告（2026-12-25 · ds-pro）

> 状态：评审记录 · 2026-12-25
>
> 评审基准：`rhetsim` @ `1b8b7c53`（dev 最新，与 dev-platform `env/versions.toml`
> pin `1b8b7c534b86dfee00b53344b4d8d0c81067f215` 一致），工作树
> `workspace/instances/riscv-virt/src/rhetsim`（分支 `external-adapters-conformance`，
> 干净；与 `repos/rhetsim` 同 commit、结论等效）。上轮评审基线 `3c6c96fa`
> （2026-12-22）→ 本次 50 个提交、358 文件（+23161/−3370 行），主体为
> EXT-1/2/3 外部模拟器适配器（约 9.5k 行）与评审 closeout 修复、性能改动。
> 范围：71 个 workspace crate（另含 2 个 templates crate），约 25.1 万行
> Rust（生产约 15.6 万 + `tests/` 约 9.5 万）；未特殊说明时路径相对
> `workspace/instances/riscv-virt/src/rhetsim/`。评审面向 riscv-virt 实例
> （2×rhetsim-cpu-riscv + dram0 + clint0 + plic0 + uart0 + sifive-test +
> npu0 + MemBus/TCG，virtio-mmio blk/net 挂载）。
> 方法：4 个子系统并行深审（①架构契约与依赖方向 ②EXT 新增代码 ③riscv-virt
> 核心执行路径 ④安全健壮性横切 + 上轮 critical/high 修复逐条核实），主会话
> 对 top 发现逐条回读源码复核，并实跑 `./run.sh test external-adapters` 门禁
> （fmt、clippy -D warnings、71 个测试、CLI 构建、manifest validate/inspect
> 全绿）。全量 `cargo test --workspace` 因磁盘 95%（剩 28G）未跑，上轮曾因
> 磁盘写满失败，留待有空间时补跑。
>
> 复核标记约定：
> - ✅已复核：主会话在本评审中亲自读过对应源码确认；
> - 🔍子系统审查：子系统评审代理逐行验证；报告经抽样交叉验证可靠。
>
> 关联：上一轮 [`2026-12-22-simulator-review.md`](2026-12-22-simulator-review.md)；
> 交叉评审
> [`2026-12-25-simulator-code-architecture-review-ds-flash.md`](2026-12-25-simulator-code-architecture-review-ds-flash.md)。

## 1. 总体判断

**上轮 11 条 critical/high 中 9 条确认落地、2 条部分完成（§6 逐项核实 13
项 = 上轮 11 条 critical/high + 2 条 medium（FLR/IrqDomain）：11 项确认落地，
2 项部分完成并已列为新发现）；本轮合计发现 3 条 critical（核心路径 2 条
guest 可达的宿主死锁 + EXT 1 条适配器可达的资源/自毁问题）。** 外部适配器整体
实现质量高（happy path、握手、窗口两阶段写、fault 封禁、metrics/evidence
都扎实），但资源上限、锁重入、时间同步三类边界问题集中。核心路径的
死锁根因是"设备 DMA 回穿自身 MMIO"这一老架构假设在 `UnitMemTarget` 持锁
模型下的系统性缺陷，NPU 与 virtio 两条链同构。

上轮定位"继续正确性与验证闭环收敛"仍然成立：本轮的 closeout 修复成色
普遍高（WARL 掩码、MPP 修正、PMP 区间语义、有界队列、LR/SC 键控都不是
糊墙式修补），但新增的 EXT 子系统带来新攻击面，且两条死锁说明设备 DMA
与 MMIO 的可重入性需要在架构层统一决策，而不是逐设备打补丁。

## 2. Critical（3 条）

### C1 ✅ NPU 自指 DMA 死锁——guest 4 次 MMIO 写即可挂死宿主（默认配置含 npu0）

- 证据链：
  - `foundation/rhetsim-core/src/mem_handle.rs:23-30` —— `UnitMemTarget::with_target`
    全程持 `self.unit.lock_or_recover()`（std `Mutex`）执行 `target.read/write/bulk`；
  - `components/accel/rhetsim-npu-selfdef/src/mmio.rs:65-123` —— `REG_DOORBELL`
    写（`:106-118`）置 `trigger` 后在持 unit 锁的上下文中同步调 `self.process_queue()`；
  - `components/accel/rhetsim-npu-selfdef/src/device.rs:237,256,334-365,390` ——
    `process_queue` 经 `NpuDma::Local`（`DmaClient::from_ctx(ctx, 0)`）在域
    `MemBus` 上读描述符、写状态；npu0 的 MMIO 自身就是该总线上的
    `UnitMemTarget` 映射（`simulator/rhetsim-realizer/src/realizer/domain.rs:403-415`）。
- 触发（guest 内核，从 DTB 找到 NPU 基址后 4 次存储）：
  1. `CONTROL = 1`（使能）；2. `QUEUE_BASE_LO = 0x10001000`（高 32 位默认 0，
  基址 64 字节对齐满足）；3. `QUEUE_TAIL = 1`（或 output_addr 落在 NPU MMIO
  内）；4. `DOORBELL = 1`。`process_queue` 读 64 字节描述符 → 总线 →
  `UnitMemTarget::read_bulk` → 同一 std Mutex 同线程重入 → **死锁**。状态写
  （`device.rs:256`）与 GEMM 输出写（`compute.rs:96-105`）同理。
- 影响：宿主 hang（hart worker 线程死锁；MTTCG 下 `write_segments_reserved`
  还持全局 `AtomicMonitor`，另一 hart 一并冻死），无恢复手段。
- 修复方向：禁止设备 DMA 指向 MMIO/可寻址目标（限制 `GuestMem`/DMA 只落
  RAM 或非 MMIO 映射），或 `UnitMemTarget` 不跨重入总线调用持外层锁（快照
  capability、设备 MMIO 走独立重入守卫）。补 `queue_base = 0x10001000`
  回归测试。

### C2 ✅ Virtio 设备 DMA 回穿自身 MMIO 死锁（默认启动路径的 virtio-mmio blk/net）

- 证据链：
  - `components/virtio/rhetsim-virtio/src/mmio.rs:487-493,542-569` ——
    `VirtioMmioUnit::write`/`VirtioMmio::write` 在 `UnitMemTarget` 外层 unit
    锁内处理写；`:271-304` `notify` → `process_available`；
  - `components/virtio/rhetsim-virtio/src/virtqueue.rs:247-254` ——
    `backend.handle(...)` 在传输层状态锁与外层 unit 锁均持有的情况下调用；
  - `components/storage/rhetsim-virtio-blk/src/lib.rs:95,157` —— blk 后端经
    `mem.read_guest(chain[0].addr, 16)` / `mem.write_guest(chain[status_index].addr, …)`
    走 `DmaPortGuestMem`（`foundation/rhetsim-core/src/dma_port.rs:303,337`）
    回穿同一 `MemBus` → `UnitMemTarget::with_target`（`mem_handle.rs:24`）
    重锁同一 virtio unit mutex；
  - PCI 变体同构：`components/virtio/rhetsim-virtio/src/pci.rs:751-752`；
  - 宿主 RX 路径同构：`mmio.rs:321-329` `poll_rx` 持状态锁回写 RX 缓冲/状态。
- 触发：guest 正常协商 feature/队列后，把请求头描述符地址（`chain[0].addr`）、
  状态描述符地址或读数据缓冲地址指进 virtio-mmio 自身窗口（如
  base+0x070 状态寄存器）→ 首次 DMA 读写重入 → **死锁**。
- 影响：宿主 hang（hart 线程与/或主线程）；跨设备 ABBA 亦可能（virtio A
  DMA→NPU 与 NPU DMA→virtio A 并发）。
- 修复方向：同 C1；且传输层不应在持状态锁时跨后端调用（锁内取数/校验，
  释放后再调后端），补回归测试。

### C3 ✅（EXT）`event_results` 只有条数上限、无字节上限——协议合法响应即可自毁边界 / 瞬时吃 ~1 GiB 宿主内存

- 证据链：
  - `simulator/rhetsim-external/src/message.rs:12-18` —— `EXTERNAL_MAX_MEM_BYTES
    = 256 KiB`、`MAX_EVENTS_PER_RESPONSE = 1024`、`MAX_EVENT_RESULTS = 1024`；
  - `simulator/rhetsim-realizer/src/boundary_ext.rs:1519-1528` ——
    `push_event_result` 只查 `len() >= MAX_EVENT_RESULTS`，无字节预算；
    `:1679-1691` 读事件结果按 hex 编码（放大 2 倍）驻留；
  - `simulator/rhetsim-external/src/client.rs:382-387` —— 请求先
    `encode_json(request)?` 全量建串，之后 `encode_frame`（`frame.rs:122-130`）
    才拒绝 >1 MiB；`boundary_ext.rs:1195-1207` `client_call` 把编码错误转为
    boundary fault。
- 触发：适配器在一次 `sync` 响应返回 ≥2 个 256 KiB 读事件（每个都符合
  schema 上限）→ 队列驻留 hex 串超 1 MiB → 下一请求编码必然失败 → 边界
  自毁。敌意适配器发 1024 个满尺寸读事件 → 驻留 ~512 MiB + 编码再分配
  ~512 MiB → 宿主瞬时内存 ~1 GiB。
- 影响：合法但较大的适配器响应必然 fault 边界（功能性缺陷）；敌意适配器
  可制造宿主内存压力（资源缺陷）。
- 修复方向：给 `event_results` 加累计序列化字节预算（安全比例子集于
  `MAX_FRAME_PAYLOAD`）、超限拆批或按协议错误处理、编码前先检查帧尺寸；
  `local_mem` 读/写事件 `len` 加更小上限或每响应字节总量上限。

## 3. High（8 条）

1. **✅ EXT-H1 跨边界窗口别名可造成 ABBA 死锁（宿主挂死）**
   校验器只查单边界自身 side-B↔side-A 重叠（`rhetsim-manifest/src/pipeline/
   validator/boundaries/check_kinds.rs:325-352`），`validate_side_b_coverage`
   （`boundary_ext.rs:2272-2317`）接受总线任意映射——而另一边界注册的
   side-A 窗口视图本身是合法 MemBus 映射（`boundary_plan.rs:505-545` 挂载，
   出现在 `dump_mappings`）。事件应用持 `inner: Mutex<ExternalInner>`
   （`boundary_ext.rs:818,1511-1567`）期间走总线读写，窗口视图访问同样取
   对方 `inner`（`:2400-2431`）→ 两个并行 slice 线程各持一锁互访对方窗口
   → ABBA 死锁。修复：realize 时校验任何外部边界 side-B 目标区间不得与任何
   外部边界 side-A 窗口区间重叠，且/或事件分发解耦锁（文档化禁止
   external→external 窗口路由）。

2. **✅ EXT-H2 双时钟双同步路径可产生时间倒退 → ProtocolError → 运行中止**
   路径①：`entry/rhetsim-cli/src/boot/platform/hooks.rs:771` 每 slice 用
   调度器 `SimClock` 同步；路径②：`attach/root.rs:276-306` 轮询器
   （`qos_timing.rs:126-147,172-185`）用真实 timer ticks 同步，两套
   `last_time` 去重互相独立。全部 hart 停在外部唤醒源时调度器无 guest
   时间进展仍按 quantum 推进 SimClock（`rhetsim-runtime/src/scheduler/run.rs:
   163-176`），而 timer ticks 未动 → 轮询器以旧时间 `sync_to(T)` →
   `sync_time` 判定倒退返回 ProtocolError（`boundary_ext.rs:1465-1478`）→
   `device_error` → `root_stop`，运行中止。这正是"等外部 IRQ"的核心使用
   场景。修复：单一权威时钟 + 单同步路径；`ExternalInner` 按 (epoch, time)
   幂等去重；轮询器把过期快照当 no-op 而非错误。另：`run.rs:220` 与
   `hooks.rs:771` 每 slice 对同一边界重复同步两次，无全局去重。

3. **✅ ARCH-H1 嵌套 domain/composite 子域 id 是单段字符串，运行时多处当
   `DomainPath` 使用——security world 静默失效、RunGate 丢失、嵌套 boot 步骤断裂**
   manifest 域 id 禁点号（`expanded.rs:149-156`），composite 子域 id 用 `-`
   扁平拼接（`pipeline/composite.rs:217-225`，与 `manifest-composition.md:27-29`
   一致）；但 `wiring.rs:257-267` `domain_worlds` 用 `DomainPath::new(side.domain)`
   建键、`wiring.rs:138-145` 用 `DomainPath::new(child_side.domain)` 合成子域
   路径，而 `domain.rs:168` 用层级 `plan.path` 查表 → 不命中回落
   `SecurityWorld::Normal`：**安全域策略无声降级为 Normal**；composite 边界
   的 `RunGate` 因 path/id 比较失败被静默跳过；根 boot 步骤引用嵌套域在运行
   期 `UnitNotFound`（校验却通过）。根级域（path==id）掩盖了问题。修复：
   统一经 `DomainPlan` 表解析 side/member 域并一律用 `plan.path`
   （`boundary_plan.rs:896-955` 已是正确范式），composite 子域路径用
   `path.child(child_id)` 派生；补嵌套域 security world / RunGate / boot 测试。

4. **✅ ARCH-H2 确定性（非 free-running）执行路径不按 quantum 同步外部边界**
   `rhetsim-control/src/execute/run.rs:247-291`：确定性分支只在整段
   `scheduler.run_until(run_time_ns, quantum_ns, …)` 前后各 `sync_boundaries`
   一次，run 内部循环多 quantum 不同步、不用 `next_boundary_event_ns()` 封顶
   空闲推进、不调 `hooks.after_quantum`（EXT 代理 B-M5 独立印证）。触发：
   deterministic/HostDriven scope（根缺省 `Inherit`→deterministic，见
   `scope_plan.rs:90-94`）带 external 边界的平台，适配器事件在整个运行期间
   不投递、适配器虚拟时间不推进，违反 EXT-SYNC1（`external-adapters.md:319-323`）。
   修复：两种模式统一 quantum 循环（每 quantum 前后 sync + `next_event_ns`
   封顶 + `after_quantum`），加确定性 scope 多 quantum 集成测试。

5. **✅ CORE-H1 NPU GEMM 单 doorbell 工作量无界（分钟~小时级宿主 hang）**
   `rhetsim-npu-selfdef/src/compute.rs:25-106`：`m*n*k` 三重循环只按字节量
   封顶（`a_len+b_len ≤ 64 MiB`、`c_len ≤ 64 MiB`，`regs.rs:9`），
   m=n=4000、k=8000 合法 → 1.28e11 次内层迭代；`device.rs:219-262` 每
   doorbell 同步处理最多 256 描述符，全程持 unit 锁、MTTCG 下还持全局
   `AtomicMonitor`（`cpu/memory.rs:327-334`）→ 整个模拟器冻结。次级隐患：
   若 C1 锁问题修复后，GEMM `output_addr` 指向 `REG_DOORBELL` 会在
   `queue_head` 提交前无限递归（栈溢出）。修复：按描述符与每 doorbell 加
   MAC/工作量预算、拒绝指向自身 MMIO 的 DMA 地址、加重入守卫。

6. **✅ CORE-H2 JIT 模块重建泄漏整个旧可执行区（guest 可致宿主内存耗尽）**
   `foundation/rhetsim-tcg/src/host_backends/mod.rs:147-153` `reset()` 直接
   `self.module = module`，旧 `JITModule` Drop 不释放内存（Cranelift-jit
   需显式 `free_memory()`；`cranelift-jit-0.138` `Memory::drop` 有意泄漏），
   注释却声称"可回收"。触发：`engine.rs:232-239` 在 `module_functions ≥ 32768`
   时重建；guest 用 fence.i 循环（`invalidate_all` 不重置计数器，
   `engine.rs:223-227`）或 satp/ASID 抖动制造 >32768 个 TB → 每次重建泄漏
   整个 mmap 区，RSS 无界增长。修复：`let old = std::mem::replace(&mut
   self.module, new); unsafe { old.free_memory(); }`（重建时所有缓存块已清、
   无块在执行）；考虑 `invalidate_all` 重置计数器或 Drop 时释放。

7. **✅ CORE-H3 SFENCE.VMA 不失效已编译 JIT TB（陈旧代码执行 / 权限绕过）**
   解释器路径 `components/cpu/rhetsim-cpu-riscv/src/isa/execute.rs:538-548`
   只刷 `tlb`/`fast_tlb`；JIT exit 8（`engine/runner.rs:364-383`）同样只刷
   TLB，注释假设"TB 不含翻译（用运行时 TLB）"——但 TB 在编译期经旧翻译取
   出 guest 指令并烤进宿主代码（`engine/jit/frontend.rs:170-231`），键为
   `(pc, priv, satp)`（`engine/jit/state.rs:66-86`）。guest 先映射 VA 为可执行
   跑一次（TB 已编译），再清 PTE.X/重映射 PTE 并 `sfence.vma`（PTE 权限变化
   不要求 fence.i），跳回同一 PC → 缓存命中执行旧 TB，绕过新权限/翻译。
   特权规范要求 SFENCE.VMA 失效取指翻译缓存。修复：SFENCE.VMA 两条路径都
   调 `invalidate_code`（勿动远端 fence epoch——它是本地操作），补"映射执行
   → 编译 TB → 撤 PTE.X + sfence.vma → 期望取指页错"两步测试。

8. **🔍 SAFE-H1 ARM JIT 无视 exec/SliceBudget（上轮 §3.2.5 只修了 RISC-V 半边）**
   `components/cpu/rhetsim-cpu-arm/src/engine/runner.rs:127` 无界调
   `jit.execute`，`:168-190` `exec_budget` 无预算直调 `jit_step`；
   `engine/jit/frontend.rs:99` 块最多 128 指令、`:206-214` 传
   `max_insns = u64::MAX` → ARM guest 最多超预算 127 指令。
   （riscv-virt 不实例化 ARM，但 in-tree；`SliceBudget::commit` 只记录不
   拒绝，`mttcg.rs:414-428,1025-1042`。）修复：仿 RISC-V 传剩余预算 +
   `block.insn_count > remaining` 时回退单步，加 ARM JIT 预算回归测试。

## 4. Medium（25 条，分组）

### EXT 协议（7）

- **EXT-M1 🔍** 非 Armed 态（Quiesced/Created）仍暴露 `next_event_ns`
  （`boundary_ext.rs:1367-1370,1420-1425,2516-2518`），guest 时间到点后
  `device_next_event` 持续返回过期 deadline → 宿主忙转/空闲推进拒绝前进。
  修复：仅 Armed 返回 `next_event_ns`，quiesce/reset/fault 清空，忽略
  `<= now` 的界。
- **EXT-M2 ✅** hello（arm）/reset/shutdown 响应事件被应用后，其回执在
  `boundary_ext.rs:1307,1421,1449` 被 `clear()` 丢弃——适配器收不到这些
  事件的 ack，违反 spec §5.3 不丢不重（架构代理 A-H3 独立印证；test double
  在 `transport.rs:885-940` 会把 t=0 事件放进 hello 响应，真实可触发）。
  修复：先 `take` 旧回执构建 hello、事件应用后不再 clear；握手失败才恢复，
  语义定为 at-least-once。
- **EXT-M3 ✅** 事件 `id`/`seq` 单调性/唯一性完全不校验（`client.rs:406-445`
  只查数量与时间序，`apply_event` 里 `seq: _` 直接丢弃；test double 每响应
  重置 seq），违反 spec §5.4。重放/重复 id 全盘接受，ack 错位。修复：按
  epoch/连接跟踪 last id/seq，违规即协议错误 fault，补负向测试。
- **EXT-M4 🔍** 进程监管缺口：`transport.rs:151-167` stderr 直穿宿主终端、无
  进程组/setsid/PDEATHSIG；`:189-205` 只杀直接子进程 → 孙进程孤儿；子进程
  已退出仍等满连接超时（5s）。修复：新进程组 + 整组 kill、PDEATHSIG、
  连接重试循环内 `try_wait`、stderr 收进有界观察日志。
- **EXT-M5** ≡ High-4（确定性路径不同步）。
- **EXT-M6 🔍** 严格 JSON 缺口：`message.rs:627-636` 先解析 `serde_json::Value`
  → 重复键 last-wins 静默接受（严格解析器/桥接端可能 first-wins，双方看到
  不同消息）；`detail`/`adapter_name`/`adapter_version`/`irq_id` 及 hello
  数组无长度上限（仅 1 MiB 帧上限兜底）。深度嵌套由 serde 默认 128 递归
  限制封顶（已验证无 `unbounded_depth`）。修复：拒绝重复键 + 显式字符串
  长度上限。
- **EXT-M7 🔍** conformance 负向覆盖缺口：`conformance.rs:78-130,168-485` 不覆盖
  畸形 JSON 请求、超大 `payload_len` 头、重复键、IRQ 事件、`next_event_ns`
  事件定时、reset 状态清理、chunk 缺口/重叠/未知 `write_id`；且
  `check_bad_frame` 把适配器断开（`Err(Io/ProtocolError)`）当 PASS
  （`:302-317`）。进程测试未覆盖握手半途退出、真实进程超大帧、孙进程清理。

### 架构契约（9）

- **ARCH-M1 ✅** 适配器 `status: protocol_error`（`boundary_ext.rs:1932-1949`）
  与本地时间倒退（`:1465-1478`）均只返回错误、不 `record_fault`、不进
  checker/指标——边界保持 Armed 继续发请求，违反 fail-closed 与 spec
  §10/§11（EXT 代理 L2 独立印证；`tests.rs:1200-1201` 甚至断言 protocol_error
  后仍 Armed）。
- **ARCH-M2 ✅** shared-device 域校验用 effective binding（`check_domains.rs:53-61`，
  `expanded.rs:227` 已解析继承），scope 分配用 declared `Inherit`
  （`scope_plan.rs:88-105`）→ 父域 Local 时校验通过但共享域绑定到父 scope，
  契约要求的独立 ExecutionScope 丢失（`apply_power` 后续拒绝该 scope 的电源
  迁移）。修复：校验 declared binding 必须 `Local(_)`，补回归测试。
- **ARCH-M3 🔍** 冻结不变量 I9（自底向上 realize / 自顶向下 reset·unrealize）未
  实现：`domain.rs:27-44` 根优先 realize；`platform_model.rs:468-518` reset
  只触及目标域边界，无后代遍历、无 unrealize 路径。契约与实现二选一
  （ADR 澄清），补 parent-reset-with-children 与 unrealize 测试。
- **ARCH-M4 🔍** 多种边界种类（FabricPort/TranslationDomain/IrqDomain/SecurityDomain/
  Cxl/Chiplet，`check_sides.rs:202-220`）无 side view，但
  `boundary_plan.rs:938-955` 合成不存在的 view id；ExternalDomain 多窗口
  侧无法用单 view 表达（spec §420-423 要求 side 窗口零大小）。修复：side
  建模为 view 列表或显式 `viewless` 声明，停止伪造 unit id，加 view id 冲突
  校验。
- **ARCH-M5 🔍** validator 接受 composite-owned `external_domain`（`check_sides.rs:91-107`
  通用 owner 分支），设计为 Platform-owned（`external-adapters.md:45`），
  运行时却总按平台边界构建、`wiring.rs:123-153` 又按 composite 绑 RunGate
  → 接受但不支持的配置。修复：`check_sides`/`check_blocks` 拒绝 external 的
  composite owner。
- **ARCH-M6 ✅** 外部两阶段写只对单次 `write_bulk` 调用原子；`MemBus::write_bytes`
  （`mem_bus.rs:506-535`）无条件按 `DMA_CHUNK_BYTES`（1 MiB，`dma_port.rs:19-20`）
  分块 → >1 MiB 逻辑写拆成两个独立 begin/chunk/commit，第二个失败时第一个
  已提交，违反 spec §194-200"失败不留部分写"（逻辑写上限 64 MiB）。修复：
  事务跨 MemBus 块携带，或限制边界写单元 < 1 MiB；补第二块失败注入测试。
- **ARCH-M8 🔍** crate-local 测试违反 layering.md 测试布局（`rhetsim-external/tests/`
  与 `#[cfg(test)]` 模块；layering.md:39-43 只允许 tcg/cpu-riscv/cpu-arm）。
  注：代理称"external-adapters 门禁脚本不存在"有误——门禁在 dev-platform
  仓库 `scripts/tests/external-adapters.sh`，本评审已实跑全绿；但设计文档
  （`external-adapters.md:453`）期望的仓库内 gate 目标确实缺失。修复：迁
  根 `tests/` 或修订 layering.md 允许该 crate 测试。
- **ARCH-M9 ✅（设计取舍，非硬缺陷）** foundation kit 承载 Channel 具体 MMIO 寄存器表
  （`kit/boundary.rs:21-46` `CHANNEL_REG_*`）与 test-double 探针枚举
  （`:413-423` `BoundaryProbe`），与 layering.md "foundation 零策略"
  （`boundary.rs:1-7` 自述具体运行时在 realizer）存在张力，但 Boundary 契约
  本身位于 foundation，这也可视作契约的一部分，属可讨论的设计取舍，不作为
  硬缺陷。建议（可选）：寄存器布局/电源邮箱编码/探针移入 realizer 或 test 助手。
- **ARCH-M10 🔍** 冻结错误模型缺 `NoWakeSource`/`InFlight` 变体
  （`core/error.rs:10-94`、`kit/boundary.rs:72-87`），与
  domain-execution-boundary-contract.md:249 的 MUST 清单不符。

### 安全横切（3，其余见 §5）

- **SAFE-M1 ✅** event-driven 停止仍过冲：`event_driven.rs:211-225` stop 只在
  循环顶检查，`:262-326` `step_untimed_units(target - now)` 内部不查 stop、
  `target` 可达 deadline → 停止请求在 untimed 步进期间产生时仍推进到 target
  （上轮 §3.2.4 的残留）。修复：把 stop 谓词传入 untimed 步进（按 quantum
  分片检查）。
- **SAFE-M2 ✅✅** 主 virtio-blk 后端描述符校验缺口：`rhetsim-virtio-blk/src/lib.rs:95`
  不查 `chain[0].len >= 16` 与 WRITE 位就读 16 字节头；`:157` 状态取
  `rposition`（含 index 0）、不查 `len >= 1` 且不要求为链尾；单描述符
  16 MiB 上限 × 64 描述符 ≈ 1 GiB 同步磁盘工作、单 notify 最多 128 链 ≈
  127 GiB（**三个代理独立发现：C-M6 / D-M2 / 本节**）。修复：对齐 DPU 后端
  `dpu-sapphire/src/blk.rs:65-87` 的校验（头可读/len≥16、状态 `.skip(1)`、
  len≥1），加每链/每 notify 总字节上限。
- **SAFE-M3 ✅** `TcgEngine` 的 `unsafe impl Send/Sync`（`engine.rs:114-130`）
  缺 `F::Key: Send + Sync` 约束——公开泛型 API 健全性漏洞（现用整数键未
  触发）。修复：补 bound 或改安全封装。

### riscv-virt 核心（6）

- **CPU-M2 🔍** SIE/SIP 未按 mideleg 屏蔽（`isa/csr.rs:416,423,532,539` 用固定
  `SIE_MASK`）：S 模式可写未委派中断位、可注入非委派中断。修复：按
  `mideleg & SIE_MASK` 门控读写。
- **CPU-M3 🔍** PMP 不检查页表遍历的隐式 PTE 读（`cpu/memory.rs:152-172` 直读
  物理地址）：S 模式可用 fault 当 oracle 探测 PMP 隐藏区，甚至对 PMP 保护
  的 MMIO 产生副作用读。修复：每级 PTE 读前按 PRV_S 做 pmp check。
- **CPU-M4 🔍** Sv39 构造 PA 丢弃 PPN[43:27]（`isa/mmu.rs:160,191-200` 只铺
  vpn 三段）→ ≥512 GiB 物理地址静默别名（NAPOT 路径却保留全 PPN，行为
  不一致）。修复：用全 PPN 构造 PA 并按实现的物理地址宽度校验。
- **CPU-M5 🔍** DmaPort 固定 1 MiB 分块无视 IOMMU 映射边界
  （`realizer/dma_port.rs:329-358` vs `core/iommu.rs:644-663` 要求单映射覆盖）
  → 页粒度映射的跨页传输必 TranslationFault。修复：按映射边界与 1 MiB 双
  规则切块，保持失败原子预校验，补 4 KiB 映射跨页测试。
- **CPU-M6** ≡ SAFE-M2。
- **CPU-M7 🔍** `visible_to` 过滤器静默丢失：`realizer/domain.rs:415` 传 `None`
  给 `bus.map`（`wiring.rs:27-29` 已 qualify 但未使用）；所有设备 DMA 硬编码
  initiator 0（`dma_port.rs:303,337`、`npu-selfdef/device.rs:390`）→ 配置的
  访问隔离无效。修复：透传 `visible_to` + 设备真实 initiator id。
  （默认 riscv-virt 无 `visible_to`，不影响默认启动。）

## 5. Low（择要，完整清单见各子系统代理报告）

- **riscv-virt 相关**：`ArchState::reset` 清 vregs 不清 fregs（跨启动 FP
  状态泄漏）🔍；FMA.S 精度门把 rs3=f8 的 `funct7==0x20` 误判为双精度
  （解释器/JIT 分歧，D 关闭时非法指令误 trap）🔍；virtio-net RX 小缓冲
  `Ok(None)` 不消费槽位 → 永久楔死 available ring 🔍；Sstc 无 `menvcfg.STCE`
  门控、`menvcfg` CSR 缺失 🔍；向量 trap 入口 `base + cause*4` 未查溢出
  （debug 构建可 panic）🔍；CsrFile 23 字段快照计数器偏移未读、8 字段旧
  布局残留 CSR/FP 状态 🔍；部分存储失败跳过 LR/SC 失效与 store epoch 递增
  🔍；`MemBus::dynamic_count` 快速路径可瞬时错过并发 `map_dynamic`（当前
  启动路径跨 quantum 热插拔，不可达）🔍；virtio-PCI MSI-X pending 重放无视
  function mask（非默认传输）🔍。
- **riscv-virt 相关（补充）**：FENCE.I JIT 出口的 `idx` 是正确指令计数
  （`emit_exit_insn` 签名 `(builder, state_ptr, pc, reason, count, raw_insn)`
  `emit.rs:150-157`；runner `:278` 先加 `state.insn_count`，`:394` 再 +1，
  合计 `idx+1`，与 ECALL 的 `idx+1` 口径一致，原“少计 idx 条”为误报）。残留
  Low：`raw_insn = 0` 时 `state.raw_insn` 不写入（`emit.rs:167-170`），
  `EXIT_FENCEI` 分支 `:393-394` 仍以其设置 `cur_raw`，可能为 0/陈旧值，仅
  影响诊断/trap 信息。✅
- **EXT 侧**：IRQ 事件掉电不回执（spec §8 vs §5.3 歧义）🔍；适配器 detail
  串进入 canonical timeline/evidence digest（违反 §5.2/§7.2，应截断/脱敏）
  🔍；`EXTERNAL_INITIATOR = 0` 与本地 initiator 0 / `visible_to` 别名 🔍；
  零长 bulk 访问跳过 armed/电源状态检查 🔍；原子 `old` 值未按访问宽度掩码、
  事件 offset+len 溢出未校验 🔍；帧流不检测尾随/未请求帧、quiesce 重 arm
  request_id 重置不递增 epoch 🔍；`timeout_ms` 无上界校验 🔍；Stdio 错误
  路径子进程未 kill/回收 🔍。
- **插件/横切**：PluginUnit handle create 失败泄漏 destroy 🔍；TAP/console/
  UART 若干未 join 的后台线程（进程生命周期内可接受，需文档化）🔍；JIT
  裸指针重建 `&mut` 与调用者 `&mut self` 混用（Stacked Borrows 警示，
  未 Miri 验证）🔍；`catch_unwind` 不能拦截穿过 `extern "C"` 的 unwind
  🔍；Session 事件淘汰 `Vec::remove(0)` O(n²) 🔍；`Instant::now() + timeout`
  荒谬配置可 panic 🔍；COW overlay Drop 刷盘失败仅日志（既有）🔍。
- **杂项**：quick_presets.toml 未纳入 ARCH-001 扫描 🔍；external-adapters.md
  §14 类型归属表与实现不符（doc drift）🔍；`BoundaryKind::capabilities()`
  与 manifest effective capabilities 双源（`check_power.rs:79-89` 用基线）
  🔍；adapter/endpoint 校验 trim 而运行时存原值（`" test_double "` 过校验
  握手失败）🔍；`external` 块缺失时 `BoundarySet::build` 静默回落
  test_double（fail-open 潜伏路径）🔍；PCIe power 能力半实现 🔍；wire 字段
  `atomic_op` 与设计文档 `op` 不一致 🔍；C 头注释有句残留乱句 🔍；
  x86 catalog 清单在非 x86_64 宿主误报（L9）🔍；`overlap = true` 总线可
  绕过外部窗口严格重叠规则 🔍。

## 6. 上轮评审修复核实（`3c6c96fa` 之后 closeout，全部回读源码）

| 上轮发现 | 结论 |
|---|---|
| §3.1 fast-TLB 数据竞争 | **FIXED-CONFIRMED** —— `mttcg.rs:664-670` 无条件 `disable_direct_memory()`，注释正确说明 `config.enabled` 只控共享监控策略、非内存安全开关；`cpu/state.rs:270-273` 清 `dram_host_ptr` + 刷双 fast-TLB；生产路径无 setter（`cpu/unit.rs:34-37` 仅测试用）；回归测试 `tests/unit/rhetsim-runtime/mttcg/tests.rs:533` |
| §3.2.1 DPU blk status_index slice panic | **FIXED-CONFIRMED** —— `dpu-sapphire/src/blk.rs:62-88` 拒 WRITE 头/len<16，状态搜索 `.skip(1).rev()`，chunk `checked_add` |
| §3.2.2 inner virtio 2s 忙等持锁 | **FIXED-CONFIRMED** —— `virtio_service.rs:32-35,108-178` 非阻塞 Pending/poll 状态机 + 模拟时间 deadline，无 `Instant`/sleep；残余：无 time_source 时无超时（Low L-3） |
| §3.2.3 hotplug detach 残留 INTx | **FIXED-CONFIRMED** —— `virtio/pci.rs:1150-1180` `clear_intx()` 在 `slot_msi` 仍安装时执行，先 detach 后清 slot；回归测试 `:1215+` |
| §3.2.4 event-driven 停止过冲 | **FIXED-BUT-INCOMPLETE** —— 循环尾修正（`event_driven.rs:247-258` 只推进到 `end=min(now,deadline)`），但循环内 untimed 步进仍不查 stop（= §4 SAFE-M1） |
| §3.2.5 JIT 整块破预算 | **FIXED-BUT-INCOMPLETE** —— RISC-V 已修（`runner.rs:547-548` 传剩余预算，`engine.rs:271-293` 超限返回 false）；**ARM 未修**（= §3 SAFE-H1） |
| §3.2.6 混合 scope 饿死 | **FIXED-CONFIRMED** —— `free_running.rs:97-113` 双标志；`execute/run.rs:183`、`runtime.rs:174` 按 `has_active_execution()` 决策 |
| §3.2.7 PMP 包络绕过 | **FIXED-CONFIRMED** —— `pmp.rs:243-274` 溢出地址+size 拒绝、最低编号重叠规则、完全包含才按规则授权，回归测试存在 |
| §3.3.1 类表 stride 无上界 | **FIXED-CONFIRMED** —— `loader.rs:188-206` stride ≤ 64 KiB、`checked_mul`、`table_bytes ≤ isize::MAX`、逐项 `desc_size == stride` |
| §3.3.2 RhUnitOpsV1 裸函数指针 | **FIXED-CONFIRMED** —— `plugin-abi/src/lib.rs:495-503` 双 Option（C 布局不变），`class.rs:243-263` 先读 struct_size 校验再读 ops，`unit.rs:51-62` 拒 None |
| §3.3.3 ABI 角色集合漂移 | **FIXED-CONFIRMED** —— `lib.rs:108-116` 只定义 C 头四角色，C 头 `:67-75` 与宿主 `class.rs:44-64` 一致，奇偶/保留位测试存在 |
| FLR 在途 DMA | **FIXED-CONFIRMED** —— `dpu-sapphire/pci.rs:56-85` `dma_generation` 递增重置，`dma.rs:436-440,468-488,513-518` 生成号在拷贝前后与发布 DONE/SEQ/MSI 前复检，Drop 停 worker |
| IrqDomain FLR 路由 | **FIXED-CONFIRMED** —— `boundary_ext.rs:270-` `static_route`/`program_static`，`reset_stream` 保留静态路由，`deliver` 拒缺路由不静默丢 |

其余 closeout 抽查（nested composite 工作集/深度/环守卫、模板合并序、PW1
quiesce + H2 回滚、session 有界队列、CPU 状态恢复/MPRV、JIT 缓存上限 +
DMA 长度上限）均落地，未发现回归。

## 7. 已确认良好（值得肯定）

- **EXT 协议实现扎实**：帧头魔数/版本/类型/flags/`payload_len ≤ 1 MiB`
  先于分配校验（`frame.rs:74-109,145-159`）；`deny_unknown_fields` 严格
  schema、浮点/越界整数拒绝、递归深度 128 封顶（无 `unbounded_depth`）；
  握手校验（protocol_version、非空名、双 arm 拒绝）；窗口两阶段写
  begin/chunk/commit + abort，`write_id` overflow 检查，abort/commit 失败无
  部分数据（`boundary_ext/tests.rs:750-785`）；fault 封禁路径完整
  （断连接/清队列/降 IRQ/checker+canonical timeline+metrics）；对敌意
  payload 的切片/unwrap/溢出人工审计未发现 panic 路径。
- **上轮修复成色高**：不是糊墙式修补（见 §6 具体证据）。
- **架构主体健康**：`cargo metadata` 核对的依赖图与 layering.md 完全一致
  （foundation 零上游违规、components 只依赖 kit+白名单、realizer→external
  单向）；组件/类自注册、插件 ABI v1 三方（C 头/Rust/宿主）数值与结构零
  漂移（`tests/unit/rhetsim-plugin-abi/tests.rs:339-470` 锁奇偶）；IP 注册表
  装载/回滚/卸载/强所有权转移逻辑严密。
- **riscv-virt 启动链路**：资产偏移（fw@0x80000000、kernel@0x80200000、
  DTB@0x82000000、initrd@0x83000000）与 64 MiB DRAM 相容；DTB 描述
  （rv64 ISA/svnapot/sstc、PLIC M=11/S=9、CLINT M=3/7、ns16550a、stdout-path）、
  OpenSBI 交接（a0=hart/a1=DTB）、SMP MSIP 唤醒、earlycon 均与实例配置一致。
- **CPU/中断正确性**：CSR WARL（MPP/mideleg/medeleg/MISA/satp/mtvec）、
  trap 入口/xRET MPRV 规则、中断优先级/全局使能、Sv39 走表权限
  （U/SUM/MXR/X/A-D/NAPOT）、LR/SC + AMO 监控器、PLIC 仲裁/claim/complete/
  边沿锁存均与特权规范核对无异常（除 §4 CPU-M2/CPU-M3/CPU-M4 三处）。
- **门禁**：`./run.sh test external-adapters` 全绿——fmt、clippy -D warnings
  （rhetsim-external/manifest/realizer/control/cli/tests 6 crate）、71 个测试
  （协议 24 + conformance 19 + 互操作 28）、CLI 构建、test_double/fixture
  manifest validate + inspect。

## 8. 建议下一步（按优先级）

1. **C1/C2 死锁**（宿主 hang、guest 可达、默认配置即中）：统一架构决策
   —— 设备 DMA 禁止指向 MMIO 目标（或 `UnitMemTarget` 重入守卫 / DMA 路径
   锁外化），配回归测试，且一并消除 NPU GEMM 递归隐患。
2. **C3 EXT 字节预算 + CORE-H1 GEMM 工作预算**（资源上限收敛）。
3. **ARCH-H1 嵌套域 DomainPath 统一**（安全世界静默失效是安全属性，不是
   性能问题）。
4. **CORE-H2 `free_memory` + CORE-H3 sfence 失效 TB + EXT-H1 跨边界别名
   校验 + EXT-H2 单一时钟源**。
5. 中低优先级按批次收敛（M 组按 §4 分组执行）；conformance 补负向用例
   （EXT-M7）；文档漂移项（ARCH-M8/L 组）随批次修正。
6. 有磁盘空间后补跑全量 `cargo test --workspace` 作为基线。

## 9. 交叉评审补记（ds-flash 2026-12-25 发现）

以下两条为 ds-flash 评审发现、经本评审交叉核验确认的 High（详见
[`2026-12-25-simulator-code-architecture-review-ds-flash.md`](2026-12-25-simulator-code-architecture-review-ds-flash.md)）：

- **High — 插件 host 错误缓冲区信任插件改写（越界写 / 任意地址写）**：
  `foundation/rhetsim-plugin-host/src/host.rs:169-187` 的 `set_error` 只校验
  `RhErrorV1*` 地址等于当前 host 安装的 error 指针，随后直接信任结构内的
  `error.message` 与 `error.message_capacity`（上限 `RH_MAX_ERROR_BYTES = 4096`，
  `foundation/rhetsim-plugin-abi/src/lib.rs:29`），而调用方 buffer 均只有 512
  字节栈缓冲（`host/src/unit.rs:138-139,215-216`、`host/src/class.rs:361-362`、
  `host/src/loader.rs:99-100`）。拷贝长度为 `min(message.len(), error.message_capacity)`；
  插件在回调期间改写 `error.message` 指针（可指向任意地址或栈缓冲尾部）并放行
  容量后，host 会把错误消息写到插件指定位置/越过 512 字节栈缓冲。修复：host
  在 TLS 同时保存期望的 `message_ptr`/`capacity` 并逐项校验，容量上限取实际
  buffer 大小。
- **High — External 适配器写超时被阻塞描述符细节绕过**：
  `simulator/rhetsim-external/src/transport.rs:236-245,293-305,323-364` 先
  `poll(POLLOUT)` 到 deadline，再对整段剩余 frame 调阻塞 `libc::write`；整个
  crate 未把 fd 设为 `O_NONBLOCK`（无 `nonblocking`/`O_NONBLOCK`）。对端不消费
  时阻塞写可在 deadline 之后无限等待；部分写后超时还会造成流不同步。修复：
  非阻塞写循环 + 超时后关闭连接，或限制单次写并按错误终止；补大 frame/不消费
  对端测试。另：Unix 子进程连接等待未检查 `try_wait`、`terminate_child` 未杀
  进程组。

---

*本报告由 ds-pro 会话产出；✅ 标记项经主会话逐条回读源码确认，🔍 标记项
为子系统代理 line-cited 深审结论，未经主会话逐行复核。*
