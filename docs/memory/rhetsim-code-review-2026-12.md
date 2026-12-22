---
name: rhetsim-code-review-2026-12
description: 2026-12-17 rhetsim 全仓代码评审（pin a9d1f09）— 7 critical / 55 major；分层纪律已收敛，DMA 安全、MTTCG 并发、virtio MSI-X/IOMMU 绑定、hotplug/IP 契约、boot 回归为高发区
metadata:
  type: project
---

# RhetSim 模拟器全仓代码评审（2026-12-17）

> **评审对象**：`rhetsim` @ `a9d1f09`（dev-platform 当前 pin）。
> **范围**：foundation / simulator / components / entry 全仓（70 crates，
> ~13.8 万行 Rust，315 文件）+ 自上次评审（`265e21a`，2026-12-16）以来的
> 21 个 commit（+16.3k / −13.5k）。
> **方法**：只读静态评审。全仓纪律扫描 + 变更区 commit 评审由主评审执行；
> 5 个并行 deep-dive 分区评审：boot 全链路 / scheduler·MTTCG / DMA·IOMMU /
> hotplug·plugin·IP / 组件层·builtin。未运行测试；全部 critical 与关键 major
> 均经源码抽查验证（标注"已复核"）。
> **与 [[architecture-plan-review]]（2026-12-16 规划评审）的关系**：该评审看
> 规划，本评审看实现；对照见 §2。

## 摘要

- 发现总数约 106 条（分区去重后）：**critical 7、major 55、minor/nit 44**。
- 相对 12-16：**分层纪律显著改善**——唯一认账的运行时违规
  （control→bus-pci）已消除，组件依赖收敛完成（35/37 走 Component façade、
  class crate 运行时依赖 rhetsim-core 归零，migrated 清单文件被自动发现式
  gate 取代）。但 step 5–7 的新代码（DMA/IOMMU、boot 大统一、free-running
  scope）引入了大量 correctness 级问题。
- 高危主题：IOMMU/DMA 隔离与权限语义、MTTCG 预算/时钟/失效语义、virtio
  MSI-X 与 IOMMU 绑定、hotplug/IP 契约与实现脱节、boot 三处高危回归。
- 全仓 `todo!/unimplemented!` 为 0；unsafe 集中在 plugin FFI / host 网络
  ioctl / CPU JIT 三个合理区域；argv 解析纪律保持。

---

## 1. 全仓纪律扫描（主评审）

### 1.1 分层与依赖方向 ✅ 基本干净

- 按 `layering.md` §2 规则的全 workspace 运行时依赖扫描：**零违规**。
  组件→foundation 依赖全部落在 allowlist（component façade + tcg/cpu-profile/
  fdt/riscv-isa/arm-intc-api + pci/virtio-api 契约 + `*-model-api` +
  disk-image 支持库）；`check-component-deps.sh` 已自动发现全部 class/model
  crate（旧 migrated 清单文件已删除）。
- 两点存疑（非违规，需文档确认）：
  - `rhetsim-disk-image`（共享支持库，非 IP class crate）运行时依赖
    `rhetsim-core`——gate 未覆盖它，layering 也未明文豁免；建议文档写明。
  - simulator 内部实际依赖边比 §4.9 图多两条：`manifest→hotplug`（SlotSpec
    类型）、`realizer→dtb`（DtbBuilder）。无环、方向合理，是文档图不完整。

### 1.2 链接纪律 ⚠️ 12-16 缺口仍在

- 33/37 组件被 builtin/cli 运行时链接；未链接的 4 个中，2 个 model-api 是
  传递链接（正常），**`rhetsim-cache` 与 `rhetsim-io-dma` 仍无任何 entry
  链接，且无机械检查能发现**（新 gate 只管依赖不管链接）。组件层评审确认
  这两个 crate 甚至没有 `register_component!`——不可发现、不可链接。

### 1.3 unsafe / panic 路径

- unsafe 全仓 242 行，集中于：plugin-host（57）/ virtio-net host 网络 FFI
  （42，均为 tap/slirp ioctl，合理）/ plugin + plugin-abi（62）/ CPU JIT
  （riscv 29 + arm 13 + x86 12）。
- `unwrap/expect` 约 2000 处（control 270、cpu-riscv 243、realizer 176、
  cli 136、core 132 为前五）。多数属"构造即不失败"，但 deep-dive 确认了
  多处 guest 可控输入的 panic 路径（见 §4.3），值得专项清理。

### 1.4 控制流不变量 ✅ 成立

- 生产代码无 machine 名字分支：quick.rs 的 `"x86-kvm"` 全在 `#[test]` 内；
  `X86QuickProvider` 是独立 provider 实现（符合 provider 分类设计）。
- argv 解析只在 cli 入口、completion 与两个开发者工具（kpu-vm-run /
  kpu-disasm）。
- 轻微漂移：`X86QuickProvider` 在 `build_manifest` 里读 payload 文件嗅探
  bzImage——12-16 确认的"Provider 是纯数据产出"不再严格成立（只读、轻量，
  但纯度边界应成文）。

### 1.5 双注册表 ✅ 按设计收敛

- core `UnitRegistry` 仍是基板，component 的 `ScopedUnitRegistry` 包着它，
  `execute.rs` 同时 import 两者——与 12-16 判断一致：这是设计（core 承载
  Unit/MemBus/IRQ 契约），不是中间态混乱。组件运行时依赖 core 已归零。

---

## 2. 与 12-16 规划评审的对照

| 12-16 项 | 状态 |
|---|---|
| control→bus-pci（唯一认账违规） | ✅ **已修复**：control 改用 foundation `rhetsim-pci` |
| 组件依赖收敛 / migrated 清单判据 | ✅ **完成**：gate 自动化，migrated 文件删除 |
| 文档随代码更新 | ✅ 变更区 9 个文档同步（memory-dma-iommu、control-flow、quick-mode 等） |
| cache/io-dma 未链接 + 无机械检查 | ❌ **仍在**（§1.2） |
| em1.rs per-machine adapter | ⚠️ **仍在**（433 行），但模块文档完整、marker 门控 + 克隆折叠，纪律明显改善 |
| layering §6 与 control-flow §5 的 entry 厚度表述张力 | ⚠️ **仍在**：cli 直接依赖 manifest/realizer/runtime/dtb 与 24+ 组件 |
| cli→cpu-mock 测试夹具进产品依赖 | ⚠️ **仍在**（catalog.rs 注册 mock CPU） |
| A 组契约缺口（fidelity 证据义务/交叉校验/QoS） | ❌ 未动（规划层面，非本次代码评审范围） |

**新引入的源码级矛盾**（12-16 时不存在）：hotplug/plugin/IP 与 DMA/IOMMU
两区各有 10+ 条契约与实现脱节（§4.4、§4.2），step 5–7 的代码先于契约验证
落地。

---

## 3. Critical 发现（7 条，全部已复核）

### C1 composite 二次展开：含 composite 的启动文档必然失败
`entry/rhetsim-cli/src/boot/platform.rs:171` → `boot_plan` →
`simulator/rhetsim-realizer/src/realizer.rs:689`。`expand_document` 已执行
`expand_composites`，realizer 对 `Expanded` 输入再展开一次；展开器对重复
child domain id 是硬错误（`manifest/src/realize/composite.rs:66`），且
`tests/manifest/composite.rs:180` 明确断言二次展开报错。任何含
accel-dpu / composite-npu 且走 boot 服务的启动文档（如带 DPU 的 RISC-V
固件启动）在 `boot_plan` 预检阶段就失败；x86 route=platform 恰好绕过。
**两个 agent 独立发现并交叉确认。** 修复方向：realizer 接受已展开输入
（或提供幂等/跳过标志）。

### C2 boot+slot 双 PCI host：ECAM 重叠 + slot IRQ 接错 host
`entry/rhetsim-cli/src/lib.rs:1547-1574` 对 boot 文档注入 `pci0`
（0x3000_0000..0x8000_0000 静态窗口）；`simulator/rhetsim-control/src/
execute.rs:383-447` 又新建第二个 `PciHost::with_ecam_base(0x3000_0000)`
并 `map_dynamic` ECAM——与静态映射重叠，`MemBus::map_dynamic` 报错，构建
失败。即便解决冲突，`attach_boot` 只对 `pci0` unit 的 host 接
IRQ sink/root-port handler，slot 控制器实际用的是 `built.hotplug_host`，
root-port INTB 与 endpoint INTx 永远接不到 PLIC。
修复方向：boot+slot 共存时复用同一 PciHost（slot host 应由 `pci0` unit
的 host 兼任），IRQ sink 挂到控制器实际使用的 host。

### C3 root DTB memory 节点被无条件改写：K230 参考图被破坏
`simulator/rhetsim-realizer/src/boot_prepare.rs:170-179` 现在始终传
`Some(dram_size)` 给 `patch_boot_dtb`（重构前只有 CLI `-m` override 才
patch）。K230 DTB 的 `memory@8200000` 是 0x0820_0000/0x07E0_0000
（126MiB，刻意止于 0x1000_0000 避开大核/MMZ），board DRAM 512MiB——
patch 后宣告 512MiB RAM 到 0x2820_0000，越过真实 DRAM 末尾且覆盖大核
区域；Linux 分配 0x2000_0000 以上物理页即走未映射总线。另：DTB 无
memory 节点时静默跳过（旧代码报错）。
修复方向：仅在有显式 memory override 时 patch；patch 前校验
base+size ≤ domain DRAM 范围。

### C4 virtio-pci 通用 PCI host 分支：NullMsiSender + IOMMU 绕过
`components/virtio/rhetsim-virtio/src/pci.rs:781-808`。`rhetsim-bus-pci`
的 `PciHostUnit::shared_handle()` 返回 `Mutex<PciHost>`，无法 downcast 为
`VirtioPciHostHandle`，因此 `--pci-virtio-blk/net` 或 `host="pci0"` 的
virtio-blk/net-pci 全走此分支：MSI-X 接 `NullMsiSender`（完成中断全丢，
guest 启用 MSI-X 即失效）、`DmaPortGuestMem::from_mem_bus` 绕开
`self.iommu`/`dma_port` 绑定、`NullKicker` 使 host RX 只能轮询。
修复方向：通用 PciHost 下实现真实 MSI sink 与 DmaPort/IOMMU 绑定，或对
不支持 IOMMU 绑定的 host 明确拒绝（而非静默降级）。

### C5 `AccessPlatformBackend` 不转发 rx_queue：vnet + virtio-iommu 时 host RX 失效
`foundation/rhetsim-virtio-api/src/iommu.rs:35-72`。x86 KVM `attach_backend`
在配置 IOMMU 时对所有设备套 `AccessPlatformBackend`（`kvm.rs:1052`），该
wrapper 未转发 `rx_queue()`/`handles_queue()`（默认 `None`），`VirtioPci::
poll_rx` 依赖 `backend.rx_queue()`——host 收到的帧永不驱动 RX 队列。
修复方向：转发两个队列接口（或让 poll_rx 走 inner backend）。

### C6 MemBus 范围 DMA 只查起始地址的 SecurityWorld：跨 mapping 越权
`foundation/rhetsim-core/src/bus/mem_bus.rs:298-336`。`read_bytes/write_bytes`
按 mapping 分块，每块只调 `check_access`（不查 `attrs.security`）；
`DmaPort`（`simulator/rhetsim-realizer/src/dma_port.rs:243-255`）也只对起始
PA 调一次 `check_security`。一次 DMA 从 NonSecure mapping 起始并跨越到相邻
Secure/Realm mapping 时，后半段直接读写 Secure 内存。另：`MemBus::read/write`
与 `read_bytes` 本身从不做 security 检查，`from_mem_bus`、virtio-mmio、
K230 media 等直连 MemBus 的路径完全没有 world 校验；DmaPort 的 HostMemory
目标直接 `Ok(())`。**破坏 MEM-SC1 安全契约。**
修复方向：范围访问按 mapping 分块时逐块查 security；直连 MemBus 的 DMA 路径
全部改走 DmaPort；HostMemory 目标补齐 world 检查。

### C7 每个 scheduler quantum 重建 fence_epoch：跨 slice 的 FENCE.I 失效丢失
`simulator/rhetsim-runtime/src/mttcg.rs:445-468`。a83ff41 后
`run_mttcg_boot` 每个 quantum 被调一次，每次新建 `fence_epoch=0` 并
`enable_mttcg` 把各 hart 的 `last_fence_epoch` 重置；若 hart A 在 slice N
执行 FENCE.I、hart B 的失效轮询（每 1024 条一次）落在 slice 边界之后，
slice N+1 新 epoch 使 B 永不失效该地址的旧 TB——**跨 slice 执行陈旧自修改
代码**。修复方向：fence_epoch 提升到 platform 级、跨 quantum 存活。

---

## 4. 分区发现（major 与 minor 摘要）

> 每条为浓缩摘要；完整证据、触发条件见分区 agent 报告（本评审会话）。

### 4.1 boot 全链路（3 critical 见 C1–C3；9 major / 8 minor）

| # | 严重度 | 发现 |
|---|---|---|
| B1 | major | `RiscvCpu::load_binary` 吞掉总线写错误、Flat 模式越界静默截断、ELF BSS（`p_memsz>p_filesz`）未清零——资产落空表现为莫名挂死 |
| B2 | major | active child 断电/复位不清 DRAM/SRAM（`reset_domain` 只遍历 `domain.units`，memory 在 `host_memory`），违反 Domain Off 状态丢失契约；FreeRunning 路径有 `memory.clear()`，确定性路径没有 |
| B3 | major | guest reboot 复用 buffers/shared：console 缓冲、`child_stop_completed`、marker 状态跨重启残留，二次启动可误报 SUCCESS 或提前置 `root_stop` |
| B4 | major | 显式 child DTB 的 `/chosen/initrd` 被无条件覆写为 (0,0)，与 bootargs 的保留语义不一致 |
| B5 | major | Passive child 声明 boot 资产时警告"忽略"但 realizer 仍 `std::fs::read` 该文件，文件不存在直接 boot 失败 |
| B6 | major | hart id 按"所有 EXECUTABLE 单元"编号（GPGPU 等计入），与 MTTCG hart 索引/CLINT/PLIC context 契约错位；`build_domain_scopes` 会把 GPGPU 当 hart 调 `into_mttcg_hart` 报"不支持 MTTCG" |
| B7 | major | RISC-V root 声明 `route="platform"` 时 realizer 仍 `prepare_boot` 报"boot requires a firmware asset"——BootRoute 语义未在 realizer 层生效 |
| B8 | major | root 显式 FreeRunning scope 被 generic 路径与 CLI `attach_boot` 双重消费（`take_cpus` 找不到 CPU 失败）；generic lifecycle 的 boot_ctx 丢 boundary DTB 节点（reboot 后 DTB 无 channel 节点） |
| B9 | major | initrd 校验退化：root 无 DTB 时跳过校验；child 资产只查起始地址不查长度越界；`saturating_add` 吞溢出 |
| — | minor | root 只查 CLINT/PLIC 存在不查容量（默认 num_harts=1/num_contexts=2，多 hart root 未配置时 timer/外部中断静默失效）；DTB timebase 与引擎 10MHz 常量不一致（非 10MHz 外部 DTB 的定时脚本全偏）；`--big-core-firmware` 的 `default_addr - dram_base` 未检查减法（debug panic）；Release/Reset 的 root 语义不完整；`plic_phandle` 只认 `riscv,plic0`（QEMU virt 的 `sifive,plic-1.0.0` 无法 patch）；console 输入线程在 prepare 失败时泄漏；`max_steps=0` 文档说无限实际立即停全局；boot.start 日志 hart 数硬编码 0 |

### 4.2 scheduler / MTTCG（1 critical 见 C7；14 major / 9 minor）

| # | 严重度 | 发现 |
|---|---|---|
| S1 | major | `WakeHub::park` 丢唤醒：predicate 无 wake 代际标志，notify 与 park 竞态窗口内中断丢失（最多延迟 5ms 超时）；`idle_advance` 不把待处理 wake/IRQ 计入 parked 判定，虚拟时钟可能跳过 pending 中断 |
| S2 | major | 组件路径 `RiscvMttcgHart` 每 hart 独立 `AtomicMonitor`（CLI 路径共享一个）——多 hart FreeRunning 域的 LR/SC reservation 契约失效 |
| S3 | major | WFI 无 timer deadline（仅等外部中断，或 deadline 超 horizon）时退化为 NOP 不再 park——guest idle 循环耗尽宿主 CPU |
| S4 | major | `MttcgClock::Div` 用异步采样的 `active_harts` 做除数，整数截断可为 0（小 slice 时 CLINT mtime 完全不前进）；推进量随宿主调度 |
| S5 | major | 指令预算用"累计发出的上限"而非实际退休步数判断（`budget_spent`），paused slice 提前终止整机；`max_steps=0` 反向语义（文档说无限，实际立即停） |
| S6 | major | 预算严重 overshoot 且宿主时间相关：worker 固定跑 slice，主循环 200us 轮询检查 |
| S7 | major | `RunOptions.steps` 全仓无读取点（死字段），free-running 固定 100M；非 session 的 `--run-time` 对 boot/free-running 不生效 |
| S8 | major | `restart_scope` 清 `issued_limit` 不清 hart `insn_count`（累计值导致下次立即空转）；CLI boot root 无 lifecycle，root reset/power cycle 是 no-op |
| S9 | major | root 与所有 child 共享同一个 `root_stop`：machine_stop 后任一 child 电源循环会清掉整机 stop；`machine_stop` 把停用 scope 标 completed |
| S10 | major | 线程 panic / 主循环 unwind 泄漏 worker 线程（`spec.harts` 已被 `take`，unwind 不恢复）；spawn 失败直接 panic |
| S11 | major | `BootDomainOps` power cycle 失败丢 child harts（take 后 `?` 提前返回）；power lifecycle 失败无回滚/Error 状态，违反 PWR-F1 |
| S12 | major | canonical timeline 被 free-running 污染：每个 slice 写 `time_ns=0` 的 `mttcg.start`（monotonic 恒 false）；hart 线程并发写 canonical trace；`boot.poweroff` 与 `scheduler.scope stopped` 时间倒退 |
| S13 | major | evidence 把多 hart/free-running 运行标 `replayable=true`（只查 `--mttcg` flag）——replay digest 对比随机失败 |
| S14 | major | 存在 free-running 时 scheduler 强制关闭 timed/event 模式：SyncBus/timed units 饿死，混合 scope 平台静默丢失 timed 推进 |
| S15 | major | session/monitor 路径从不调 `PlatformHooks::finish`：finisher reset/poweroff、dump、profile finish 全失效；完成后 100% CPU 空转 |
| — | minor | `force_resume` 标志 Woke 路径不清除（下次 park 误判）；`run_until_ready` 零进展空转记账；`attach_timeline` 不传播到已 attach 的 free-running spec；`build_domain_scopes` 忽略 unit 自身 scope binding；`DomainMttcgPlatform` 多 provider 时钟轴不一致；CLINT `tick` Relaxed 与读端 Acquire 不配对；每 quantum 重建 scope+hart 线程 + 5ms 空唤醒 + 200us 轮询（性能）；`MttcgConfig.slice=0` 未校验空转；timeline 锁 poison 静默丢弃记录；`unit_thread.rs`/`vm_exit.rs` 为空桩 |

### 4.3 guest 可编程输入的健壮性（跨区汇总）

- virtio-iommu 状态写：`write_addr + write_len - 4` 无保护减法，`write_len<4`
  时 debug panic / release 写描述符之前的内存（DMA agent + 组件 agent 交叉
  确认）。
- `MemBus::read_bytes` 在查 mapping 前按 guest/DMA 长度 `vec![0u8; len]`
  ——virtio 描述符 len 最大 4GiB，未映射地址也能触发 ~4GiB 分配（OOM）。
- virtio 各后端（rng/console/blk/dpu-blk）按 `desc.len` 分配后才校验；
  virtqueue 的 `desc/head/next` 无 `< queue_size` 校验，地址运算无
  `checked_add`；`queue_size` 写值不校验上限/2 的幂。
- virtio 特性位协商与 status 状态机未强制：`driver_features` 从未与
  `backend.features()` 求交、从未被后端读取，`notify` 在 DRIVER_OK 前置位
  前照常处理队列。
- `rhetsim-io-dma`（未链接组件）`src + off` 无 checked_add 且直连 MemBus
  （initiator 0、无安全/翻译）。

### 4.4 DMA / IOMMU（1 critical 见 C6；12 major / 6 minor / 1 nit）

| # | 严重度 | 发现 |
|---|---|---|
| D1 | major | 重叠 IOVA mapping 的 RO 权限可绕过：`translate_mappings` 用 `find_map`，首个包含但权限不符的 mapping 被跳过，命中后面的重叠 RW mapping——违反注释自述的 first-match |
| D2 | major | `PcieEndpointTranslation::endpoint_memory` 通过共享 DmaPort 重绑 stream：多 function 依次调用互相覆盖 stream；DmaPort 访问过程三次读 `self.stream()`，翻译/安全检查/目标访问可能用不同 stream（TOCTOU） |
| D3 | major | DPU 主功能/DMA 引擎/bridge 配置 IOMMU 后仍走 identity HostMemory，绕过 TranslationDomain 与 DmaPort——设备侧"部分 IOMMU 绑定、主 DMA 绕过" |
| D4 | major | FLR 不失效 DmaPort 运行时 stream：`PcieFunctionRouting` 的 stream 来自 manifest `stream_id`（缺省 0），运行时被 KVM 重绑为 VIOT endpoint id，FLR 复位的是错误 stream；`PcieFunctionBoundary::reset` 不调 routing；`DmaPort::reset()` 无任何调用方 |
| D5 | major | `RealizeCtx` 向每个 unit 暴露平台级 TranslationDomain/DmaPort 全局 lookup（含 attach/map/unmap/clear 写权限），任何组件可清空/重绑其他域的翻译状态——违反 I2 域隔离与 I7 boundary 独占 |
| D6 | major | author `iommu` 糖在非 root 域 ID 限定错配（unit 用 qualified id、端口用域内 local id），realize 直接失败；跨域同名 unit 会串域错绑 |
| D7 | major | `translation_domain` 覆盖配置在 expander 未生效（validator 按覆盖校验、expander 按字面合成），两套 TranslationState，DMA 永远 TranslationFault；无 requester 时不校验 |
| D8 | major | manifest 的 `streams[].domain` 与 `default_domain` 被完全忽略，所有 stream 硬编码绑定 `DomainId(stream.id)`——共享 IOVA 映射与默认域配置静默失效 |
| D9 | major | virtio-iommu MAP 忽略请求 flags（READ/WRITE），恒授 `rw()`；`virt_end_inclusive==u64::MAX` 时 `saturating_add(1)` 漏最后一字节；不校验对齐 |
| D10 | major | checker 未接入 TranslationState/DmaPort：translation/permission/security fault 不进 checker/evidence；`CheckerMode::Fail` 的 `CheckerViolation` 被误分类为 `TargetFault`——违背 memory-dma-iommu.md §8 |
| D11 | major | `Iommu::translate` 要求整个区间落在单个 mapping，相邻连续 mapping 的跨页 DMA 直接 TranslationFault（未实现逐段翻译） |
| D12 | major | DPU `InnerVirtioBlk` 对所有描述符统一 `IommuAccess::Read` 翻译，忽略 `VIRTQ_DESC_F_WRITE` 方向（组件 agent 交叉确认） |
| — | minor | `SecurityBoundary` 的 world 判定与 `MemBus::check_security` 不一致（Realm→Secure、Root→Realm 结果相反）且无调用方；组件侧 DMA world 硬编码 Normal；DmaPort 不感知 domain 电源状态（Off 期间 DMA 仍成功）；翻译状态查询与访问间 TOCTOU；`TranslationState` 与内部 `Iommu` 双份状态可经 `iommu()` 漂移；virtqueue/io-dma 的地址运算（见 §4.3）；`port_fault` 错误分类丢失信息；KVM `start_bus = bus+1` 回绕与 attach 失败 BDF 不回滚；`MemBus::map` 无溢出/重叠校验 |

### 4.5 hotplug / plugin / IP（11 major / 10 minor/nit）

| # | 严重度 | 发现 |
|---|---|---|
| H1 | major | `RhErrorV1::with_buffer`+`set` 全为 safe API：裸指针不绑生命周期，安全代码可构造悬空写（UAF/UB） |
| H2 | major | `RhStr::from_str` safe + `to_str` 返回 `&'static str`（文档只要求"调用期有效"）——契约自相矛盾，UAF 面 |
| H3 | major | panic 跨 FFI 无隔离：host 直调插件回调无 `catch_unwind`（plugin-host 全文件 0 处），Plugin API 缺 `mmio_size` guard——插件 panic 直接 abort 模拟器，违反 CK-PE1 |
| H4 | major | host 回调（trace/dma/irq）亦无 panic 隔离，host 侧 panic 在插件调用栈上 abort |
| H5 | major | 插件 DMA host API 硬编码 initiator=0，绕过 `visible_to` 与 SecurityWorld 检查 |
| H6 | major | loader 不校验强制函数指针非空（C 插件零初始化 `RhUnitOpsV1` → 空指针调用 UB）、`class_count` 无上界、插件可回写错误缓冲字段致 host 越界读 |
| H7 | major | slot child realize 用每 step 新建的临时空 `IrqRouter`/`UnitRegistry`，`mem_bus/dma_ports/translation_domains` 恒 None——slot 设备的 IRQ/DMA/IOMMU/trace 全部脱节 |
| H8 | major | `submit_guest` 不执行 `SlotSpec.guest_requests` 策略、接受 Plug/Unplug——平台策略层为空，任何调用方可被 guest 请求插拔设备 |
| H9 | major | `domain: None` 的 slot（文档写明默认 root domain）被 `build_hotplug` 跳过：无 domain 声明时 host=None 设备根本不绑定，`slot plug` 仍返回 Completed |
| H10 | major | power-off 无 quiesce（PW1）；H2"power off 停 scope/丢状态"未实现；`initial_power=Off` 的 present slot 不通知 unit |
| H11 | major | slot endpoint 的 FLR 未接入：`PciConfig.flr_pending` latch 无生产消费者，`VirtioPci::reset_vf` 无调用方 |
| H12 | major | `ip load` 只 push 到 session.loaded，从不注册进 `ComponentCatalog`——dev monitor 里 load 的新 class 无法被 manifest/slot/add 选中（load 实际不可用）；启动预加载包的 unload 是假的（catalog 仍持有 class） |
| H13 | major | `IpSession.live_kinds` 是构造时一次性快照，运行期插拔产生的新实例不计入——unload busy 检查可被绕过 |
| — | minor | `create` 半成功（handle 非空 + error 非 0）泄漏 unit；`SINGLE_THREAD` 无条件拒绝 + `HOST_LOCKED`/`THREAD_SAFE` 行为无差别且 Send/Sync 靠外部锁自证；`ip remove` 不检查 loaded/活实例可删安装目录；install/load TOCTOU 与 `install.json` 可伪造；unplug 部分失败状态不一致；guest 请求被拒静默丢弃无 evidence；session 重复 load 先跑插件 entry 再查重 |

### 4.6 组件层 / builtin（3 critical 见 C4/C5/C1；10 major / 14 minor）

| # | 严重度 | 发现 |
|---|---|---|
| P1 | major | VirtioPci 的 MSI-X 中断恒上报 `vector: 0`——IRQ remap/ITS/`IrqRemapTable::lookup` 按 vector 路由，队列 1 完成中断被错路（DPU 的 msix.rs 是对的，可作对照） |
| P2 | major | MSI-X mask/零地址表项的中断被丢弃且无 PBA 挂起——unmask 后无法重放；PBA 区域未实现读取 |
| P3 | major | AI2D functional 忽略 `intr_mask`、perf 实现之——IRQ 行为漂移（中断风暴 vs 一次），违反 `preserves_invariant_metrics` |
| P4 | major | `Ai2dPerf::fail_job` 清空在途已接受任务，与 functional 的同步完成语义发散（invariant 指标漂移） |
| P5 | major | KPU functional `failed_jobs` 硬编码 0（perf 会递增），且 functional 只暴露 4/20 个声明指标——ModelDesc 声明与实现不符 |
| P6 | major | DRAM/SRAM 的 `Analytical` fidelity 与 functional 行为无差别（SRAM factory 忽略 fidelity、DRAM timing 字段只被 getter 读）——`latency_modeled=true` 的 ACCOUNTING guarantee 不成立 |
| P7 | major | SR-IOV VF 的 config/MMIO 路由绕过 hotplug slot 的 present/power 门控——断电/移除的 PF 其 VF 仍可访问 |
| P8 | major | composite port 的 `window_base/window_size` 被硬编码为 0，非零窗口声明静默丢失 |
| P9 | major | virtio 描述符长度/索引无上限 + 按 guest len 分配（见 §4.3 汇总） |
| P10 | major | virtio 特性协商/status 状态机未强制（见 §4.3 汇总） |
| — | minor | composite 展开不递归处理生成的 child；VirtioMmio 平台 reset 不清 status；used ring 写失败仍推进 `last_avail`、后端半副作用重放；rng/console/iommu 只认 `VirtioPciHost` 不认通用 `PciHostUnit`；VirtioPci 未 `enable_flr` 且 `is_writable` 允许写 capability 只读字段；virtio-net TX 不处理 `NEEDS_CSUM`、被丢帧计入成功统计；`PciHostUnit` 用 ECAM+MMIO 并集窗口覆盖空隙、`decode_ecam` 固定 16MiB 忽略配置；DPU 4 个 child class 无 caps/roles/models 声明；18 个已注册 class 无 `ModelDesc`；cache/io-dma 无注册（§1.2）；GPGPU functional 把 `last_duration_ns` 写成非零 steps（与 FUNCTIONAL guarantee 冲突） |

---

## 5. 修复优先级建议

### P0（正确性/安全，建议立即修）：C1–C7 全部 critical

其中 C1（composite 二次展开）与 C3（K230 DTB）是**回归**（boot 大统一引入），
C2 是 boot+slot 组合路径直接不可用；C4/C5 使 virtio-pci 的 MSI-X/IOMMU
主路径静默失效；C6 是安全契约破坏；C7 是 JIT 正确性。

### P1（契约与健壮性，按批次）

1. **DMA/IOMMU 隔离批**：D1（first-match 权限绕过）、D2（stream 重绑/TOCTOU）、
   D3（DPU 主 DMA 绕过）、D4（FLR 不失效翻译）、D5（全局 lookup 暴露）、
   D8/D9（stream.domain / MAP flags）——与 12-16 评审 A4/DMA 边界安全工作
   同源，建议与 rhetsim 侧的 memory-dma-iommu 设计修订一起做。
2. **guest 输入健壮性批**：§4.3 全部（长度上限、checked 运算、按需分配、
   virtio 协商状态机）。
3. **MTTCG 语义批**：S1（lost wakeup）、S3（WFI 退化）、S4（Div 时钟）、
   S5–S7（预算语义 + RunOptions.steps 接线）、S12/S13（timeline/replayable
   诚实性）、S15（session finish）。
4. **hotplug/IP 契约批**：H7–H11（slot 上下文、guest 策略、domain 默认值、
   quiesce/FLR）、H12/H13（ip load/unload 与 catalog 接轨）。
5. **boot 回归批**：B1（吞错）、B2（断电清内存）、B3（重启状态残留）、
   B5/B7（Passive 资产、route=platform）、B6（hart id 编号）。
6. **模型契约批**：P3–P6（fidelity/guarantees 与实现对齐）——这是 12-16
   评审 A1/A2 的源码级实证，可作为 A 组契约设计的输入。
7. **plugin FFI 安全批**：H1–H6（生命周期、panic 隔离、initiator、指针校验）。

### P2（文档与纪律）

- layering.md §4.9 依赖图补 manifest→hotplug、realizer→dtb 两条边；disk-image
  的 core 依赖豁免成文。
- 链接纪律机械检查（覆盖 cache/io-dma 类未链接组件的发现）。
- em1.rs 的去向决定（12-16 第 5 项，仍未决）。
- provider 纯度（payload 嗅探）与 entry 厚度表述（layering §6 vs
  control-flow §5）成文统一。

---

## 6. 覆盖与局限

- **已覆盖**：boot 全链路、scheduler/MTTCG/free-running、DMA/IOMMU/翻译、
  hotplug/plugin ABI/IP 包、composite/virtio/PCI/accel 组件族、builtin
  注册、全仓依赖/链接/unsafe/panic 纪律。
- **未逐行覆盖**：CPU JIT/KVM 实现细节、intc（CLINT/PLIC/GICv3 内部逻辑）、
  io 组多数设备（k230-media ISP/DSI/VSE、sdhci、i2c-dw）、qcow2 边界审计、
  virtio-net slirp FFI 逐项指针验证、manifest validator 全规则、tests/ 未运行。
- 未运行任何测试或 closeout；发现的触发条件均为静态推导 + 源码抽查验证。
  建议对 C1–C7 各补一个最小复现测试后再修。

## 7. 相关

[[architecture-plan-review]]（2026-12-16 规划评审）· [[rhetsim-framework-review]] ·
[[dma-iommu-security]] · [[dpu-child-domain]] · [[a7-plugin-abi]] ·
[[a7-slot-resources]] · [[k230-reference]] · [[machine-profile]]
