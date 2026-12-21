# RhetSim 模拟器源码评审报告（2026-12-21）

> 状态：评审记录 · 2026-12-21 10:14 CST
>
> 评审基准：`rhetsim` @ `a9536b151bc27b9181a451838d9394afee22b2cb`
> （dev-platform `env/versions.toml` 当前 pin；与 `origin/dev` 最新提交一致）。
> 范围：70 个 crate，约 14.1 万行生产 Rust + 8.1 万行测试（`tests/`，另含
> crate 内联测试）。未特殊说明时路径相对 `repos/rhetsim/`。
> 方法：6 个子系统并行深审（CPU/ISA/JIT/MTTCG、内存·DMA·IOMMU·virtio·PCI、
> 中断·FDT·ACPI、manifest·realizer·runtime·control·CLI·plugin、加速器·K230·平台、
> 测试·门禁·文档），关键结论由主会话逐条回读源码复核；另实际运行
> `cargo test --workspace`、`cargo clippy --workspace --all-targets -- -D warnings`、
> `cargo fmt --all -- --check`、rhetsim 四套门禁及自测、dev-platform 两份
> invariant 门禁。
>
> 复核标记约定：
> - ✅已复核：主会话在本评审中亲自读过对应源码确认；
> - 🔍子系统审查：子系统评审代理逐行验证；报告经抽样交叉验证可靠。
>
> 实测结果：`cargo test --workspace` **1877 passed / 0 failed / 2 ignored**；
> clippy `-D warnings`、fmt、layer/component/arch-contract/doc-crate 门禁及
> 自测、dev-platform `check_5a_invariants.py` / `check_cpu_mod_invariants.py`
> 及自测全部通过；全 workspace 无 `RHETSIM_SKIP` 输出。
> **未运行**真实 Linux 启动与 Spike/riscv-tests difftest（需外部资产/实例构建；
> 这些测试在默认环境下 skip）。
>
> 关联：上一轮评审 [`2026-12-20-simulator-review.md`](2026-12-20-simulator-review.md)。

## 1. 总体判断

**这是一个有真材实料、工程纪律少见的虚拟原型项目；但不是"收口完成"的状态。**

不是玩具：RISC-V/ARM 都是手写解码器 + 解释器 + Cranelift JIT 的真模型，
x86 走 KVM；KPU 是 GNNE 真指令级解释器，AI2D 真做双线性缩放，NPU/GPGPU
是真计算；证据链（canonical JSON/digest/replay/observed 分离）与插件 ABI
硬化有真实设计；静态卫生好（0 个 `todo!/unimplemented!`，大量 `unwrap`
属不变量断言）。

但上一轮（2026-12-20）评审的多数 Critical 虽已真实修复，二次审查仍发现：

1. **guest 可控路径仍有宿主 OOM / 长时间卡死**（DPU、KPU perf、virtio-net、
   DMA 引擎、AI2D）——GUEST-HARDEN 没有扫干净；
2. **CPU 特权/原子/ARM JIT 语义还有硬伤**（`mideleg`、`MPP=2`、LR/SC、
   MPRV、ARM WFI/零字 halt/JIT 分歧）——CPU-COMPLIANCE 只修了第一层；
3. **控制面多个"已收口"项在生产路径实际不可用或有回归**（优雅关机、
   带 IP replay、热插拔双步进、批处理 `--run-time`、run-dir 复用）；
4. **验证体系存在 skip-as-pass 盲区**，rhetsim 自身 CI 全绿不代表规范级
   测试真的跑了；另有文档/门禁漂移。

定位上：是可继续投入的虚拟原型底座，但离"可信平台 / 可验收模拟器"还需要
一轮以正确性和验证闭环为主的收敛，不建议继续铺平台面。

## 2. 上轮问题修复核实（确认落地）

- **CPU 合规第一层**：非法 OP/OP-IMM/OP-32/AMO/CSR/FP 编码在 decode 拒绝且
  JIT/解释器同路径 trap（`foundation/rhetsim-riscv-isa/src/lib.rs:236-578`）；
  总线错误转 guest fault（`components/cpu/rhetsim-cpu-riscv/src/cpu/memory.rs:80-150`）；
  未映射 CSR trap、`mcounteren/scounteren`、`misa` WARL、`mtvec/stvec` 保留位、
  FP/XThead/CBO/RVV 门控已落地；MTTCG 下清掉 fast-TLB direct-memory 并移除
  `RiscvCpu` 的 `unsafe impl Send/Sync`（`cpu/state.rs:241-265`）。
- **difftest**：去掉迁就实现的 Spike 旗标，解释器按提交锁步比较 CSR/tval/内存，
  JIT 另跑终态对拍（`tests/components/cpu-riscv/spike_difftest.rs`），仅 3 个
  profile 排除项且列出原因。是否真正执行见 §3.8。
- **MemBus 收口**：未对齐不再绕过越界/权限；atomic RMW/CAS 要求读写权限；
  strict overlap；U128 显式拒绝（`foundation/rhetsim-core/src/bus/mem_bus.rs:130-357`）。
- **virtio 基础健壮性**：`FEATURES_OK` 校验、used ring 顺序与写失败保留、
  坏链错误完成不 wedge、队列大小/几何/溢出校验（`components/virtio/rhetsim-virtio/src/virtqueue.rs:44-204`、
  `components/virtio/rhetsim-virtio/src/pci.rs:269-312`）。
- **PLIC 质量最好**：最高源可达、claim 清 pending + owner、level 重挂/edge
  锁存、配置校验去 assert、K230 怪癖隔离（`components/intc/rhetsim-intc-plic/src/lib.rs`）。
  GICv3 IROUTER/EOI 重挂/跨 GICR-GICD 优先级、CLINT 宽度、`mip.SEIP` 保护
  已修（✅已复核主要路径）。
- **Realizer fail-closed**：未知 kind、漏 IRQ、map 失败变硬错误；manifest
  `deny_unknown_fields` 覆盖广、诊断带 file:line（`simulator/rhetsim-realizer/src/realizer/domain.rs:144-151,395-430`、
  `simulator/rhetsim-manifest/src/pipeline/validator.rs`）。
- **证据链与插件边界**：canonical JSON 排序 + SHA-256、observed/canonical
  分离、artifact 校验、replay 进主 CLI 并记录命令参数
  （`simulator/rhetsim-control/src/evidence.rs`、`entry/rhetsim-cli/src/replay.rs`）；
  插件 FFI `catch_unwind`、边界/长度/伪造 error buffer/SemVer 校验 +
  真 C 插件测试（`tests/plugin/abi.rs` 15 个测试）。
- **UNIT-CAP**：`Unit` 收窄为 11 个生命周期方法（`foundation/rhetsim-core/src/unit.rs:360-403`），
  能力走注册表；死代码（旧 `SimClock` 空壳、`vm_exit`、`unit_thread`、
  `MemSpace`、`bus-pci` 旧模型）确已清理；`SimClock` 接回单一时钟。
- **内存/磁盘加固**：io-dma 溢出检查、virtqueue 几何/溢出、virtio-iommu
  状态下溢检查（`tests/components/guest-harden.rs` 有对应对抗测试）。
- **KPU/AI2D**：KPU 真 GNNE 解释器；生产 job trace/replay 步数断言、功能/perf
  失败语义（`failed_jobs`、`end<start`、AI2D `intr_mask`）已对齐一部分；
  NPU/GPGPU 分配/VRAM 范围检查大都落地；"calibrated" 措辞已改。
- **文档诚实度**：合成帧、桩设备、未标定 perf 模型、声明-only
  CXL/chiplet 基本都有明确标注。

## 3. 当前仍存在的问题

### 3.1 Critical：guest 可控的宿主 OOM / 长时间卡死

- ✅**DPU virtio-blk 无界分配**：`components/accel/rhetsim-dpu-sapphire/src/blk.rs:83`
  对 device-writable 描述符直接 `vec![0u8; desc.len as usize]`，`desc.len` 是
  guest u32（最大 4 GiB），分配前无上限检查；`:104` 同类。guest 一条描述符
  即可让宿主 abort/OOM。
- ✅**KPU perf replay 无界循环且与功能模型 accept/reject 不一致**：
  `components/accel/rhetsim-kpu-k230-model-api/src/analyze.rs:1127-1150`
  （conv）、`:1233-1253`（PDP）无 `MAX_COMPUTE_OPS`/维度上限；功能模型在
  `components/accel/rhetsim-kpu-k230/src/interpreter/conv.rs:66-73,153-159`、
  `pdp.rs:58-65,79-86` 对同配置直接拒绝。PDP `65535×65535`、3×3 核会让
  perf 同步跑约 3.9e10 次循环（`components/accel/rhetsim-kpu-k230-perf/src/device.rs:437-500`
  在 `handle_ctrl_write` 内同步调用，`:502-539`）→ guest 写一次 MMIO 即可
  长时间占死 vCPU 线程。replay 还接受功能模型拒绝的独立 PDP/MFU/L2 越界程序。
- ✅**virtio-net 默认 user(slirp) 后端无界队列**：
  `components/net/rhetsim-virtio-net/src/user.rs:88,118` 每次 guest TX 塞进
  无界 `mpsc::channel`，worker 只 `try_recv`（`:226`）；一次 notify 最多
  128×64 描述符，反复 notify 可撑爆宿主内存（`user` 是默认后端）。
  socket 后端在 MMIO 路径持锁阻塞 `write_all`
  （`components/net/rhetsim-virtio-net/src/lib.rs:243-260`），对端停滞会冻结
  vCPU/全局 PCI 锁。
- ✅**DMA 引擎在 guest MMIO 写内同步做最长约 5.12 亿次总线事务**：
  `components/io/rhetsim-io-dma/src/lib.rs:126-152,302-307`，`LENGTH=0xFFFF_FFFF`
  直接长循环；且读写固定用 initiator 0、绕过 DmaPort 翻译/`visible_to`
  （`:138-141`）。
- ✅**AI2D perf pending 队列无深度上限**：
  `components/accel/rhetsim-ai2d-k230-perf/src/device.rs:443-450`，guest 连续
  写 trigger 可无限入队（`VecDeque` 无界）。

### 3.2 Critical/Major：CPU 特权架构、原子与 ARM

- ✅**`mideleg` 未做 WARL 掩码，会静默丢中断**：
  `components/cpu/rhetsim-cpu-riscv/src/isa/csr.rs:461` 原样存；
  `pending_interrupt`（`csr.rs:674-725`）把 `mideleg` 位从 M 分支扣掉，但
  S 分支只处理 SEIP/SSIP/STIP/LCOFI。写 `mideleg |= 1<<7` 后 MTIP 在 M/S
  两侧都取不到（M 级中断不应可委派）。
- ✅**`MPP=2` 被接受为特权级 → 绕过页表 U 位检查**：
  `csr.rs:109,149-157,452,773` 接受并返回 2；`isa/arch.rs:155-161` 直接切到
  `priv_mode=2`；`isa/mmu.rs:217-247` 只判 `priv==0/1`，priv 2 不做 U/SUM
  检查且 `access_world(2)` 为 Normal。
- ✅**RISC-V LR/SC/AMO 语义破坏**：非 MTTCG 路径 reservation 只存
  `Some(pa)`（`cpu/ops.rs:258`），普通 `store()` 从不清 reservation
  （`cpu/ops.rs:163-177`），SC 不看 size 也不看值（`:262-273`）——`LR.W; SW;
  SC.D` 会成功并写 8 字节；MTTCG SC 用值 CAS（`:210-227`），存在 ABA 误成功；
  AMO 无对齐检查（`isa/execute.rs:555-580`）。
- ✅**ARM WFI 仍是 NOP（上轮遗留）**：`components/cpu/rhetsim-cpu-arm/src/isa/execute/system.rs:196-199`
  只处理 `Halt`，`cpu/ops.rs:255-257` 返回 `Wfi` 落入 `pc += 4`；JIT
  `engine/jit/emit/system.rs:138` 什么都不生成；`ArmMttcgHart` 的
  `is_waiting_for_interrupt()`/`wake_from_wfi()` 硬编码 `false`
  （`engine/mttcg.rs:40-71`）。Linux idle 的 WFI 变成空转。
- ✅**ARM guest 可以让模拟器停摆**（非架构行为）：取到 0 字直接
  `halted=true`（`engine/runner.rs:38-41`）；`VBAR_EL1==0` 时任何同步异常
  直接 halt（`isa/exception.rs:59-64`）——跳零页或 `MSR VBAR_EL1,0; SVC`
  即可结束运行（注释称是为旧裸机测试保留的约定）。
- ✅**ARM JIT 与解释器分歧**：`MSR VBAR_EL1` JIT 存原值 vs 解释器掩
  `& !0x7FF`（`engine/jit/emit/system.rs:119` vs `isa/sysreg.rs:337`）；
  JIT `ERET` 忽略非法 SPSR（`engine/runner.rs:138-141`）而解释器报
  undefined；JIT `DC ZVA` 未检查对齐直接清零（`engine/jit/helpers.rs:365-376`
  vs `isa/execute/memory.rs:428-441`）；JIT LSE atomics 持 `lse_lock`
  （`engine/jit/helpers.rs:320,342`），解释器 AMO/CAS 完全不持锁
  （`cpu/ops.rs:276-367`），JIT hart 与解释 hart 可交错破坏原子性。
- ✅**RISC-V 其他合规缺口**：`MPRV` trap 到 M 不清（`isa/csr.rs:735-748`）；
  Sv39 不校验非规范 VA 高位（`isa/mmu.rs:120-126`，bits 63:39 别名）；
  保留 SYSTEM 编码（`MRET` 带 rs1、FENCE/CBO 保留位）被接受
  （`foundation/rhetsim-riscv-isa/src/lib.rs:482-534`）；bitmanip 不按
  profile/`misa.B` 门控（`isa/execute.rs:218-232`）；snapshot 丢
  `misa/mcounteren/scounteren`（`isa/csr.rs:797-934`，`cpu/snapshot.rs:204`）；
  `c908v` 仍把 `V` 放进 declared/implemented 和 `dts_isa`
  （`isa/profile.rs:304-314`）。
- 🔍**MTTCG 其他**：远程 FENCE.I 每 1024 条指令才 poll（`cpu/riscv/engine/runner.rs:413-421`）；
  ARM DMB/DSB、XThead `th.sync` 不产生宿主内存屏障。
- 🔍**其他 CPU**：ARM FP `fp_fma` 两次舍入不是真 FMA、FPSR 不置位、
  FPCR 舍入忽略、EL1 FP 未按 `CPACR_EL1.FPEN` 门控、EL0 `CTR_EL0/DCZID_EL0`
  trap；U74/IMA 仍暴露 Sstc/HPM（上一轮遗留）；x86 KVM CPUID 原样透传
  宿主表（observed/非 replay 可接受，但 guest 可见特性随宿主变化）。

### 3.3 Major：设备 / PCI / IOMMU 隔离

- ✅**virtio-iommu MAP 忽略权限 flags**：
  `components/virtio/rhetsim-virtio/src/iommu.rs:88-115` 永远
  `IommuPerms::rw()`（不读 offset 32 的 flags），只读映射仍可写；
  `reset()` 调 `program.clear()`（`:217-219`）清掉所有设备域。
- ✅**DPU 内层 virtio IOMMU 路径**：
  `components/accel/rhetsim-dpu-sapphire/src/endpoint.rs:274-298` 仅在 guest
  协商 `ACCESS_PLATFORM` 时翻译（不协商即直通，违背平台 IOMMU 强制翻译的
  隔离意图）；且所有描述符固定 `IommuAccess::Read`，device-write 缓冲也按
  读权限映射。
- ✅**KVM virtio INTx 走 guest 可写 Interrupt Line 寄存器**：
  `components/virtio/rhetsim-virtio/src/lib.rs:63-75` 把 GSI 写入 config
  `0x3c`；`pci.rs:448-470` 触发时读回该寄存器；`foundation/rhetsim-pci/src/config.rs`
  允许 guest 写 `0x3c`（`is_writable`: `0x3c | 0x40..=0xbf`）——guest 可改
  GSI 拉起/清除其他设备中断。
- ✅**PCI 隔离残留**：VF config/MMIO 不检查 slot present/power
  （`foundation/rhetsim-pci/src/host.rs:477-488,512-523`，`ecam_read` 从缺失
  slot 落到 VF `:293-297`）；COMMAND.MEMORY_ENABLE 被忽略，BAR 始终路由
  （`host.rs:470,505`）；root-port secondary bus guest 可写却作为宿主路由键
  （`slot.rs:380-393`）。
- ✅**内存目标偏移仍用 `off + nbytes` 裸加（上轮 M3 遗留）**：
  `components/memory/rhetsim-mem-dram/src/lib.rs:191-205`，sram/gddr 同构；
  `DramTransaction::offset_of` 只查 `addr < base`（`:297-303`）；直接
  `MemTarget` 调用大地址可在 debug panic / release 越界切片。
- 🔍**通用 PciHost + virtio-iommu 的 stream 绑定**：generic virtio realize
  只用 `DmaPortGuestMem::new(..., "{id}.dma")`（`components/virtio/rhetsim-virtio/src/pci.rs:853-872`），
  未把 VIOT endpoint id 绑到 port；guest `ATTACH` 的 stream 与实际翻译
  stream 可能不一致（KVM 路径有 `set_stream`，generic 没有）。无端到端测试。
- 🔍**磁盘/其他**：COW overlay 仍只按虚拟大小识别 base
  （`components/storage/rhetsim-disk-image/src/qcow2.rs:413-427`）；raw 镜像
  以 qcow2 魔数开头会被误判（`disk-image/src/lib.rs:160-165`）；virtio-net RX
  先弹帧再检查缓冲容量，容量不足直接丢帧（`components/net/rhetsim-virtio-net/src/lib.rs:519-534`）；
  virtio-blk 不支持类型返回 IOERR 而非 UNSUPP；MSI-X pending 只在 mask
  边沿重放、PBA guest 可 W1C；SDHCI PIO 宽度/错误处理旧问题仍在；console
  RX 每次 notify 可触发 1 MiB 分配；`MemChecker::record` 违规列表无界。

### 3.4 Major：控制面 / 证据 / CLI（多项"已收口"的生产路径回归）

- ✅**热插拔在 session 模式被双步进且丢事件**：
  `entry/rhetsim-cli/src/boot/platform/hooks.rs:420-466,812` 在
  `after_quantum` 调 `built.hotplug_step()`，`simulator/rhetsim-control/src/session.rs:609-615,746`
  又在 `Session::tick` 调 `runtime.hotplug_step()`；hooks 路径的 completion
  只打日志，不进 SessionEvent/timeline/`slots.history`。
- ✅**优雅关机生产路径不可达**：`PlatformHooks::request_guest_poweroff`
  默认 `Ok(false)`（`simulator/rhetsim-control/src/execute.rs:218-220`），
  唯一生产 impl（`hooks.rs:791-849`）没覆写；monitor/QMP `shutdown` 实际
  总是 `unsupported → force`（`session.rs:867-915`）。
- ✅**带 IP 的 session evidence 无法 replay**：原始运行用
  `Session::with_builtins_and_ip`（`entry/rhetsim-cli/src/monitor/runner.rs:102`）
  并记录 `ips`，replay 用 `Session::with_builtins()`（`entry/rhetsim-cli/src/replay.rs:488`），
  记录过的 `ip list/load/unload` 必然报 "IP library is not attached"
  （`simulator/rhetsim-control/src/ip_commands.rs:8-10`）；batch evidence 也
  不记录启动 IP。
- ✅**批处理 evidence 复用旧 run-dir 产物**：`RunDir::ensure` 不清空
  （`simulator/rhetsim-control/src/run_dir.rs:92-95`），`collect_artifacts`
  把目录里既有 `timeline.jsonl/metrics.json/checker.json` 收进 canonical
  清单与 digest（`:169-215`）；重跑同一 `--run-dir` 混入陈旧文件，replay
  对不上。
- ✅**批处理 free-running boot 的 `--run-time` 被静默忽略**：
  `entry/rhetsim-cli/src/run_document.rs:412-439` 对 batch 设
  `free_running_max_steps=None`；`simulator/rhetsim-control/src/execute/run.rs:160-177`
  只在存在 deterministic unit 时检查 `run_time_ns`——`--batch --run-time 1000`
  实际跑满 1 亿步。
- ✅**slot 模板 fail-open**：validator 只拒绝 executable 与 non-unit
  （`simulator/rhetsim-manifest/src/pipeline/validator.rs:350-376`），不检查
  `SlotEndpoint`；非 endpoint 类（如 `rhetsim-io-uart`）插入后
  `attach_child/power_child` 静默 no-op（`simulator/rhetsim-hotplug/src/hooks.rs:32-118`），
  状态显示 present 却无 PCI function。
- ✅**热插拔子设备拿到空环境**：每次 `hotplug_step` 新建
  `IrqRouter::new()`/`UnitRegistry::new()`（`simulator/rhetsim-control/src/execute.rs:137-154`）；
  guest slot 请求丢弃 `submit_guest` 错误（`:167`）。
- ✅**无 SIGINT/SIGTERM 处理**：交互会话 Ctrl-C 直接杀进程，
  `preparation.finish`/dump/evidence 全丢。✅**QMP `system_reset` 仍是假实现**
  （`entry/rhetsim-cli/src/monitor/qmp.rs:122-125`，测试固化该行为
  `tests/cli/qmp.rs:210-216`）；`system_powerdown` 直接映射 `shutdown`。
- 🔍**小项**：`--seed abc` 解析失败静默变 0（`entry/rhetsim-cli/src/cli/args.rs:170-174`）；
  批处理 evidence `steps` 硬编码 0、记不到 IP/slot 历史；`replay_batch_run`
  硬编码 `max_reboots: 0`（`run_document.rs:691-699`）；observed artifacts
  被删不报（`replay.rs:255-266,594-622`）；manifest digest 只哈希展开配置，
  不含 kernel/initrd/磁盘内容（`monitor/metadata.rs:83-88`）；`ip.toml` 缺
  `deny_unknown_fields`；monitor accept/reader 线程未 join；插件 class 表
  stride 只做下界检查（`foundation/rhetsim-plugin-host/src/loader.rs:190-200`，
  畸形插件可越界读，插件为受信代码，定 Minor）。

### 3.5 Major：时间模型与 MTTCG

- ✅**`MttcgMode::Fast` 现在只是标签**：`MttcgConfig::effective_mode` 在
  x86_64+JIT 默认返回 Fast（`simulator/rhetsim-runtime/src/mttcg.rs:24-28,71-76`），
  `entry/rhetsim-cli/src/boot/platform/attach/root.rs:365-395` 打印
  "MTTCG fast mode: raw DRAM at …" 并把 direct memory 设给 CPU；但
  `enable_mttcg` 一进入就清空 `dram_host_ptr`
  （`components/cpu/rhetsim-cpu-riscv/src/cpu/state.rs:241-265`），dram 注释也
  写明 "Raw MTTCG accesses are disabled"
  （`components/memory/rhetsim-mem-dram/src/lib.rs:135-149`）。结果
  `mode=fast` 与 safe 行为相同，日志/证据却宣称原始 DRAM 路径；boot-matrix
  仍在跑 `--mttcg-mode fast` 门禁，scheduler 仍记 `mode=fast`
  （`simulator/rhetsim-runtime/src/scheduler/run.rs:62-74`）。
- ✅**`ExecutionBackend::exec(budget_ns)` 契约与实现不符**：trait 文档说
  "预算纳秒、返回实际消耗纳秒"（`foundation/rhetsim-core/src/backend/execution.rs:7-10`），
  RISC-V/ARM 实际按指令数循环并返回指令数
  （`components/cpu/rhetsim-cpu-riscv/src/engine/runner.rs:408-440`、
  `components/cpu/rhetsim-cpu-arm/src/cpu/unit.rs:250-253`），scheduler 又把
  返回值当 ns 累加（`scheduler/run.rs:156-162`）——即"1 instruction = 1 ns"
  伪时间。设计文档 CPU-QUANTUM-Q1 默认了它，但 trait/API 层仍误导。
- ✅**`backend_name` 恒报 `rv64imac-interp` / `aarch64-interp`**，即使开 JIT、
  或跑 c908v（`riscv/engine/runner.rs:536-537`、`arm/cpu/unit.rs:367-368`）。
- 🔍**时间权威碎片化**：scheduler 固定按 `quantum_ns` 推进 `SimClock`
  （`scheduler/run.rs:162`），free-running 用 timer mtime
  （`simulator/rhetsim-control/src/free_running.rs:810`），hooks 的
  `exit_time` 用 CLINT ticks；realizer 给声明 per-domain clock 的组件新建
  `Clock::manual()` 但从不推进（`simulator/rhetsim-realizer/src/realizer/domain.rs:185-188`），
  热插拔子域同样拿到不推进的 manual clock（`simulator/rhetsim-control/src/execute/hotplug.rs:206-209`）。

### 3.6 Major：中断 / FDT / ACPI

- 🔍**GICv3**：group/security 门控未建模（GICR 存 `IGROUPR0` 但
  `highest_pending` 不读，GICD 无 `IGROUPR`；SGI/PPI 不看 GICD_CTLR，
  `components/intc/rhetsim-intc-gicv3/src/gicv3.rs:157-163,229-232`）；
  `acknowledge` 选择与清 pending/置 active 分两段锁，双 hart 并发读
  `ICC_IAR1` 可得同一广播 SPI（`gicv3.rs:167-194`）；`GICD_TYPER` 硬编码
  IDbits=6（`gicd.rs:269-273`）而 ITLinesNumber 会缩放到 1020 INTIDs；EOI
  不校验归属且 U128 priority 移位可 panic；`eoi` 未处理 EOIR/MOO 语义。
- ✅**DT 中断描述不一致**：GIC 声明 `#interrupt-cells=3`
  （`components/intc/rhetsim-intc-gicv3/src/system_desc.rs:75`），但 UART 默认
  `irq_cells=1`，virtio-mmio net/blk 与 boundary-channel 恒发 1 cell
  （`components/io/rhetsim-io-uart/src/system_desc.rs:55-62,97-109`、
  `components/net/rhetsim-virtio-net/src/system_desc.rs:63-70` 等）——ARM
  manifest 会生成错误 `interrupts` 属性。
- ✅**ARM active-child 把 GICv3 误判成 CLINT**：`is_plic` 要求
  `!TimerSource`（`simulator/rhetsim-manifest/src/plans/boot_plan.rs:385-390`），
  GICv3 同时声明 `TimerSource`（`components/intc/rhetsim-intc-gicv3/src/lib.rs:25-31`），
  于是计入 `clint` 而非 `plic`，合法 ARM active-child 清单必被
  `(dram,clint,plic,uart)==(1,1,1,1)` 拒绝（`boot_plan.rs:681-702`）。
- ✅**GICv3/CLINT 缺 typed config，fail-open**：工厂从原始 JSON
  `and_then(as_u64).unwrap_or(default)`
  （`gicv3/src/lib.rs:33-54`、`clint/src/lib.rs:707-726`），默认
  `validate_config` 返回 Ok——字段拼错/类型错静默落默认值。
- ✅**FDT 往返非无损**：`Fdt` 只有 `root`
  （`foundation/rhetsim-fdt/src/lib.rs:35-38`），解析忽略
  memreserve/boot_cpuid_phys 头字段（`foundation/rhetsim-fdt/src/parse.rs:36-43`），
  序列化固定空 rsvmap/0（`foundation/rhetsim-fdt/src/serialize.rs:40-64`）——
  补 `/chosen` 时会静默丢掉外源 DTB 的内存保留区。
- 🔍**x86 ACPI 仍与可配置 PciHost 脱节**：DSDT 静态 AML 硬编码 `_PRT` GSI
  16-22 和 `_CRS` 窗口（`components/cpu/rhetsim-cpu-x86/src/acpi.rs:132-173`），
  MCFG 硬编码 ECAM（`:122-129`），不接收 PciHost 配置；默认
  `PciHostConfig` 的 MMIO 窗口与 AML 不一致
  （`components/bus/rhetsim-bus-pci/src/class.rs:17-25,67-70`）。KVM 的
  MMIO exit 直接进 PciHost 掩盖了这一点。
- 🔍**其他**：FDT parser `from_utf8_lossy` 长度推进（上轮遗留）；DtbWriter
  只认 `CellRefs` 声明的 phandle；CLINT `MAX_HARTS=4095` 但 SSIP 窗口
  仅 1024 hart；`build_unit_views` 只取每 unit 第一条 IRQ（多线设备 DT 丢线）；
  GIC describer 忽略 `ctx.harts()`；GICv3 集成测试把 SPI32 `IROUTER` 写到
  INTID0 地址（`tests/components/intc-gicv3/integ_test.rs:160-167`），断言能过
  只因默认 affinity 为 0。

### 3.7 Major：加速器 / 模型一致性

- ✅**KPU perf PDP 少乘通道数**：`analyze.rs:1233-1253` 循环
  `oh/ow/kh/kw` 外层缺 `for oc in 0..c`，功能模型
  `components/accel/rhetsim-kpu-k230/src/interpreter/pdp.rs:139-253` 有——
  2 通道 4×4 tile 的 `pdp_elements` 记 4 而非 8，所有基于 `KpuTiming`
  的时长/报告偏差。
- ✅**`TimingKind` 仍硬编码 `Loose`**：KPU/AI2D provider 不管
  Analytical/Approximate 都传 `TimingKind::Loose`
  （`components/accel/rhetsim-kpu-k230-perf/src/provider.rs:27-34`、
  `components/accel/rhetsim-ai2d-k230-perf/src/provider.rs:28-35`），与注册的
  fidelity 元数据不一致。
- 🔍**AI2D perf 与功能模型失败语义分歧**：perf `prepare/measure` 从不访问
  总线，功能模型在源/目 DMA 错时置 `failed_jobs/intr_num=2`
  （`components/accel/rhetsim-k230-ai2d/src/lib.rs:381-404`）。
- ✅**NPU `dma_port` fail-open**：声明了 `dma_port` 但 `ctx.dma_ports` 缺失
  时回退本地 bus `DmaClient::from_ctx(ctx, 0)`
  （`components/accel/rhetsim-npu-selfdef/src/device.rs:377-389`），边界/IOMMU
  被静默绕过。
- 🔍**media/misc/io 类仍是 raw JSON + 无 ModelDesc/metrics**：
  `io-k230-media`、`misc-k230`、`sifive-test`、`io-mailbox`、`io-rng`、
  `io-i2c-dw` 等拼错 `base` 静默回退默认；ISP 文档称读回上次写入但实现返回 0
  （`components/io/rhetsim-io-k230-media/src/isp.rs:4-5` vs `:143-155`）；
  UART THRE 中断不清、I2C disabled 仍执行 DATA_CMD、GPGPU 未知 accel opcode
  成功、timer template reset 丢 PERIOD 等小 bug；`rhetsim-dbg` 仍是 stub。

### 3.8 验证体系与文档诚实性

- ✅**skip-as-pass 是最大盲区**：`tests/components/cpu-riscv/isa_compliance.rs:161-178`、
  `tests/components/cpu-riscv/spike_difftest.rs:945-980` 在
  `RHETSIM_ISA_TESTS`/`RHETSIM_SPIKE` 未设时直接 `return`（测试算通过）；
  `tests/support/mod.rs:146-157` 的 `skip` 只打印/可选写报告；
  `rhetsim/.github/workflows/ci.yml:68` 跑裸 `cargo test --workspace`，从不
  设这些环境变量，也不设 `RHETSIM_REQUIRE_KVM/ARM64`。全 workspace 实测
  **0 条 `RHETSIM_SKIP`**（即 20 个 skip 点、38 个 KVM 点全部静默跳过）。
  dev-platform 侧有缓解：`boot-matrix.yml` 在 `env/**`（含 pin）变更时
  会跑 `./run.sh test isa` 与 `./run.sh test difftest`；`mttcg.yml` 只上传
  skip-report 不断言。但 **rhetsim 仓自己的 PR CI 仍可在 CPU 规范级测试
  全挂的情况下全绿**。
- ✅**CPU profile 的 declared==implemented 恒等**：
  `components/cpu/rhetsim-cpu-riscv/src/isa/profile.rs:225-226,292-293,313-314`
  （U74 等价）使 `missing()` 永远为空，"未实现扩展阻断启动"对内置 profile
  是自证；`c908v` 仍把 `V` 放进 declared/implemented 与 `dts_isa`。
- ✅**门禁盲点**：`scripts/check-component-deps.sh:171-172` 的 `is_model()`
  只认 `rhetsim-perf-` 前缀，真实 perf crate 叫 `rhetsim-kpu-k230-perf` /
  `rhetsim-ai2d-k230-perf`，全被归类为 class，model-role 限制失效；
  `scripts/check-arch-contracts.py:26-31` ARCH-001 的 kind 正则没覆盖
  `rhetsim-virtio-*`、`rhetsim-kpu-k230`、`rhetsim-npu-selfdef`、
  `rhetsim-dpu-sapphire`、`rhetsim-gpgpu-hetero`、`rhetsim-k230-ai2d`
  等新前缀（当前 0 处违规，但棘轮没覆盖）；`entry/rhetsim-builtin`、`tools/`、
  fixtures 不在层规则内。
- ✅**文档漂移仍存在**：`docs/design/cpu.md:19,278,365` 仍写"RISC-V 同时支持
  TCG 和 KVM / RISC-V KVM adapter"——代码里零 KVM 引用（上轮已点，未修）；
  README 宣称 Rust 1.78+ 但源码用了 13 处 `Option::is_none_or`（1.82）；
  `evidence.md` 称 a6 evidence/replay/coverage 门禁进 CI、README 称
  `cargo deny` 在 CI，实际 workflow 里都没有；`docs/architecture/layering.md:39-40`
  称生产 crate 无测试模块，但多个 crate 有 `tests/` 与 inline tests；
  `foundation/rhetsim-core/src/capability.rs` 仍有 25 个专用 `Option` 字段
  （1345 行），UNIT-CAP 把复杂度从 `Unit` 搬进了 `CapabilityTable`。
- ✅**测试薄弱点**：KPU replay 测试只覆盖 scalar/ADDI/END 和一条 L2_LOAD
  （`tests/unit/rhetsim-kpu-k230-perf/analyze/tests.rs:27-142`）——这正是
  PDP 通道 bug 与无界循环没被发现的原因；perf conformance 只比 invariant
  计数（KPU work 计数非 invariant）；`jit_difftest` 只比 JIT vs 解释器终态
  （共用解码器，规范 bug 检不出）；QMP 测试固化假 reset；控制面测试几乎
  不覆盖 §3.4 的生产路径（IP replay、run-dir 复用、batch run-time、slot
  模板非 endpoint、SIGINT）；无 test 覆盖 virtio-net/blk/console/rng、
  PCI/disk 大范围 fuzz、generic PciHost+IOMMU、MIDELEG/MPP/MPRV/LR-SC、
  ARM WFI/JIT 分歧、remote FENCE.I、snapshot 丢 CSR。
- ✅**Conformance 偏元数据/生命周期 smoke**：组件 conformance 自动检查
  metadata/models/config/realize/reset/unrealize/fidelity/multi_instance，
  cpu-arm/cpu-riscv 0 个 `.case()`，PLIC/io-dma/io-uart 1–2 个；行为正确性
  主要靠各组件单测（PLIC 24、GIC 19 质量不错）。

### 3.9 Minor 汇总（择要）

- `foundation/rhetsim-core/src/slot.rs:4` 的 `is_false` 在默认 feature 下
  dead_code 告警（`serde` 关闭时）；`cargo test` 可见 1 条 warning。
- `rhetsim-core` 的 `DirectMemory` 仍有 `unsafe impl Send/Sync`（当前仅在
  单线程 fast-TLB 使用、MTTCG 清空；约定靠注释维持）。
- RISC-V `thexp`/CBO 无翻译/PMP 校验；`gcc` `amo` 错误码映射只 5/7（未区分
  对齐/访问错误）；`mret` 对 `MPP=2` 未做 WARL 修正。
- PLIC 读写忽略 `MemAccessSize`（8 字节读只返回 word 0）；`PlicSink::lower`
  会清 unowned pending，可能抹掉同源 edge 锁存脉冲。
- ARM `load_binary` 忽略总线写错；ARM JIT `EXIT_FAULT` 整 block 丢
  `insn_count`；x86 KVM `GuestMemory` 用 `copy_nonoverlapping` 跨线程访问
  （SUSPECTED 数据竞争）；全局 SIGUSR1 handler 可能干扰嵌入方。
- `templates/timer` reset 把 PERIOD 重置为 `0x3e8` 而非配置值。

## 4. 真实优点（"不黑"）

- **分层与门禁是真落地**：依赖方向有带自测的机器门禁，组件只依赖契约
  crate，CPU 与具体中断控制器解耦；`check_5a_invariants` 覆盖注册 exactly-once
  与锁 poisoning 策略（扫描 510 个生产文件）。
- **PLIC 实现质量高**：原子单锁 claim、3 位 priority/threshold、gateway
  level/edge、K230 怪癖显式配置隔离，边界测试扎实；GICv3 单测覆盖真实语义。
- **MemBus 授权模型干净**：权限检查与 checker 模式解耦、checked 算术、
  分配前校验；DMA 集中在 boundary port 的翻译/安全/QoS 设计合理。
- **证据与插件边界用心**：canonical JSON/SHA-256/observed 分离不是摆设；
  插件 C ABI 有真实对抗测试（伪造指针/尺寸/panic/SemVer）。
- **模型有真计算**：KPU GNNE 解释器、AI2D 双线性、NPU GEMM/softmax、
  GPGPU SIMT 都是真执行；perf 模型接真实 TimingCoordinator，guest 能感受到
  建模延迟。
- **测试体量与态度**：1,877 个通过测试、大量对抗 fuzz、0
  `todo!/unimplemented!`；文档对"未标定/合成帧/声明-only"基本坦诚。

## 5. 建议优先级

1. **再收一轮 guest 输入硬化**：DPU blk、KPU replay（维度/op 上限 + 与功能
   模型同一套 reject 规则）、AI2D pending 深度、virtio-net user 队列/非阻塞
   socket、DMA 引擎分片或长度上限——改动小、收益高。
2. **CPU 合规第二遍**：`mideleg`/`MPP`/`MPRV`/LR-SC/AMO 对齐、ARM
   WFI/零字 halt/JIT 分歧、bitmanip/profile 门控、snapshot 字段；扩充 Spike
   difftest 覆盖面并接入必须失败的门禁。
3. **修控制面"已完成项"的生产路径回归**：去重 hotplug step、实现
   `request_guest_poweroff`、统一 replay/monitor 的 IP session、run-dir
   清理/覆盖、`--run-time` 作用于 free-running batch、slot 模板校验
   `SlotEndpoint`、SIGINT、QMP reset。
4. **消灭 skip-as-pass**：CI 设置 `RHETSIM_SKIP_REPORT` 并断言允许的 skip
   集合；补 JIT/spec 级回归；用 Miri/ASan 检查 JIT 回调的别名/UB 风险；
   补齐控制面生产路径测试与 KPU conv/PDP/MFU replay 测试。
5. **文档/门禁对齐**：删除或实现 RISC-V KVM 宣称、修 MSRV、把文档声称的
   CI 门禁真正接上、修 `is_model`/ARCH-001 前缀盲区、修正 GICv3 IROUTER
   测试地址；之后再动 HOTPLUG-H2 与平台铺面。

## 6. 说明

- 本次评审为源码级评审（read-only）加 workspace 测试/门禁实测；未执行
  需要外部资产的启动类验证（Linux/OpenSBI/ARM64/x86 KVM boot、Spike
  difftest、riscv-tests）。相关测试在当前环境下会静默 skip（见 §3.8）。
- 评审过程中未修改 `repos/rhetsim` 工作区（`git status` 干净；`target/` 为
  ignored 构建产物）。
- 多条问题的行号基于 `a9536b15`；后续修复后行号可能漂移，以代码语义为准。
