# RhetSim 模拟器源码评审报告（2026-12-22）

> 状态：评审记录 · 2026-12-22
>
> 评审基准：`rhetsim` @ `3c6c96fa988068374ea76ccdcc6f7edba07d8bd5`
> （dev-platform `env/versions.toml` 当前 pin，与检出 HEAD 一致）。
> 范围：73 个 crate，约 23.3 万行 Rust（生产约 14.1 万 + `tests/` 8.7 万 +
> 模板/工具），未特殊说明时路径相对 `repos/rhetsim/`。
> 方法：4 个子系统并行深审（①架构契约与依赖方向 ②核心执行路径
> ③DPU/PCI/virtio/热插拔/x86-kvm ④安全与健壮性横切），主会话对上一轮
> 关键修复与本轮 top 发现逐条回读源码复核，并实际运行 layer/component
> 依赖门禁、arch-contracts、doc-crates、fmt（全绿）与
> `cargo test --workspace`（**2007 passed / 0 failed / 2 ignored**，414 个
> target；首轮因磁盘写满失败，清出空间后重跑通过，见 §6）。
>
> 复核标记约定：
> - ✅已复核：主会话在本评审中亲自读过对应源码确认；
> - 🔍子系统审查：子系统评审代理逐行验证；报告经抽样交叉验证可靠。
>
> 关联：上一轮 [`2026-12-21-simulator-review.md`](2026-12-21-simulator-review.md)。

## 1. 总体判断

**上一轮（2026-12-21）的多数 Critical 已真实修复；本轮评审发现修复的覆盖
边界本身存在一条 critical 数据竞争，且 guest 可达崩溃/卡死仍有残留。**

上轮 base `a9536b15` 之后落的 18 个 closeout 提交
（`656388db` GUEST-HARDEN-2、`a084b5c5` CPU-COMPLIANCE-2、`7e29f531`
CONTROL-REGRESS、`be70669f` SKIP-AS-PASS、`ab9e60df` DEVICE/IOMMU、
`dc829c09` accel、`3c6c96fa` time 等）整体成色高：§2 逐项核实的全部
关键修复均确认落地且实现方式正确（WARL 掩码、MPP 修正、IOMMU flags、
skip 白名单机制、有界队列、LR/SC 键控 reservation、ARM WFI 等都不是
糊墙式修补）。

但本轮仍发现：

1. **critical 数据竞争**：`3c6c96fa` 移除了 MTTCG "fast mode" 标签，但单
   hart free-running 仍保留直接 DRAM fast-TLB 路径，而执行引擎无条件用
   worker 线程跑 hart——与主线程 `device_poll`/DPU DMA 并发访问同一块
   guest RAM（§3.1）。
2. **两条 guest 可触发的宿主崩溃/卡死**：DPU 内层 virtio-blk 切片
   panic；inner virtio service 在 MMIO 路径用真实墙钟忙等 2 秒并持锁
   （§3.2.1/3.2.2）。
3. **插件 ABI 边界三处缺陷**：class 表 stride 无上界、`RhUnitOpsV1`
   非 Option 裸函数指针、角色集合在 C 头/Rust/宿主三处漂移（§3.3）。
4. **调度器/时间模型与 "统一时钟" 目标仍有出入**：event-driven 提前停止
   仍推进到 deadline、JIT 整块突破指令预算、混合 scope 饿死 deterministic
   单元（§3.2.4-3.2.6）。
5. **架构契约层**：嵌套 composite 子域 id 与 validator 自相矛盾、
   foundation 两处 policy 泄漏、manifest 承载 boot 策略（§3.6）。
6. **FLR/热插拔生命周期一批 medium**：FLR 未实现/不撤在途 DMA/永久删
   IrqDomain 路由、卸载不撤 INTx、H2 卸载残留共享服务（§3.4）。

定位与上轮一致：继续正确性与验证闭环收敛，不建议铺平台面。

## 2. 上轮问题修复核实（`3c6c96fa` vs `a9536b15`）

### 2.1 确认落地

- ✅**DPU blk 无界分配 → 分块**：`components/accel/rhetsim-dpu-sapphire/src/blk.rs:96,145`
  按 `IO_CHUNK` 分块并 `checked_add`，不再 `vec![0u8; desc.len]`。
- ✅**virtio-net user 后端有界队列**：`components/net/rhetsim-virtio-net/src/user.rs:90`
  `mpsc::sync_channel(MAX_USER_TX_QUEUE)`。
- ✅**mideleg WARL 掩码**：`components/cpu/rhetsim-cpu-riscv/src/isa/csr.rs:479`
  `self.mideleg = val & MIDELEG_MASK`。
- ✅**MPP=2 WARL 修正**：`csr.rs:455-469` 写 mstatus 时保留上一个合法 MPP
  值，`:895-896` mret 路径清理非法 MPP；`isa/arch.rs:194-196` 按 S/M 匹配。
- ✅**virtio-iommu MAP 权限 flags**：`components/virtio/rhetsim-virtio/src/iommu.rs:115-124`
  读取 offset 32 的 flags、拒绝未知位、按位映射 `IommuPerms`。
- ✅**GICv3 typed config**：`components/intc/rhetsim-intc-gicv3/src/lib.rs:18`
  `Gicv3Config` 已存在。
- ✅**hotplug 双步进去重**：`entry/rhetsim-cli/src/boot/platform/hooks.rs:418`
  注释"exactly once per step via BuiltPlatform::hotplug_step"，
  `simulator/rhetsim-control/src/session.rs:614` 为唯一调用点。
- ✅**request_guest_poweroff 生产实现**：`hooks.rs:838` 已覆写为 latched
  platform exit（走正常 finish/dump/evidence 路径）。
- ✅**skip-as-pass 机制**：`tests/support/mod.rs:140-181`
  `RHETSIM_SKIP_ALLOW` 白名单 + `RHETSIM_SKIP_REPORT` TSV；CI
  `.github/workflows/*.yml:90-92` 设置报告/白名单，`:173-176` 增设
  cpu-compliance job（设 `RHETSIM_ISA_TESTS`/`RHETSIM_SPIKE` 且 allowlist
  为空——规范级测试不允许 skip）。
- ✅**MTTCG fast mode 标签移除**：`entry/rhetsim-cli/src/mttcg.rs:25`
  明确报错 "MTTCG fast mode was removed"。**但标签移除了，单 hart 的直接
  内存路径仍在**——见 §3.1。

- ✅**KPU replay 上限**：`components/accel/rhetsim-kpu-k230-model-api/src/analyze.rs:1215,1309`
  `if ops > MAX_COMPUTE_OPS` 拒绝（conv 与 PDP 路径均有）。
- ✅**io-dma 长度上限与分块**：`components/io/rhetsim-io-dma/src/lib.rs:33-34`
  `MAX_DMA_BYTES = 1<<20`、`DMA_CHUNK = 64 KiB`；`:145-195` 超限拒绝、
  `checked_add` 与分块 `port.read_guest`（改走 DmaPort，不再固定
  initiator 0）。
- ✅**ARM WFI 真实现**：`components/cpu/rhetsim-cpu-arm/src/isa/execute/system.rs:196-200`
  Wfi 置 `wfi=true/wfi_pulse=true`；`engine/mttcg.rs:40-42`
  `is_waiting_for_interrupt()` 委托 `cpu.is_waiting_for_interrupt()`（不再
  硬编码 false）。
- ✅**ARM 零字 halt/VBAR=0 halt 移除**：`engine/runner.rs` 已无取零字即
  halt 的逻辑；`isa/exception.rs:50-55` 异常向量按 `vbar + offset` 计算
  （无 VBAR==0 特判）。
- ✅**RISC-V LR/SC 语义修复**：`components/cpu/rhetsim-cpu-riscv/src/cpu/ops.rs:209-285`
  reservation 按 hart/PA/byte_size 键控且记录值掩码（`:215`），SC 检查
  size 与值（`:238-249`）；`:303-304,350` 普通 store 清除 reservation。
- ✅**run-dir prep 接线**：`simulator/rhetsim-control/src/run_dir.rs:103`
  新增 `prepare()`，调用点 `session.rs:428` `run_dir.prepare()?`。

### 2.2 未能复核

- 无剩余未复核项（磁盘恢复后已全部补查完毕）。

### 2.3 上轮问题中本轮确认仍存在的（升级/新增视角）

- 上轮 "插件 class 表 stride 只做下界检查（Minor）"——本轮按插件 ABI
  加固契约（`runtime-safety.md` 明确边界校验承诺）与 UB 性质升级为 high，
  并新发现同结构的非 Option 裸函数指针问题（§3.3.1/3.3.2）。
- 上轮 §3.5 的 MTTCG fast/直接 DRAM 问题——fast 标签移除但
  `use_direct` 在单 hart free-running 路径仍接线（§3.1）。

## 3. 当前仍存在的问题

### 3.1 Critical：单 hart free-running 仍走直接 DRAM fast-TLB，与主线程设备轮询构成数据竞争

✅已复核。证据链：

- `entry/rhetsim-cli/src/boot/platform/attach/root.rs:337-350`：
  `use_direct = !root_multi`——单 hart 时无条件 `set_direct_memory(ptr,
  base, size)`；注释仍写 "Direct-memory fast TLB stays a single-thread
  optimization only"。
- `root.rs:390-395`：`MttcgConfig { enabled: prep.mttcg_active ||
  root_multi, ... }`——单 hart 且未加 `--mttcg` 时 `enabled=false`。
- `simulator/rhetsim-runtime/src/mttcg.rs:643-656`：只有 `config.enabled`
  才调用 `cpu.enable_mttcg(...)`。
- `components/cpu/rhetsim-cpu-riscv/src/cpu/state.rs:241-265`：只有
  `enable_mttcg` 才清 `dram_host_ptr` 并 flush fast-TLB。
- `simulator/rhetsim-runtime/src/mttcg.rs:706-740`：**每个 hart 无条件
  `std::thread::spawn` worker 线程**（与 `enabled` 无关），主线程在
  `:751` 起进入 supervisor 循环，`:759` 注释 "Host-side device queues
  (virtio-net RX) are polled here"。

触发/后果：默认单 hart free-running 启动（JIT 默认开启）下，hart 在
worker 线程上经 fast-TLB 直接读写 DRAM 裸指针（绕过 MemBus/RwLock/
checker/安全世界与 MTTCG 时钟），而主线程同一时间在 device_poll 里把
virtio-net RX 帧、DPU DMA worker 把数据写进同一块 guest RAM——Rust 数据
竞争 UB（撕裂读写）+ 访问控制绕过。"single-thread optimization" 的前提
（hart 在主线程执行）已被线程化引擎破坏。与 `3c6c96fa` "移除 raw-DRAM
fast path" 的目标相悖。

建议：只要进入 free-running/MTTCG 引擎（无论 hart 数或 `config.enabled`）
一律 `enable_mttcg` 并清 `dram_host_ptr`；`enabled` 只表示附加策略（共享
monitor/时钟），不充当安全开关；或让 `use_direct` 以"执行是否线程化"为
条件，并加并发压力测试。

### 3.2 High：guest 可达崩溃/卡死与调度正确性

- ✅**3.2.1 DPU SramVirtioBlk 切片 panic（guest→host 崩溃）**
  `components/accel/rhetsim-dpu-sapphire/src/blk.rs:62-73,168`：OUT 请求
  （request=1）时，guest 令 chain[0] 带 `VIRTQ_DESC_F_WRITE` 且其余不带，
  `rposition` 得 `status_index=0`，随后 `chain[1..status_index]` 必然
  panic（`blk.rs:168`）。任何 guest 一次 virtio-blk notify 即可崩溃宿主
  会话。另 `chain[0].len` 被忽略（固定读 16 字节）、status 可能写回
  chain[0]。建议：校验头描述符 device-readable 且 `len>=16`、拒绝
  `status_index==0`、统计用安全切片。
- ✅**3.2.2 VirtioService::submit 在 MMIO 路径墙钟忙等 2 秒并持锁**
  `components/accel/rhetsim-dpu-sapphire/src/virtio_service.rs:69-107`：
  `:76` 取 `seq` 锁贯穿全程，`:92` `Instant::now()+2s`，`:93-106` 50µs
  轮询真实墙钟；调用链 `endpoint.rs:290-301` → `virtio/pci.rs:347-393,
  585-596`；x86 上还持有 `PciHost` 锁（`kvm/run.rs:237-255`）。内层
  Linux 未就绪时每次请求卡死 vCPU 线程 2 秒真实时间，其他 vCPU/设备
  PCI 访问与热插拔步骤全部停摆；`Instant` 使结果非确定。建议改为异步
  状态机（submit 记录 pending、在 poll/step 边界以模拟时间检查完成），
  至少释放 `seq` 锁、绝不在持锁 + vCPU 线程中墙钟 sleep。
- ✅**3.2.3 热插拔卸载不撤 INTx，中断线永久 assert**
  `components/virtio/rhetsim-virtio/src/pci.rs:1130-1155`：`detach()` 在
  确认 `detach_slot_function`/`set_slot_presence` 成功前就
  `*slot_msi = None`（`:1147`）丢弃固定 GSI 的 sender；`VirtioPci` 无
  `Drop` 清线，`shutdown()` 时 `slot_device` 已为 None；且经
  `DeferredMsiSender`（cell=None 时静默 `Ok(())`，`:684-699`）即便调用
  `clear_intx` 也是 no-op。guest 在 ISR 前把 INTx 拉高后卸载 → PLIC/GIC
  上该线永久高电平（中断风暴或重插后状态错误）。附带缺陷：detach 失败
  时 `slot_msi` 已空、设备仍 attached，中断静默丢失。建议：丢弃 sender
  前显式 `clear_intx()`（或先 `reset_slot`），成功后再清
  `slot_msi`/`slot_device`。
- ✅**3.2.4 event-driven 调度器 stop() 后仍推进到 deadline**
  `simulator/rhetsim-runtime/src/scheduler/event_driven.rs:211-214,247-254`：
  `if stop() { break; }` 后无条件 `advance_clocked_buses(deadline)`、
  `clock.set_now_ns(deadline)` 并返回 `deadline - start`。PowerOff/Reset
  /Session 停止后设备仍产生完成/中断事件，`simulated_ns`/elapsed 偏大。
  建议：break 时记录实际 `end`，只推进到 `end`。
- ✅**3.2.5 JIT 整块执行突破 exec/SliceBudget 指令预算**
  `components/cpu/rhetsim-cpu-riscv/src/engine/runner.rs:411-467`（预算
  剩余 1 时仍 `jit_step()` 执行整块，TB 最多 128 条指令）、
  `simulator/rhetsim-runtime/src/mttcg.rs:409-413`（`used > reserved` 的
  超额被 `saturating_sub` 静默丢弃）。JIT 与解释器伪时间/重放偏差，
  违背 `3c6c96fa` 的 exact per-slice budget。建议：`jit_step` 接受剩余
  预算并在 emit 端截断，`SliceBudget::commit` 显式记录超支。
- 🔍**3.2.6 混合 free-running + deterministic 平台饿死 deterministic 单元**
  `simulator/rhetsim-control/src/execute/runtime.rs:169-193`（两者皆假时
  不执行不推进）、`execute/run.rs:178-232`（free-running 全部完成即
  break，`has_deterministic_units` 被无视）。建议：`step` 无条件走
  `run_quantum_with_slice`，循环以"所有 scope 停止或预算耗尽"为准。
- ✅**3.2.7 PMP 只查访问首尾端点，全包络访问绕过规则**
  `components/cpu/rhetsim-cpu-riscv/src/isa/pmp.rs:239-273`：访问起点/
  终点都在某条规则之外（访问区间完全包住规则，如 misaligned 8 字节
  访问跨过 NA4 锁定条目）时循环跳过该规则并落到 `default_perms`——
  M-mode 可读写被锁 PMP 区间，Smepmp 约束可绕过。建议：改为区间相交
  判定，相交但非完全包含即拒绝。

### 3.3 High：插件 ABI 边界（malformed 输入 UB 与三处漂移）

- ✅**3.3.1 插件 class 表 stride 无上界 → 越界指针运算/非法读取**
  `foundation/rhetsim-plugin-host/src/loader.rs:187-213`：stride 取插件
  首 u32，`validate_headers` 只查下界（`RH_CLASS_DESC_V1_BASE_SIZE`），
  循环 `index.checked_mul(stride)` + `classes_ptr.add(offset)` +
  `read_unaligned` 无总表范围上限——畸形/损坏插件文件（如截断）即可
  UB/段错误。建议：stride 设合理上限并校验 `class_count * stride` 总表
  范围与 `isize::MAX`。
- ✅**3.3.2 `RhUnitOpsV1.create/destroy` 非 Option 裸函数指针**
  `foundation/rhetsim-plugin-abi/src/lib.rs:500-511`：`create`/`destroy`
  是 `unsafe extern "C" fn`（非空有效性不变量），C 插件置 NULL 时宿主的
  读取本身即 UB；`plugin-host/src/class.rs:253` 还在 `validate_headers`
  校验 `struct_size` 之前构造 `&*desc.ops`。建议：改 `Option<fn>` 或先
  按原始字节读取并判空再转换。
- ✅**3.3.3 ABI v1 角色集合 C 头/Rust/宿主三处漂移**
  `foundation/rhetsim-plugin-abi/include/rhetsim_plugin.h:70`
  `RH_ROLES_SUPPORTED_V1` 仅 4 角色，而
  `foundation/rhetsim-plugin-abi/src/lib.rs:108-137` 定义 bit8-15 的
  IRQ_PROVIDER/TIMER_SOURCE/BOOT_PROTOCOL/SYSTEM_DESCRIBER/MAIN_MEMORY/
  CONSOLE/SHUTDOWN_SINK/DEBUGGABLE 并纳入 `RH_ROLES_SUPPORTED_V1`（12
  角色）；`plugin-host/src/class.rs:39-86` `parse_roles` 接受这 12 个，
  而 `PluginUnit`（`unit.rs:268-280`）只注册 mem_target/irq_source 两个
  能力——C 插件按头文件无法表达扩展角色，宿主接受的扩展角色却是无
  vtable 支撑的"空角色"。文档明说以 C 头为准。建议：以一份定义生成/
  校验 C 头与 Rust 常量，v1 收紧到实际有能力支撑的角色。

### 3.4 Medium：DPU / PCI / virtio / 热插拔生命周期

- 🔍**FLR 不取消/复位在途 DMA**：`components/accel/rhetsim-dpu-sapphire/src/pci.rs:55-77`
  `reset_function` 只清 irq_remap/msix/mbox/VF；`src/dma.rs:354-523`
  worker 完成后仍置 DONE/递增 SEQ 并 `queue_msi`——FLR 后旧 job 仍完成
  并触发中断（remap 表已空时回退 guest MSI-X 表），DMA 寄存器残留。
- 🔍**FLR 永久删除 manifest 编程的 IrqDomain 路由**：
  `simulator/rhetsim-realizer/src/boundary_ext.rs:402-409`（`reset_stream`
  `routes.retain` 删除）、`:643-653`（FLR 调 `reset_stream`），路由仅在
  `boundary_plan.rs:186-197` 构建时编程一次、无重编程路径——FLR 后该
  stream 的 MSI 永久失败。建议：区分 guest 可编程 remap 与 manifest
  静态路由，FLR 只清前者。
- 🔍**virtio-pci 从未启用 FLR**：`components/virtio/rhetsim-virtio/src/pci.rs:106-135`
  手写 PCIe cap（`data[0xa0]=0x10`）但从不调 `PciConfig::enable_flr`，
  `pcie_cap=None` → guest 写 Device Control bit15 不触发任何 FLR；
  DPU VF virtio 的"FLR"还不清 command/MSE（`dpu-sapphire/src/pci.rs:300-323`）。
- 🔍**PCI 配置空间写掩码过宽**：`foundation/rhetsim-pci/src/config.rs:305-357`
  `is_writable` 允许 `0x40..=0xbf`，覆盖 MSI-X cap ID/next/table/PBA
  offset 与 PCIe Device Capabilities（可清 FLR capable bit28）等只读
  字段；DPU/VirtioPci 每次 config 写还强制改写 0x42/0x43。
- 🔍**64-bit BAR 逐 dword 写入被 `enforce_slot_bar` 误清**：
  `foundation/rhetsim-pci/src/slot.rs:760-790` 每次写后立即校验；guest
  先写低 dword（与旧高 dword 组合出窗口外地址）即被清 0，再写高 dword
  后 BAR 丢失。非 slot/VF BAR 完全不受窗口约束，x86 上可遮蔽其他 MMIO
  区域。建议：以高 dword 写入为提交点做原子校验。
- 🔍**热插拔 PowerOff 绕过 quiesce**：`simulator/rhetsim-hotplug/src/steps.rs:295-342`
  直接 `child.power`，与设计 PW1 "power off = quiesce + ..." 冲突；
  卸载后 `PciHost` slot `power_on` 仍 true 而控制器快照 `power=Off`
  不一致；H2 power 失败无回滚（`execute/hotplug_domain.rs:255-289`）。
- 🔍**virtio-pci 写 status=0 复位不完整**：`components/virtio/rhetsim-virtio/src/pci.rs:211-221`
  `reset_device` 不清 `feature_select`/`msix_config`/`queue_select`（对比
  `:191-204` `reset_slot` 完整），驱动复位后按默认 select=0 读特征会读
  错；virtio-mmio 已正确处理，pci 不一致。
- 🔍**H2 卸载残留 SharedServices 条目**：
  `simulator/rhetsim-control/src/execute/hotplug_domain.rs:314-381`
  卸载不清理子域注册的 `host_memory:*/mem_target:*`（
  `realizer/domain.rs:281-295` 写入共享 `platform.services`），子域内存
  不释放、重复 plug 覆盖同名条目。
- 🔍**DPU MemTarget/U128**：`components/accel/rhetsim-dpu-sapphire/src/memory.rs:172-197`
  接受 `MemAccessSize::U128`，`src/units.rs:273-280` 读 `.take(8)` 丢弃
  高 64 位、写零扩展——违反统一地址空间规则（应
  `InvalidAccessSize(16)`）。
- 🔍**x86 KVM 杂项**：SMP reset 只复位 BSP（`kvm/cpu.rs:131-149`）；某
  vCPU 线程 panic 后 `vcpus` 变短、`bsp()` 可越界 panic；未映射 MMIO
  直接 `RhetError` 终止 VM（应读全 1/写忽略）；GuestMemory 页对齐乘法
  无 checked（`kvm/memory.rs:15-17`）。

### 3.5 Medium：调度 / 控制面 / 时间模型

- 🔍**exit/reset latch 永久返回**：`simulator/rhetsim-control/src/execute/runtime.rs:199-253`
  `last_exit` 一旦非空永久返回同一请求，`reset_requested()` 在首次 Reset
  后永远 true（可能无限重启）；`hooks.rs:821-836` 同构。建议：一次性
  事件消费式 API（Session 需要缓存时自存）。
- 🔍**resume 冷重启 Stopped scope**：`execute/runtime.rs:97-151` 对
  `Stopped` 调 `restart_scope`（`scheduler/scope.rs:202-234` 触发
  `cold_boot()`）——session stop 后再 run 会把已下电子域冷启动，破坏
  电源状态机与热插拔语义。建议：只恢复 `Paused`。
- 🔍**hotplug `request_id==0` 哨兵冲突**：`simulator/rhetsim-hotplug/src/controller.rs:180-194`、
  `steps.rs:125-196` 用 0 当占位哨兵且据此发伪 `slot.plug.completed`；
  `session.rs:258,708-716` 首个用户命令恰为 `RequestId(0)`——初始 slot
  ready 事件与 `cmd-0` 错误关联。建议：`Option<u64>` 内部状态，Session
  id 从 1 起或独立命名空间。
- 🔍**共享设备组空闲推进竞态**：`simulator/rhetsim-control/src/free_running.rs:294-325`
  检查与推进分离（判定后释放锁，sibling 可在此窗口进入 Running），
  `runtime/mttcg.rs:273-281,823-905` 在 `clock.fetch_add` 前不再复查
  全组 parked。建议：判定与推进同临界区。
- 🔍**CSR 快照 19 字段 off-by-one**：`cpu-riscv/src/isa/csr.rs:880-945`
  读取条件 `data.len() >= 20*8`，19 字段（152B）旧快照的
  `stimecmp`/`sstc_active` 被丢弃。建议：`>=19*8` 读定时字段，
  `>=20*8` 再读 fcsr。
- 🔍**WFI 漏 MSIP/SSIP 唤醒源**：`cpu-riscv/src/engine/mttcg.rs:91-94`
  只查 `MEIP|SEIP`；等待软件中断的 WFI 被当 NOP 忙等，消耗共享预算、
  阻止 all_parked 空闲推进。
- 🔍**decode 门控遗漏**：`foundation/rhetsim-riscv-isa/src/lib.rs:304-326`
  FP 转换不校验 rs2 转换类型与保留位（非法编码不 trap）；
  `cpu-riscv/src/isa/thead.rs:87-96,356-426` XThead FP 指令绕过
  `require_fp`/`misa.F/D` 门控，`th.ext` `lsb>msb` 不 trap。
- 🔍**ExecutionBackend::load_state 不完整**：`cpu-riscv/src/engine/runner.rs:501-537`
  缺 vregs/insn_count/reservation/wfi 等字段，恢复 satp/priv 后不
  `tlb.flush()`/`flush_fast_tlb()`、不同步 JIT misa；legacy 偏移 `:522-524`
  可疑（`min_size+1`）。与 `cpu/snapshot.rs:136-242` 的 UnitSnapshot
  路径不一致。
- 🔍**QosAdapter 持锁执行回调 + 时间倒退静默**：`foundation/rhetsim-core/src/qos.rs:493-533`
  `:509` 在状态锁内执行 `action()?`（潜在 ABBA 死锁），`:594-602`
  `advance_ns` 时间倒退 `return Ok(())` 不报错。
- 🔍**Session events/命令队列无界**：`session.rs:213-214,1071-1088`
  `Vec<SessionEvent>`/`VecDeque` 无上限无背压，违反 CP-E1 有界队列
  契约，慢前端可拖垮会话内存。
- 🔍**evidence finalize 失败被吞**：`session.rs:756-766` 仅
  `tracing::warn!`，命令仍成功、`exit_code` 保持 0，CI/前端无法感知
  证据不完整。
- 🔍**SyncBus partial advance**：`foundation/rhetsim-core/src/bus/sync_bus.rs:189-195`
  逐参与者 `?` 提前返回时已推进部分参与者但 `current_time_ns` 未更新。
- 🔍**build_platform Expanded 入口绕过 validator/composite 展开**：
  `simulator/rhetsim-control/src/execute/build.rs:81-96` Expanded 分支直接
  `realize_expanded`，不 `validate_expanded`/`expand_composites`；
  `realizer/platform_model.rs:210-223` `Platform::root` 对无 root 域
  `.expect(...)`。
- 🔍**MPRV trap 后 TLB 不刷新**：`cpu-riscv/src/isa/arch.rs:165-176`
  `enter_priv` 仅 mode 变化才 flush；M-mode 以 MPRV+MPP=S 建立翻译后
  trap 到 M（MPP 改为 M、effective_priv 变化），`trap_enter_m`
  （`arch.rs:248-267`、`csr.rs:756-777`）不触发 flush，旧 S 翻译/fast-TLB
  条目可能被 M-mode 裸模式访问命中。建议补回归测试锁定。

### 3.6 Medium：资源上限（guest→host 资源耗尽）

- ✅**JIT block 缓存/JITModule 无上限**：`foundation/rhetsim-tcg/src/engine.rs:193-268`
  `blocks` HashMap 对 `(pc, priv, satp)` 无容量上限；`invalidate_all`
  只清 map，Cranelift `JITModule` 已 finalize 的代码从不回收——guest
  自修改代码/大范围跳转可让宿主内存无限增长（与 status 中开放的 P7
  "page-level TB invalidation" 同源）。建议：TB 数上限 + 淘汰/重建
  JITModule，超限回退解释执行。
- 🔍**DMA 读长度无全局上限**：`simulator/rhetsim-realizer/src/dma_port.rs:165-204`
  `prepare(request.len)` 无上限、`translate` 整段翻译；
  `foundation/rhetsim-core/src/bus/mem_bus.rs:394-425` `read_bytes`
  按请求长度直接 `vec![0u8; len]`；`core/src/dma_port.rs:239-267`
  `Backing::Host` 同构。个别设备有局部 clamp，但契约层缺第二道防线。
  建议：`DmaPort::prepare`/`MemBus::read_bytes` 全局单次上限（如
  64MiB）+ 分块。

### 3.7 Medium：架构 / 分层契约

- ✅**嵌套 composite 子域 id 与 validator 冲突**：
  `simulator/rhetsim-manifest/src/pipeline/composite.rs:157-163` 非 root
  父域生成 `"{parent}.{unit}"`（含 `.`），而
  `data/expanded.rs:149-155` 明确拒绝非 root 含 `.` 的 id——嵌套
  composite 展开产物必被 validator 拒绝（fail-closed，当前生产拓扑未
  触发，但契约允许任意深度复合，且 composite 展开不递归）。建议：
  id 只用单段，层级完全由 `parent` 字段表达；展开改 worklist 到不动点。
- ✅**foundation/rhetsim-acpi 承载 QEMU fw_cfg loader 策略**：
  `foundation/rhetsim-acpi/src/lib.rs:239-364,403-449` 生成 `etc/acpi/tables`
  blob 与 QEMU 128 字节 loader script，违反 foundation policy-free 定位
  （fw_cfg 设备模型本身在 `cpu-x86/src/devices/fw_cfg.rs`）。建议：迁到
  x86 boot 适配层，acpi 只留通用表容器/校验/layout。
- ✅**kit::conformance 环境变量驱动文件写入**：
  `foundation/rhetsim-kit/src/conformance.rs:91-111` 读
  `RHETSIM_CONFORMANCE_DIR` 并 `create_dir_all`/`fs::write`，且
  `simulator/rhetsim-component-conformance/src/conformance.rs:122` 默认
  触发。建议：kit 只留数据 + 序列化，落盘移到 simulator/调用侧。
- 🔍**manifest 超出"声明数据"定位**：`simulator/rhetsim-manifest/src/plans/boot_plan.rs`
  （1161 行 boot 策略：默认装载偏移、路径规划、角色/可行走性）+ 
  `plans/dtb.rs` FDT 转发层 + `embedded_platforms.rs`——执行策略与声明
  schema 混居，且使 manifest 依赖 fdt。建议：boot 规划迁
  realizer/control，manifest 只留 schema/loader/expander/validator。
- 🔍**entry/rhetsim-cli 13k 行组合根过重**：`src/boot/` 3835 行（hooks
  854、attach 466、console 458）、run_document 803、quick 766、replay
  691——平台生命周期/回放驱动/quick 解析持续在 entry 沉淀，与
  layering.md "入口保持薄" 的定位渐远。建议：继续向 control/runtime
  收敛并设行数预算。
- ✅**templates 合并规则与冻结文档不一致**：
  `simulator/rhetsim-manifest/src/data/layers.rs:760-780`：units 同 id
  覆盖后移到末尾（符合 `manifest-composition.md:46`），templates 原地
  替换不移动。建议：统一 remove-then-push 语义或明确文档化差异并加
  拓扑回归测试。
- 🔍**其他结构项**：`rhetsim-acpi` 仅因 error/SystemDescSink 依赖整个
  kit façade（`Cargo.toml:7`）；fdt（chosen patch）/dtb（overlay）/
  manifest（`plans/dtb.rs` 转发）三处"改树"入口归属不清；
  dpu-sapphire/composite-npu 的兄弟组件 dev-dependencies 与 layering.md
  "无过渡例外"表述不一致（门禁忽略 dev）；core（10.2k）/control
  （11.3k）超大 crate 的契约/机制/编排边界主要靠目录纪律维持。

### 3.8 Low 汇总（择要）

- **CPU**：PC 用普通 `+=` 加法，顶端页取指后可溢出 panic
  （`isa/execute.rs` 多处）；`fp_math` 硬编码 x86_64 glibc fenv 常量
  （aarch64 宿主舍入模式静默失效，`fp_math.rs:30-49`）。
- **DPU/KVM**：`vf_net` 无 quick 配置入口（`builtin_presets.rs:694-806`）；
  DmaPort 安全 world 硬编码 `Normal`（`dpu-sapphire/src/endpoint.rs:65-76`、
  `virtio/pci.rs:961-975`）；DPU VF virtio-net 未 `set_interrupt_line`
  （MSI-X 关闭时 INTx 永不触发）；CF8/CFC 部分宽度读写实现错误
  （`foundation/rhetsim-pci/src/host.rs:467-530`）。
- **资源/清理**：qcow2 `Drop` 吞 flush 错误（`disk-image/src/qcow2.rs:604-607`，
  COW bitmap 未持久化 → 重启后覆盖层损坏）；virtio-net slirp worker
  join 忽略且 panic 时 `slirp_cleanup` 不执行；monitor accept/reader、
  stdin/FIFO/KVM 串口线程 detached 不 join（`dev_monitor.rs`、
  `qmp_monitor.rs`、`boot/console.rs`、`monitor/input.rs`）；声明了
  IRQ_SOURCE 但线未连接时静默当 None（`plugin-host/src/unit.rs:238-242`）。
- **ABI/文档口径**：插件 userdata/error 指针仅判空（伪造指针可致宿主
  UB/受限写，`plugin-host/src/host.rs:100-126`）；`catch_unwind` 对
  非 Plugin API 插件的 `extern "C"` panic 不成立（文档 `runtime-safety.md:57-61`
  需明确"仅防御性兜底"）；termios/sigaction 返回值忽略
  （`boot/console.rs:435-457`、`kvm/smp.rs:26-42`）。
- **测试盲区**：blk 畸形 descriptor、JIT 预算边界、混合 scope、
  PMP 包络访问、FLR 生命周期、CF8/CFC 部分宽度均无回归测试。

## 4. 真实优点（"不黑"）

- **closeout 成色真实**：上轮关键修复逐项复核全部确认落地且实现方式
  正确（§2.1），不是糊墙；skip-as-pass 的白名单 + CI 空 allowlist 的
  cpu-compliance job 设计正确。
- **分层与门禁是真落地**：本轮实测 `check-layer-deps`（61 包）、
  `check-component-deps`（36 crate）、`check-arch-contracts`、
  `check-doc-crates`、`cargo fmt --check` 全绿；依赖方向图无环、
  foundation 无违规依赖。
- **核心抽象实现与冻结契约一致性高**：DomainRuntime 无 scheduler/
  线程/时间推进字段（I1）、Boundary 非 Domain 成员（I6）、跨域只经
  Boundary 视图——架构代理逐条核对未发现违反。
- **manifest fail-closed 体系完整**：文档形式判定、逐层合并规则、
  `deny_unknown_fields`、带 file:line 的诊断、Realizer 硬错误——上轮
  FAIL-CLOSED 收口质量高。
- **PLIC/GIC 与 virtio 基础健壮性**：上轮确认的高质量实现本轮复查仍
  成立；virtqueue 几何/坏链/used ring 顺序校验完整。
- **证据链与插件边界有真对抗测试**：canonical JSON/SHA-256、伪造
  指针/panic/SemVer 测试存在——但 §3.3 说明边界校验仍有三个缺口。

## 5. 建议优先级

1. **修 critical 数据竞争（§3.1）**：free-running 路径一律
   `enable_mttcg`/清 `dram_host_ptr`（或按"执行是否线程化"条件化
   `use_direct`），加并发压力测试——改动小、性质严重。
2. **guest 可触发崩溃/卡死三件套（§3.2.1-3.2.3）**：blk 切片 panic、
   service 墙钟忙等、卸载 INTx——都是小改高收益。
3. **插件 ABI 边界三件套（§3.3）**：stride 上限、`Option<fn>`、
   角色集统一——对齐 plugin-harden 契约。
4. **调度/预算正确性（§3.2.4-3.2.7）**：stop 推进、JIT 预算、混合
   scope、PMP 包络——各配回归测试，继续完成 `3c6c96fa` 的时钟统一。
5. **资源上限（§3.6）**：JIT TB 上限（并入 P7 决策）、DMA 全局长度
   上限——guest→host 资源耗尽防线。
6. **FLR/热插拔生命周期（§3.4）**与**控制面 latch/事件语义（§3.5）**。
7. **架构契约小修（§3.7）**：嵌套 composite id、foundation 两处 policy
   迁移、templates 合并语义——低风险纯结构项。

## 6. 说明

- **实测结果**：`cargo test --workspace` **2007 passed / 0 failed /
  2 ignored**（414 个 target，较上轮 +130）；layer/component 依赖门禁、
  arch-contracts、doc-crates、`cargo fmt --check` 全绿。clippy 未跑
  （全量 `-D warnings` 受 rust 1.100 的 uart/sdhci 历史 lint 影响，
  按惯例仅对改动 crate 用 `-p`）。
- **skip 口径**：默认环境下 `isa_compliance`/`spike_difftest` 等
  外部资产测试在 0.00s "通过"——`RHETSIM_ISA_TESTS`/`RHETSIM_SPIKE`
  未设时按 `support::skip` 静默跳过（libtest 捕获通过测试的 stderr，
  日志中不可见 `RHETSIM_SKIP` 行）。CI 侧已由 `RHETSIM_SKIP_ALLOW`（
  cpu-compliance job 为空 allowlist）+ `RHETSIM_SKIP_REPORT` TSV 收口
  （上轮 be70669f 修复确认落地）。
- **磁盘事件**：首轮 `cargo test --workspace` 因 Claude Code 临时目录
  所在卷写满（0 MB）失败；经用户确认删除 `repos/rhetsim/target`
  （7.9 GB 构建产物）后恢复，测试重跑通过。评审全程未删除其他任何
  文件。
- 评审为只读：未修改 `repos/rhetsim` 与 dev-platform 任何源码；本报告
  是本轮唯一产出文件。
- 多条问题的行号基于 `3c6c96fa`；后续修复后行号可能漂移，以代码语义
  为准。
