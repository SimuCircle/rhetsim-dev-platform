---
name: review-2026-12-22-b4-plan
description: 2026-12-22 评审批次 4 实施计划：DPU/PCI/virtio/热插拔生命周期、控制面/CPU 状态正确性、JIT/DMA 资源上限的 5 提交拆分与验证
status: completed
metadata:
  type: project
---

# 2026-12-22 评审批次 4 实施计划（生命周期、控制面与资源上限）

> 状态：已按本计划实施并收口（2026-12-22，rhetsim `45c9f5c2` +
> `014484cd` + `8da49ffd` + `d4446ffc` + `66b57853`，见
> [[review-2026-12-22-b4]]）。

依据 `docs/reviews/2026-12-22-simulator-review.md` 的 §3.4–§3.6 与
[[review-2026-12-22-plan]] 批次 4；基线 `rhetsim @ 38ce9850`
（批次 3 已收口）。任务分支 `review-2026-12-22-b4` 从最新 `dev` 创建，
不修改 `repos/`，不包含批次 5 的 §3.7/§3.8 架构与 Low 项。每批验证与
pin/收口仍只在用户确认后执行。

## 建议提交拆分（5 个逻辑提交）

| # | 提交主题 | 覆盖评审项 |
|---|---|---|
| 1 | PCI/DPU/virtio FLR、配置空间与 BAR | §3.4 FLR 取消 DMA、静态 IrqDomain 路由、virtio-pci FLR、PCI 写掩码、64-bit BAR、DPU U128 |
| 2 | 热插拔 PW1 电源与 H2 服务清理 | §3.4 PowerOff quiesce/回滚、H2 卸载 SharedServices；§3.5 request_id 哨兵 |
| 3 | 控制面/调度/会话生命周期 | §3.5 exit/reset latch、Stopped resume、共享空闲推进竞态、QosAdapter、Session 有界队列、evidence finalize、SyncBus、Expanded 入口 |
| 4 | CPU 状态与 x86 KVM 加固 | §3.5 CSR 快照、WFI 唤醒、decode 门控、load_state、MPRV TLB；§3.4 x86 KVM 杂项 |
| 5 | JIT 与 DMA 资源上限 | §3.6 JIT TB/JITModule 上限、DMA/MemBus read_bytes 全局上限与分块 |

### Commit 1 — `fix(pci): harden FLR, PCI config/BAR and DPU DMA lifecycle`

- **DPU FLR 取消/隔离在途 DMA**（`components/accel/rhetsim-dpu-sapphire/src/{pci.rs,dma.rs,device.rs}`）
  - 为 DMA job 增加 epoch/generation；`reset_function` 原子递增 epoch、清除
    pending job 与 `DmaRegs`（status/seq/xferred/err_addr/ctrl 等），worker
    在每个分块及提交 DONE/SEQ/`queue_msi` 前在状态锁下检查 epoch；被 FLR
    取消的旧 job 不得更新完成状态或触发 MSI。
  - VF reset 同步取消对应队列/状态；补 FLR 进行中 DMA 的回归测试。
- **FLR 保留 manifest 静态 IrqDomain 路由**（`simulator/rhetsim-realizer/src/boundary_ext.rs`）
  - 区分 manifest 编程的静态 route 与 guest 可编程 remap/route；
    `reset_stream` 仅清该 stream 的 guest 可编程 remap 与动态 route，静态
    route 及 `bind_line` sink 保持；`clear` 仍清全部。补 FLR 后静态路由
    仍可投递、动态路由被清除的测试。
- **virtio-pci FLR 与复位完整性**（`components/virtio/rhetsim-virtio/src/pci.rs`、`components/accel/rhetsim-dpu-sapphire/src/pci.rs`）
  - 构造时调用 `PciConfig::enable_flr(0xa0)`（设置 Device Capabilities
    FLR capable bit 28、`pcie_cap=Some`），并在 `config_write` 中消费
    `take_flr()` 触发复位；VF virtio 的 FLR 路径清 command/MSE 并复位
    device 状态。
  - `reset_device`（以及 status=0 复位）完整清零 `feature_select`、
    `msix_config`、`queue_select`、queues、ISR、INTx、driver/device
    features 与 backend 状态；`reset_slot` 复用同一路径后再清 slot config/
    MSI-X。补 Device Control bit15 触发复位与 status=0 后特征/select 读回
    测试。
- **PCI 配置写掩码收窄**（`foundation/rhetsim-pci/src/config.rs`，调用方 `virtio/pci.rs`、`dpu-sapphire/pci.rs`）
  - 将 `is_writable` 的 `0x40..=0xbf` 整段放开改为按字段/能力白名单
    （标准 command/status、interrupt line、MSI-X Message Control 可写位、
    PCIe Device Control 可写位等）；MSI-X cap ID/next/table/PBA offset、
    PCIe Device Capabilities（含 FLR capable bit28）等只读字段不可被覆盖。
  - 移除 DPU/VirtioPci 在无关 config 写后强制改写 0x42/0x43 的逻辑，把
    MSI-X control 只读位保留收进 `PciConfig`/MSI-X 访问器；补只读字段
    写入保持原值、FLR capable 不被清掉的测试。
- **64-bit BAR 提交点与窗口校验**（`foundation/rhetsim-pci/src/{config.rs,slot.rs,host.rs}`）
  - 64-bit BAR0 低 dword 写入只暂存候选，高 dword 写入时原子校验并提交
    （低/高 dword 成对有效或一起清除）；32-bit BAR 在原提交点校验。
  - `enforce_slot_bar` 扩展为对 slot、VF 与非 slot BAR 都使用 `PciHostWindows`
    的 32-bit/64-bit MMIO 窗口校验，越界/重叠窗口的 BAR 在提交点被拒绝/
    清 0，防止 x86 上 BAR 遮蔽其他 MMIO 区域；补低后高顺序写入、越界非
    slot/VF BAR 回归测试。
- **DPU 拒绝 U128 访问**（`components/accel/rhetsim-dpu-sapphire/src/{memory.rs,units.rs}`）
  - `MemAccessSize::U128` 统一返回 `RhetError::InvalidAccessSize(16)`，不再
    截断高 64 位或零扩展；补 U128 读写回归测试。
- 验证：受影响 crate（dpu/virtio/pci/realizer/tests）fmt、clippy、插件/
  设备/realizer 测试。

### Commit 2 — `fix(hotplug): enforce PW1 power-off and clean H2 unload state`

- **PowerOff 走 quiesce 且失败回滚**（`simulator/rhetsim-hotplug/src/{steps.rs,container.rs,hooks.rs}`、`simulator/rhetsim-control/src/execute/hotplug_domain.rs`）
  - 按 `docs/design/hotplug.md` PW1：power off 必须先调用 child `quiesce`；
    未 Ready 时沿用 pending/step 重试（复用 unplug 的 quiesce 超时状态机），
    不得在未 Ready 时调用 `child.power(false)`。
  - 成功切电后同步 `PciHost::set_slot_power(bdf, on)`，保证控制器快照与
    `PciHost` slot `power_on` 一致；H2 `DomainSlotContainer::power` 先记录
    旧 `UnitPowerState`，`set_power` 失败时回滚 unit 与 endpoint（含
    PciHost）状态，控制器保持原 power 状态并返回 Error completion。
  - 补 power off quiesce 未就绪/超时、单元或 endpoint 失败回滚、切换后
    `PciHost`/controller 快照一致测试。
- **H2 卸载清理 SharedServices**（`foundation/rhetsim-core/src/service.rs`、`simulator/rhetsim-realizer/src/realizer/domain.rs`、`simulator/rhetsim-control/src/execute/hotplug_domain.rs`）
  - 为 `SharedServices` 增加受控移除 API（`remove`，仅在值匹配/归属 keys
    时移除）；realizer 记录每个 domain 注册的 `mem_target:*`、
    `host_memory:*` 等 key。
  - H2 `unrealize`/`shutdown` 在子域单元 unrealize 后移除这些 key 并释放
    runtime/service 引用；重复 plug 同一 slot 不残留旧条目或覆盖冲突。
    补 plug/unplug/plug 与 `services.keys()` 校验测试。
- **hotplug request_id 哨兵冲突**（`simulator/rhetsim-hotplug/src/{controller.rs,steps.rs,model.rs}`、`simulator/rhetsim-control/src/session.rs`）
  - `PendingAction.request_id` 改为 `Option<u64>`，初始 ready/auto-power 等
    内部完成使用 `None`；`SlotCompletion.request_id` 相应改为
    `Option<u64>` 并保持 serde/事件兼容规则（内部事件不生成 `cmd-0`）。
  - Session 不再把内部完成与用户 `RequestId(0)` 关联；补首个用户命令恰为
    `RequestId(0)` 与初始 slot ready 事件并存的回归测试。
- 验证：hotplug/control/core/realizer/pci/tests fmt、clippy、热插拔与
  H2 测试。

### Commit 3 — `fix(control): make session and scheduler lifecycle deterministic and bounded`

- **exit/reset latch 一次性消费**（`simulator/rhetsim-control/src/execute/runtime.rs`、`entry/rhetsim-cli/src/boot/platform/hooks.rs`、`simulator/rhetsim-control/src/session.rs`）
  - `SchedulerRuntime::take_exit_request` 不再缓存后永久返回同一请求；改为
    从 hooks/built 消费一次（Session 如需展示结果自行缓存），
    `reset_requested` 消费一次 Reset 后不再永久 true；hooks 的
    `pending_exit`/`last_request` 按请求类型一次性取走。补 Reset 只触发一次、
    PowerOff/Failure 不重复投递测试。
- **Stopped scope 不冷启动**（`simulator/rhetsim-control/src/execute/runtime.rs`）
  - `start()`/resume 只恢复 `Paused`，不再对 `Stopped` 调 `restart_scope`
    （避免 `cold_boot()` 破坏电源/热插拔状态机）；补 session stop 后 run
    的 scope 状态测试。
- **共享设备组空闲推进同临界区**（`simulator/rhetsim-control/src/free_running.rs`、`simulator/rhetsim-runtime/src/mttcg.rs`）
  - 把判定所有 scope 均非 Running/leader parked 与 clock/idle 推进收拢到
    group 同一时刻持锁的 `idle_advance` 路径，移除判定与推进分离窗口；
    补多 scope 竞争/兄弟进入 Running 时不推进、全 parked 仅 leader 推进测试。
- **QosAdapter 锁外回调与时间倒退报错**（`foundation/rhetsim-core/src/qos.rs`）
  - `submit_with` 在锁内预留队列容量/序号（或等价 reservation），释放锁后
    执行 `action()`，成功再锁提交；失败回滚 reservation，保证溢出先检查、
    状态不污染、回调可重入不死锁。
  - `advance_ns` 时间倒退返回错误（不再静默 `Ok(())`）；补回调重入、失败/
    溢出回滚、倒退报错测试。
- **Session 队列/事件有界与 evidence finalize 上抛**（`simulator/rhetsim-control/src/{session.rs,session/commands.rs,command.rs}`、`entry/rhetsim-cli/src/{monitor/runner.rs,run_document.rs,replay.rs}`）
  - 增加 `MAX_PENDING_COMMANDS` / `MAX_SESSION_EVENTS` 常量；命令队列满时
    `submit` 返回明确 `CommandError`（不阻塞仿真）；事件队列达到上限采用
    丢弃最旧并记录 dropped 计数/overflow 事件（不阻塞前端），状态查询可
    观察丢弃计数。
  - 自动 `finalize_evidence` 失败时置 `exit_code=1`、保存 `evidence_error`、
    发 `session.error` 事件并让 CLI/调用方可观察（显式 `finalize_evidence`
    继续返回 `Err`）；补写权限失败回归测试。
- **SyncBus partial advance**（`foundation/rhetsim-core/src/backend/timing.rs`、`foundation/rhetsim-core/src/bus/sync_bus.rs`）
  - `SyncBus::advance_to` 先对全部参与者做无副作用可推进校验（新增默认
    `validate_advance` 或等价预检），全部通过后再提交推进；失败时任何
    参与者都未推进且 `current_time_ns` 不变；补中途失败无部分推进测试。
- **Expanded 入口校验与 Platform root 安全**（`simulator/rhetsim-control/src/execute/build.rs`、`simulator/rhetsim-realizer/src/realizer/{mod.rs,platform_model.rs}`）
  - `ManifestDocument::Expanded` 路径进入 realizer 前执行
    `validate_expanded_with_catalog` 与 `expand_composites`（与 Author 路径
    同等 fail-closed）；realizer 构造 `Platform` 前确认存在 root 域，
    无 root 返回 `RhetError`；`Platform::root`/`root_mut` 不再以 `.expect`
    作为唯一防线（提供可失败入口并收紧调用点）。补非法 Expanded 拒绝与
    无 root 不 panic 测试。
- 验证：control/core/realizer/cli/tests fmt、clippy、控制面/调度/会话/
  Qos/SyncBus/Expanded 测试。

### Commit 4 — `fix(cpu): complete RISC-V state paths and harden x86 KVM SMP`

- **CSR 快照 19 字段 off-by-one**（`components/cpu/rhetsim-cpu-riscv/src/isa/csr.rs`）
  - `data.len() >= 19 * 8` 时读取 `stimecmp`/`sstc_active`，
    `>= 20 * 8` 时再读 `fcsr`（否则 0）；补 152 字节旧快照保留定时字段、
   fcsr 默认值回归测试。
- **WFI 唤醒源补齐 MSIP/SSIP**（`components/cpu/rhetsim-cpu-riscv/src/engine/mttcg.rs`）
  - `has_external_wake_source`/停机判定纳入 `MIP_MSIP|MIP_SSIP`（与
    `mie` 对应），WFI 等待软件中断不再当 NOP 忙等；补 MSIP/SSIP 唤醒与
    parked 测试。
- **decode 门控补齐**（`foundation/rhetsim-riscv-isa/src/lib.rs`、`components/cpu/rhetsim-cpu-riscv/src/isa/thead.rs`）
  - FP 转换指令校验 rs2 转换类型与保留位，非法编码进入 illegal 路径；
    XThead FP 指令执行前检查 `require_fp`/`misa.F/D` 门控；
    `th.ext` 在 `lsb > msb` 时 trap。补编码/门控回归测试。
- **ExecutionBackend load_state 完整性**（`components/cpu/rhetsim-cpu-riscv/src/engine/runner.rs`、`cpu/snapshot.rs`）
  - `save_state`/`load_state` 复用 `UnitSnapshot` 的完整状态布局（regs、
    fregs、vregs、pc、priv、insn_count、reservation、wfi/wfi_pulse、
    suppress_instret/cur_raw、vstart/vl/vtype/vcsr、CSR）；移除可疑的
    legacy 偏移 `min_size+1`，对旧格式只按明确校验的长度解析；加载后
    flush TLB/fast-TLB 并同步 JIT `misa`/扩展状态。补全字段 round-trip、
    TLB/JIT 失效回归测试。
- **MPRV trap 后 TLB 刷新**（`components/cpu/rhetsim-cpu-riscv/src/isa/arch.rs`、`isa/csr.rs`）
  - trap 前后比较有效特权级（M-mode 下 MPRV+MPP 变化导致 effective priv
    变化），不相同则 flush TLB 与 fast-TLB；补 MPRV+MPP=S trap 到 M 后
    裸模式访问不命中旧 S 翻译/fast-TLB 的回归测试。
- **x86 KVM 杂项**（`components/cpu/rhetsim-cpu-x86/src/kvm/{cpu.rs,smp.rs,run.rs,memory.rs,setup.rs}`）
  - SMP reset 通过统一的 per-vCPU reset 助手复位所有 vCPU（含 AP），不只
    BSP；vCPU 线程 panic 用 `catch_unwind`/按 index 收集，`vcpus` 不缩短，
    `bsp()` 改可失败访问避免 panic，错误传播为受控 `RhetError::Internal`。
  - `mmio_read`/`mmio_write`（含 SMP 路径）把未映射地址的 `AddressNotMapped`
    转为读全 1/写忽略，保留其它错误语义。
  - `GuestMemory::new` 页对齐尺寸计算使用 checked 运算，溢出返回
    `InvalidConfig`；补无 KVM 的纯 Rust helper/溢出测试，KVM 端到端测试在
    有 `/dev/kvm` 时执行。
- 验证：cpu-riscv/riscv-isa/cpu-x86/runtime/tests fmt、clippy、ISA
  compliance 与 difftest 回归。

### Commit 5 — `fix(runtime): bound JIT code cache and DMA read sizes`

- **JIT TB/JITModule 上限与重建**（`foundation/rhetsim-tcg/src/{engine.rs,host_backend.rs,host_backends/mod.rs}` 及各 host 后端；`components/cpu/rhetsim-cpu-riscv/src/engine/jit/frontend.rs`）
  - 增加 TB 条目上限与每个 `JITModule` 的编译函数/代码容量上限（初值建议
    `MAX_TB_ENTRIES = 8192`、`MAX_JIT_FUNCTIONS = 2048`，可通过测试配置
    降低阈值）；达到上限时清空 blocks/fast cache 并重建/替换 host
    `JITModule`（回收已 finalize 代码），新块在重建前回退解释执行。
  - 扩展 `TcgHostBackend` 的模块重置能力（默认/具体实现），确保
    `CompiledBlock` 指针在模块替换后不被继续执行；更新前端 `set_misa`/
    invalidate 与重建协同。补超限淘汰/重建、指针失效后回退解释器及执行
    正确性测试。
- **DmaPort/MemBus 全局单次长度上限与分块**（`foundation/rhetsim-core/src/{dma_port.rs,bus/mem_bus.rs}`、`simulator/rhetsim-realizer/src/dma_port.rs`）
  - 在 core 定义统一 `MAX_DMA_BYTES`（建议 64 MiB，与插件 ABI
    `RH_MAX_DMA_BYTES` 对齐）；`DmaPort::prepare` 超限拒绝，不分配/不整段
    翻译；`MemBus::read_bytes`/`write_bytes` 与 `DmaPortGuestMem::Backing::Host`
    拒绝超限请求并按内部 chunk 校验/拷贝（翻译与数据传输按 chunk 处理，
    保持 DMA 计数/错误原子性）；保留设备局部 clamp 作为第一道防线。
  - 补超限不分配、跨映射边界分块读写、`Host` backing 上限回归测试。
- 验证：tcg/core/realizer/cpu-riscv/tests fmt、clippy、JIT/DMA/MemBus
  测试。

## 每批统一验证

- `cargo fmt --all -- --check`（含 `templates/timer`、
  `templates/plugin-timer-rs` 若触及模板）；
- 各提交受影响 crate `cargo clippy --all-targets --no-deps -- -D warnings`；
- `RHETSIM_SKIP_REPORT=/tmp/review-b4-skip.tsv cargo test --workspace --no-fail-fast`
  （基线 2021 passed / 0 failed / 2 ignored；skip report 仅 6 条允许项）；
- 静态门禁：`scripts/check-arch-contracts.py`、
  `scripts/check-component-deps.sh`、`scripts/check-layer-deps.sh`、
  `scripts/check-doc-crates.py`、`scripts/check-skip-report.py --self-test`；
- `./run.sh test isa riscv-virt`（171 p-tests）与
  `PATH=$HOME/.local/opt/dtc-1.6.1/usr/bin:$PATH ./run.sh test difftest riscv-virt`
  （168/171，3 项 profile 排除不变）；
- 若涉及模板：`templates/timer`、`templates/plugin-timer-rs` fmt/test；
- dev-platform invariants、`./run.sh verify-lock`、`./run.sh status check`、
  `./run.sh test smoke` 在 pin/收口阶段执行（需用户明确 `pin`）。

## 实施前需确认的决策点

1. **提交拆分**：按上述 5 个逻辑提交实施，是否接受（比此前粗估的
   3–4 个多一个，因为把控制面与 CPU 状态拆开便于独立验证）？
2. **Session 有界策略**：命令队列满返回新 `CommandError`、事件队列满采用
   丢弃最旧并记录 dropped/overflow（不阻塞仿真），是否接受？
3. **hotplug 完成 ID**：`SlotCompletion.request_id` 改为 `Option<u64>`，
   内部 ready/auto-power 事件为 `None`，不再用 0 哨兵，是否接受？
4. **SyncBus/Session API**：`TimingModel` 增加默认 `validate_advance`
   （不破坏现有实现），evidence 自动 finalize 失败通过 `exit_code=1`/
   `evidence_error`/`session.error` 上抛，是否接受？
5. **JIT/DMA 初值**：JIT `MAX_TB_ENTRIES=8192`、
   `MAX_JIT_FUNCTIONS=2048`；DMA `MAX_DMA_BYTES=64 MiB`，是否按此初值
   实现（测试可降阈值）？
6. **x86 KVM panic 策略**：vCPU 线程 panic 返回受控 `RhetError::Internal`
   并保持 `vcpus` 可安全访问（不尝试恢复丢失的 VcpuFd），是否接受？

相关：[[review-2026-12-22-plan]]、`docs/reviews/2026-12-22-simulator-review.md`、
[[review-2026-12-22-b3]]。
