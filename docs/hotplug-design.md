# 热插拔设计决策（H1 / H2）

> 状态：讨论定稿 · 2026-12-10
>
> 本文是**决策记录**，不是实现方案。只记录已定语义、未定项和验收轮廓；
> 寄存器位、字段名、DTB 细节、evidence schema 留到实现时再定。
>
> 相关文档：`docs/simulator-control-flow.md`、
> `docs/domain-execution-boundary-contract.md`、
> `docs/platform-model.md`、`docs/simulator-architecture.md`（草稿）。

## 1. 范围

- **H3 架构，H1 先做**：设备级和域级热插拔共用一套 **container-owned
  child** 生命周期；H1 = PCIe endpoint（slot-owned unit），H2 = PCIe
  device domain（parent-owned child domain）。
- **实际只做 PCIe**：不为 virtio-mmio、UART 等其他设备实现热插拔，也不
  建议；但底层机制保持总线无关，PCIe slot 只是第一个具体 container。
- **平台控制**：物理 plug/unplug 的发起权归平台。guest 可以**感知**，
  不能**操作**物理 presence；guest 对 slot power/attention 的写是
  mediated request，由 port model 翻译，平台可 accept/deny。
- **monitor 是未来控制面**：monitor、scenario、CLI、测试 harness 共用
  同一个 control-plane API；当前可以不实现 monitor，但 API 和事件模型按
  “未来有 monitor”设计。
- **H1 验收目标**：virtio-pci（E1）；最小 test endpoint 作为 lifecycle
  单测 fixture（E2）。

## 2. 生命周期与所有权

### 2.1 container-owned child

slot 和 domain 都是 **container**；child 可以是 unit（H1）或 domain
（H2）。统一状态：

```text
Absent → Realized → Plugged/Active → Quiesced → Unplugged → Unrealized
```

- container 持有 child 的**唯一强引用**（O1）；
- bus / IRQ / DMA / BAR 只持有可 detach 的注册 token；
- quiesce 完成后才 detach，detach 完成后才 shutdown/drop；
- 不把 endpoint 包成 `Arc` 到处传；`force` 只用于 quiesce 卡住的逃生口，
  且必须记录 evidence。

### 2.2 作用域内结构静态

**一个所有权作用域内结构静态；动态性只发生在容器边界。** 域内 unit
列表在域生命周期内不变；热插拔不是往运行中的域里塞 unit，而是让
container 拥有/释放一个 child。H2 的 child 是 domain，不是 unit。

### 2.3 生命周期钩子

`Unit` trait 增加默认实现（L1）：

- `quiesce(&mut self) -> QuiesceStatus`（Ready / Pending / Busy）；
- `set_power(PowerState)`；
- `shutdown(&mut self)`。

container 反复调用 `quiesce` 直到 Ready 或超时，detach 后调 `shutdown`，
再 drop；`Drop` 只做兜底。普通 unit 不需要改。

### 2.4 命令状态机

hotplug 命令不是一次函数调用，而是多步状态机（X1）：

```text
Submitted → Quiescing → Detaching → Completed / Denied
```

service 在 platform step 边界推进；quiesce 有 timeout；`force` 可跳过卡住
的 quiesce；completion 携带最终 slot state 和 deny 原因。

## 3. Slot 模型

### 3.1 unit 图中的位置（U2）

root complex 是**一个 unit**；每个 root port / slot 是它的**内部状态**，
不是 sub-unit。slot 不是 Unit，但保留稳定的 `SlotId`（如
`pcie0/slot0`），endpoint 的 UnitId 和 trace/evidence 带上它。

hotplug 逻辑放在 root complex 内的 `SlotController`，避免 root complex
本体变成 god object。

### 3.2 资源（SLOT-R1）

每个 slot 有固定的 root port 资源：

- BDF：root port 在 `00:1c.x`，secondary bus 为 `xx`，endpoint 在
  `xx:00.0`；
- INTx line；
- MMIO window。

plug/unplug 只切换 presence/power，地址不变。slot 的资源跨 plug/unplug
不变。

### 3.3 状态轴（M1）

```text
presence:  absent | present
power:     off | on
attention: idle | asserted
```

动作：

```text
plug      : absent  -> present   (authoritative)
unplug    : present -> absent    (authoritative; 复合动作，见 UP1)
power_on  : off -> on            (request 或 authoritative; 要求 present)
power_off : on -> off            (request 或 authoritative; 先 quiesce)
attention : idle <-> asserted    (request; 只更新状态/中断)
```

Slot Status/Control 寄存器是这三个轴的投影；interlock、power indicator
等以后再加。

### 3.4 power 语义（PW1）

- power off = quiesce + 禁用 config/BAR 路由（config 读回全 F）+ 重置
  endpoint 状态；endpoint **仍然 realized**，因为物理 presence 没变。
- power on = endpoint 复位到默认状态，config 可见，BAR 未分配，guest
  重新枚举。
- power 是槽位供电，presence 是物理在不在；power off 不销毁 endpoint。
- H2 的 child domain 复用同一语义：power off 停 scope/丢状态，unrealize
  只在物理 unplug 时发生。

### 3.5 reboot（REBOOT-R1）

platform reboot 回到 manifest 声明的初始状态：

- slot 的 presence/power 重置为 `initial_presence` / `initial_power`；
- 运行时 plug 进来的设备被 unplug/unrealize；
- boot sequence 重跑；
- guest-only reboot 不碰 slot 状态。

需要跨 platform reboot 持久化的设备，直接在 manifest 里声明
`initial_presence = present`。

## 4. 控制面

### 4.1 分层（C1）

- **平台级 `HotplugController` 服务**：确定性队列、authoritative/request
  区分、accept/deny 策略、completion、evidence。
- **`HotplugContainer` trait**：由 root complex 实现，负责 slot 机制和
  endpoint 的 realize/unrealize。
- monitor/scenario 调服务；port/EP 模型拿请求句柄；guest 永远看不到。

### 4.2 accept/deny（P3）

两层策略：

- **平台服务**：全局策略 + 审计（哪些 guest request 允许、哪些动作要
  evidence）；
- **container**：局部安全（presence/power 前置条件、设备 busy、
  DMA/IRQ 是否排空）。

completion 返回 `Accepted { state }` 或 `Denied { reason }`。authoritative
动作绕过 guest 策略，但仍过局部安全；可以显式 `force`。

### 4.3 API 形状（K1）

typed command + 单一 `apply`：

- command 包含 `slot`、`action`（Plug/Unplug/PowerOn/PowerOff/Attention）、
  `source`（Authoritative/Request）、`force`；
- container 返回 `Accepted` / `Denied`；
- service 提供 `submit(cmd) -> RequestId` 和 completion 事件。

### 4.4 请求语义（Q1）

异步排队：`request_*` 只是入队；平台在下一个 platform step 边界处理；
EP/port model 在请求后不能再发起新的 DMA/IRQ，但不需要阻塞。平台处理完
给 completion / quiesce 回调。

### 4.5 guest 感知（N1 / I1）

- 标准 PCIe native hotplug：root port 暴露 PCIe Capability + Slot
  Capabilities / Slot Control / Slot Status；presence/attention 变化触发
  hotplug 中断；guest `pciehp` 处理插入/移除。
- H1 先走 **INTx**：每个 slot 已有固定 INTx line；MSI 作为后续增强。
- guest 可以请求 power/attention；物理 plug/unplug 仍由平台控制。

## 5. Manifest 模型

### 5.1 manifest 是单一事实源（D1）

slot 和 device template 必须在 manifest 里声明；monitor 只能从已声明的
template 里选，不能凭空创建未声明的设备。plug/unplug 只切换 presence。

### 5.2 放置（V1 / DT2）

- **unit template**：放在 root complex unit 的 typed config 里，和 slot
  声明一起校验。
- **domain template**：放顶层 `[[domain_templates]]`，slot 通过 id 引用；
  domain schema 保持一套。
- slot config 包含：SlotId、BDF/secondary bus、INTx、MMIO window、
  initial presence/power、允许的 template、guest 策略。

### 5.3 H2 的 PCIe function（F1）

domain template 指定一个 `pcie_function_unit`（或带 `PCIE_FUNCTION`
role/cap 的 unit）；slot 用它作为 endpoint，把 config/BAR/MSI-X/DMA 接到
slot 的固定资源上。domain 的 CPU/内存/内部总线不暴露给 guest。

### 5.4 BAR（B1）

guest 枚举时分配 BAR：slot 提供固定 MMIO window；template 声明 BAR
大小/类型；guest 写 BAR，root complex 按 BAR 寄存器路由；平台校验 BAR
落在 slot 的 window 内。

## 6. H2 流程

### 6.1 plug（H2-P1）

`Plug` 等 child domain ready 后再置 presence=present：

```text
Realizing → PowerOn → Booting → WaitingReady → Present → Completed
```

child domain 通过它声明的 ready 契约报告就绪后，才置 presence=present 并
触发 hotplug 中断。device 起不来就 timeout，slot 保持 absent，guest 不会
看到一个半启动的设备。

### 6.2 unplug（H2-U1）

平台权威的复合动作：

```text
quiesce guest 可见的 PCIe function
  → 停 child domain 的 scope
  → detach function
  → presence=absent
  → 通知 guest
  → unrealize domain
```

不要求 device 域固件 ack；`force` 只用于卡住的 quiesce。

## 7. 与 ready gate 的关系

- ready 走平台控制通道（G-B），由 domain 声明（O1），boot step / hotplug
  plug 只引用 domain，不出现 magic value。
- ready Channel 的 host 侧是 **root 域本身**（A），不映射进应用核地址
  空间；只有平台 sequencer / hotplug service 通过 `Boundary::probe` 读。
  boundary 归平台所有，root Off/Held 时仍然存在；guest 永远看不到。
- **L1：ready 是 level，平台按 generation latch**。device 固件写 ready
  后必须保持，直到平台观察到或设备 reset；平台在 generation 开始时清
  寄存器，第一次匹配就 latch；release/presence 之后不再重新评估；
  reboot/re-plug 开新 generation，重新 arm。
- **M1：一个 domain 一个 ready 条件**。域内部的多阶段由固件组合，最后
  只置一个 ready；命名条件（M2）留到以后。
- root release 采用 R2 语义、R1 默认路径：`Release` 后置条件是
  `power == On && execution == Running`；root 初始 Off/Held + 非空序列
  必须有 `Release { root }`；已 Running 时 `Release` 是 no-op。

## 8. 未定项（实现时再定）

- Slot Capabilities / Control / Status 的具体 bit 子集；
- DTB root port / `interrupt-map` 的细节；
- MSI / MSI-X（H1 之后）；
- attention 的 graceful 路径（H1 先做 status/indicator 位）；
- `QuiesceStatus` / timeout 的具体语义与单位；
- ready 寄存器的编码/宽度、轮询 vs 事件、ready 失败的 evidence 分类、
  boundary 创建/销毁时机、boot sequence step 顺序 validator；
- evidence / timeline 字段、monitor 命令语法；
- **service/contracts 放哪个 crate**（分层问题，不是实现细节）；
- snapshot 是否纳入；
- H1 验收测试矩阵的细化。

## 9. 验收轮廓

### H1

- E1：plug virtio-pci → guest `pciehp` 枚举 → virtio 驱动 bind；
- unplug → guest surprise removal → 驱动 remove；
- power off/on → guest 重新枚举；
- 全程 deterministic；
- E2 fixture 覆盖：生命周期状态机、accept/deny、timeout/force、资源
  回滚。

### H2

- plug child domain → domain ready → presence=present → guest 枚举；
- unplug → quiesce function → 停 scope → detach → absent → unrealize；
- platform reboot 回到 manifest 初始状态；
- ready timeout 确定性失败，slot 保持 absent。

## 10. 非目标

- H1 不实现非 PCIe 设备热插拔（机制通用，产品面只开 PCIe）；
- 不让 guest 控制物理 plug/unplug；
- 不允许 monitor 运行时创建 manifest 未声明的设备（D1）；
- H1 不做 MSI（先 INTx）；
- x86 KVM 路径的 hotplug 由 KVM 自身处理，不在本模型内。

## 11. 决策索引

| ID | 决策 |
|---|---|
| HP-SCOPE | H3 架构、H1 先做；PCIe 专用、机制通用 |
| HP-OWN-S1/S2 | slot-owned unit / parent-owned child domain |
| HP-UNIT-U2 | root complex 一个 unit，slot 内部状态 |
| HP-SLOT-R1 | slot 固定 BDF/INTx/MMIO window |
| HP-STATE-M1 | presence × power + attention |
| HP-POWER-PW1 | power off 保留 realized，丢状态 |
| HP-UNPLUG-UP1 | authoritative unplug 复合动作，force 逃生口 |
| HP-OWN-O1 | container 唯一强引用，显式 detach |
| HP-API-K1 | typed command + 单一 apply |
| HP-EXEC-X1 | 多步状态机，step 边界推进 |
| HP-LIFE-L1 | Unit 生命周期 hooks，默认实现 |
| HP-CTRL-C1 | 平台 service + container trait |
| HP-POLICY-P3 | 平台全局策略 + container 局部安全 |
| HP-ASYNC-Q1 | request 异步排队 |
| HP-GUEST-N1 | 标准 PCIe native hotplug |
| HP-IRQ-I1 | INTx 先行，MSI 后续 |
| HP-MANIFEST-D1 | manifest 声明 slots + templates |
| HP-MANIFEST-V1 | unit template 在 root complex config |
| HP-MANIFEST-DT2 | domain template 顶层 |
| HP-BAR-B1 | guest 枚举分配 BAR |
| HP-TARGET-E1/E2 | virtio-pci + 最小 fixture |
| HP-H2-P1 | plug 等 child domain ready |
| HP-H2-U1 | 平台权威 H2 unplug |
| HP-FUNC-F1 | domain template 指定 pcie_function_unit |
| HP-REBOOT-R1 | platform reboot 回 manifest 初始状态 |
| GATE-B | ready 走平台控制通道，domain 声明 |
| GATE-O1 | domain 声明 ready 契约，boot step 引用 domain |
| GATE-A | ready Channel host 侧是 root，不映射 guest |
| GATE-L1 | ready 是 level，平台按 generation latch |
| GATE-M1 | 一个 domain 一个 ready 条件 |
| RELEASE-R2/R1 | Release 后置条件；R1 为默认路径 |


## 12. A7.3a 实现状态（2026-12-15，非规范性）

- 已落地通用 slot/container 框架（`simulator/rhetsim-hotplug`）：
  `HotplugController` 拥有 container-owned child，维护
  presence/power/attention/lifecycle，固定 BDF/INTx/MMIO window；unplug
  走 `quiesce → unrealize → shutdown → drop`，`quiesce_timeout_steps = 4`
  确定性超时，`force` 可绕过卡住的 quiesce 并在 completion 记录
  `forced=true`。`Unit` 新增默认实现的 `quiesce`/`set_power`/`shutdown`。
- manifest 声明：A7.3a 采用顶层 `[[slots]]` + `[[templates]]`（对应
  D1 的 manifest 单一事实源；暂未使用 root complex typed config 和
  `[[domain_templates]]`，H2 child-domain 模板留后续）。validator 检查
  slot/template 引用、重复 slot/BDF/INTx、MMIO window 零长/重叠/溢出、
  absent+power-on、未引用 template，并在 catalog 校验阶段检查模板 kind/
  config。
- dev 控制面：`slot list|status|plug|unplug|power|attention` 与
  `component add`/`component del`（预声明 slot/template 的拓扑别名）；
  mutating 请求返回 `accepted`/`reason` 与 request_id，随后由 step 处理并
  产生 `slot.plug.completed`/`slot.unplug.completed`/`slot.power.completed`/
  `slot.attention.completed`/`slot.error` canonical timeline 事件、Dev
  SessionEvent 与 evidence `slots` 段。
- 最小 endpoint fixture：`components/misc/rhetsim-misc-hotplug-endpoint`
  （`quiesce = ready|pending|busy`）。A7.3a 的 slot child 尚未映射到
  domain MemBus/IRQ/PCIe 资源；guest `pciehp`/virtio-pci 枚举与 H2 child
  domain、BAR/window 路由留后续。


## 13. A7.4a 实现状态（2026-12-15，非规范性）

- **slot 资源绑定**：`SlotSpec` 新增可选 `domain`；声明后该 slot 的固定
  BDF/INTx/MMIO window 绑定到指定域（默认仅根域/单 mem bus 的显式绑定；
  未声明 `domain` 的 slot 保持 A7.3a 的纯生命周期语义）。`HotplugController`
  在 attach/detach/power/attention 边界调用 child 的 `SlotEndpoint` hook
  （`foundation/rhetsim-core` 的 `SlotBinding`/`SlotEndpoint`）；control 层
  使用共享 `PciHost` 作为 container host，slot 的 ECAM/MMIO target 通过
  `MemBus::map_dynamic` 挂入域总线。`SlotSnapshot`/evidence 记录 `domain`。
- **PCIe slot 模型**：`rhetsim-bus-pci` 的 `PciHost` 新增 `declare_slot`、
  `bind_slot_function`/`detach_slot_function`、`set_slot_presence`/
  `set_slot_power`/`set_slot_attention`、`slot_state` 与
  `take_guest_slot_requests`。root port 暴露 PCIe Slot Implemented、
  Slot Capabilities（HPC/HPS/attention/power indicator/power controller/
  NCCS）、Slot Control/Status（Presence Detect State/Changed、Power
  Controller、Attention Indicator、Hot-Plug interrupt enable、W1C change
  bits）；absent 或 power-off 时 config 读回全 `F`、BAR 不路由；BAR 必须
  落在 slot window 内；root-port hotplug INTx 通过可安装 handler 输出。
  guest 写 Slot Control 只产生 mediated `GuestSlotRequest`，由 control
  在 step 边界转成 `HotplugController::submit_guest` 动作；guest 不能改变
  物理 presence。
- **virtio-pci 参考 endpoint**：新 builtin 组件
  `rhetsim-misc-hotplug-virtio-pci`（`device = blk|net`，复用 `VirtioPci`+
  `VirtioBlk`/`VirtioNet`）在 `SlotEndpoint::attach` 把 `PciFunction`
  adapter 绑定到 slot BDF；power cycle 调 `VirtioPci::reset_slot` 清
  config/BAR/MSI-X 状态。该组件使用槽位声明域总线做 guest DMA 视图。
- **验证/门禁**：`rhetsim-bus-pci` slot 寄存器/门控/guest request 单测、
  `rhetsim-hotplug` endpoint hook 顺序与失败回滚单测、
  `rhetsim-misc-hotplug-virtio-pci` attach/power 单测、
  `tests/manifest/slots.rs` 的 domain 校验、`tests/cli/hotplug.rs`
  （`cli-hotplug`）domain-bound virtio-pci 全生命周期 monitor 流程；
  `./run.sh test a7-slot-resources`。
- **边界**：仍为 H1 前半；未实现 guest `pciehp`/Linux initramfs 端到端、
  CLI RISC-V 固件启动路径的 slot controller/PLIC 接线、virtio endpoint
  INTx/MSI-X 到域中断控制器、H2 child-domain 热插拔。


## 14. A7.4b 实现状态（2026-12-15，非规范性）

- **启动路径接线**：RISC-V 固件启动 `BootPlan` 携带 expanded
  `slots`/`slot_templates`；`machine.rs` 在 `PciHost` 中声明 manifest slot
  并接入共享 `BootSlotService`（`HotplugController` + 域内存总线视图），
  将 ECAM/MMIO target 映射进启动内存总线，DTB 的 PCI root port 数量覆盖
  slot bus。boot 路径要求 slot `domain = "root"` 且固定 BDF；无 slot 的
  启动行为不变。
- **中断**：root port 槽位广告 INTB（pin 2）让 pciehp 使用独立 PLIC
  source；endpoint INTA（pin 1）通过 `PciHost` 的 endpoint IRQ sink
  接到 PLIC（组件 `DeferredMsiSender` 在 attach 时取 sender，固定使用
  slot 声明的 `intx` 源，避免 Linux 把虚拟 IRQ 号写入 Interrupt Line）。
  root-port hotplug INTx handler 映射到 pin 2 的 PLIC source。Link Status
  DLLLA 随 presence/power 门控，unplug 时保持 power controller 状态直到
  guest pciehp 写入 power off。
- **测试调度**：test-only `--slot-action-at <ms>:<slot>:<action>` 与既有
  `--uart-input-at` 一样使用 guest-time ms，经 `BootSlotService` 在 boot
  loop step 边界提交 controller；guest Slot Control 写继续走 mediated
  `GuestSlotRequest` -> `submit_guest`。`--slot-action-at` 仅
  `rhetsim-test` 接受，`rhetsim-cli` 拒绝；动作解析/未知 slot/非法 action
  有负例单测。
- **guest 验证**：`env/instances/riscv-virt/kernel.fragment` 打开
  `CONFIG_PCI`/`PCI_HOST_GENERIC`/`PCIEPORTBUS`/`HOTPLUG_PCI`/
  `HOTPLUG_PCI_PCIE`/`VIRTIO_PCI`/`VIRTIO_BLK`；`scripts/tests/a7-guest-hotplug.sh`
  构建实例后两跑相同 manifest（absent slot + virtio-blk 模板，窗口
  4 MiB）：
  - platform `plug` → pciehp Card present → guest power-on request →
    virtio-pci 绑定、virtio-blk `[vda]`；
  - platform `unplug` → pciehp Link Down/Card not present → driver remove、
    device 消失；
  - platform 再次 `plug` → 重新枚举/绑定；
  - guest 写 `/sys/bus/pci/slots/1/power` 0/1 → mediated power off/on →
    pciehp 移除并重新枚举；
  - 断言 simulator `slot.*` 事件、guest markers、无 FAIL/error，比较两次
    运行的 marker/event 摘要确定性一致。
- **边界**：仍为 H1（unit-level slot），H2 child-domain 热插拔、MSI/MSI-X
  中断控制器、x86 KVM、真实外部进程/CXL 数据面未做；平台权威 `power-off`
  时 Linux pciehp 可能按 presence 重新上电，guest 可见的 power 周期验收
  通过 pciehp mediated sysfs power 请求完成。
