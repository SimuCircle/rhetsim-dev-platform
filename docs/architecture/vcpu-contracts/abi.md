# vCPU ABI 与 GuestState 契约 v1

> 状态：S0.1 契约冻结稿 v1（待评审） · 2026-12-26
>
> 依据：[`../vcpu-execution-architecture.md`](../vcpu-execution-architecture.md)
> §4、§6.2、§8。版本常量见 [`README.md`](README.md) §3；`VCONTRACT_ABI_VERSION
> = VCONTRACT_GUEST_LAYOUT_VERSION = VCONTRACT_BACKEND_ABI_VERSION =
> VCONTRACT_HELPER_TABLE_VERSION = 0x0001_0000`。
>
> 本契约冻结 GuestState/GuestLayout、ExitInfo/exit 表/state map、HelperContext、
> 区域入口/退出/helper 调用 ABI 与物化规则。`HostBackend` 的编译产物结构见
> [`host-backend-hints.md`](host-backend-hints.md)。

## 1. 通用约定

- 所有结构 `#[repr(C)]`，多字节整数 little-endian；固定布局结构的大小/偏移
  在编译期断言（`const _: () = assert!(size_of::<T>() == N)`）。
- 指针宽度按 64 位宿主；所有指针字段要求自然对齐：`state_ptr` 16 字节对齐，
  `ctx_ptr`/`tlb_base_ptr` 64 字节对齐，其余结构按其 `align`。
- 保留字段写出 MUST 为 0；加载/读取校验时 MUST 拒绝非 0 保留位（除非该字段
  说明允许忽略）。未知枚举值 MUST 拒绝。
- 哈希算法 SHA-256，输入为 canonical bytes（不含哈希字段本身）；实现不得把
  宿主指针/ASLR 地址写入 canonical 字节。

## 2. 单一权威 GuestState

- 每个 CPU 组件定义并拥有一个 `#[repr(C, align(16))] GuestState` 固定布局
  状态块；T0/T1/T2/AOT、helper、快照/证据都直接引用它，**不得保留第二份
  JIT 状态副本**，不得逐退出来回 commit/restore（架构 §4.1）。
- `GuestLayout` 给出每个 slot 的 id/类型/偏移/宽度/别名/dirty 规则/标志；
  `GuestState` 仅包含 layout 列出的 slot 存储与必要 padding；padding 初始
  清零、语义上忽略。
- 冷状态（完整 CSR/SysReg 文件、页表、PMP 数组、设备引用等）放 CPU runtime
  侧，通过 `HelperContext.cpu_runtime_ptr` 访问；热槽才放 GuestState。
- 快照/证据的 guest CPU 状态直接以 `GuestState` + `GuestLayout` 版本/hash
  表达；恢复时按 layout version 校验，不匹配 MUST 拒绝恢复。

## 3. GuestLayout 规范与 canonical 编码

### 3.1 结构字段（逻辑）

```
GuestLayout {
  version: u32,          // 0x0001_0000
  isa_id: u16,           // 0=INVALID,1=RISC-V,2=AArch64,3=SYNTHETIC(第二ISA夹具)
  state_size: u32,       // GuestState 字节数
  state_align: u16,      // 8 或 16（MUST >= 16 当存在 width=16 slot）
  flags: u16,            // v1 保留，MUST 0
  slots: [SlotDesc],     // 按 slot_id 升序、唯一
  hash: [u8; 32],        // SHA-256(canonical bytes)
}
```

### 3.2 Canonical bytes 与 layout hash

Canonical bytes = `LayoutHeader`（24 字节）+ `SlotDesc[slot_count]`（每项
16 字节），全部 little-endian：

```text
LayoutHeader (24 bytes)
  offset 0  : magic[4]       = b"VLAY"
  offset 4  : version u32    = 0x00010000
  offset 8  : isa_id u16
  offset 10 : slot_count u16
  offset 12 : state_size u32
  offset 16 : state_align u16
  offset 18 : flags u16      = 0
  offset 20 : reserved u32   = 0

SlotDesc (16 bytes)
  offset 0  : slot_id u16
  offset 2  : alias_of u16   // 0=canonical；非 0=canonical slot_id
  offset 4  : offset u32     // 在 GuestState 中的字节偏移
  offset 8  : width u16      // 字节宽度：1/2/4/8/16
  offset 10 : ty u8          // ir.md §1.1 Ty
  offset 11 : flags u8       // 见 §3.3
  offset 12 : dirty_policy u8
  offset 13 : reserved[3]    // 全 0
```

`hash = SHA-256(LayoutHeader || SlotDesc[0] || ... || SlotDesc[slot_count-1])`。
`GuestLayout` 的 Rust 结构在运行时持有解析后的 offsets/type 索引；canonical
bytes 必须能由 `GuestLayout` 重建并与 `hash` 一致。

### 3.3 Slot 字段约束

`flags`：

| 位 | 名称 | 含义 |
|---:|---|---|
| `0x01` | `READABLE` | 允许 `state.load` / 读取 |
| `0x02` | `WRITABLE` | 允许 `state.store` / helper 写 |
| `0x04` | `VOLATILE` | 不得跨 safepoint/exit/helper 缓存读取；每次访问实际读/写 |
| `0x08..0x80` | 保留 | MUST 0 |

`dirty_policy`：

| 值 | 名称 | 含义 |
|---:|---|---|
| 0 | `DIRTY_ON_WRITE` | 仅在 Region 写入后需按 exit state map / full-writeback 物化 |
| 1 | `ALWAYS_WRITE` | 被 Region 写入时，每个非 full-writeback exit MUST 在 state map 中包含（或 full-writeback 时由 dirty_slots 全量写回）；`CORE_PC` 由引擎特殊维护（§5.5） |
| 2..255 | 保留 | MUST 拒绝 |

- `slot_id = 0` 与 `0xFFFF` 保留；ID 不得重复；canonical `slot_id` 范围见
  §4。`alias_of != 0` 时必须引用**更小**的 canonical slot（其 `alias_of==0`），
  且 offset/width/ty/flags/dirty_policy 必须完全一致；alias 不拥有独立存储，
  `state.load/store` 与 state map MUST 使用 canonical slot ID（verifier/
  engine 将 alias 归一化）。禁止 alias 环。
- 每个 slot 的 `offset` 必须满足 `offset % min(width, 16) == 0`；
  `offset + width <= state_size`；`state_size % state_align == 0`；
  `state_align ∈ {8,16}` 且为 2 的幂；`width=16` 要求 `state_align=16`。
- 除 alias 外，slot 的存储区间不得重叠。不同类型不得共享 offset。
- `WRITABLE=0` 的 slot 不允许 `state.store`/helper 写，且不得出现在
  state map；`READABLE=0` 不允许 `state.load`（生成代码仍可由引擎内部在
  边界维护，但 IR 访问受此约束）。
- `isa_id` MUST ∈ {1,2,3}（非法 -> `bad_isa`）；所有 layout MUST 包含 §4.1
  的 `CORE_PC/CORE_MODE_WORD/CORE_FFLAGS/CORE_FRM` 槽且类型/宽度/必需 flags/
  dirty_policy 符合 §4.1（缺失或错误 -> `missing_core`）。`state_size` 必须
  是 `state_align` 的倍数，slot 不得越界（`size`）。

### 3.4 Slot ID 分配

| 范围 | 用途 |
|---|---|
| `0x0000` | 保留/非法 |
| `0x0001..=0x00FF` | portable core slots（§4.1） |
| `0x0100..=0x0FFF` | 预留公共扩展（新增需契约 major/minor 流程） |
| `0x1000..=0x1FFF` | RISC-V ISA slots（§4.2） |
| `0x2000..=0x2FFF` | AArch64 ISA slots（§4.3） |
| `0x3000..=0x3FFF` | 合成第二 ISA/夹具/其他 guest ISA |
| `0x4000..=0x7FFF` | 保留 |
| `0x8000..=0xFFFF` | 实现私有（MUST NOT 进入 AOT-portable layout；`0xFFFF` 非法） |

Layout 中的 slots 按 `slot_id` 数值升序编码；`slot_count` 为实际数量。

## 4. 必需/保留 slot

### 4.1 公共核心 slot（所有 ISA 必需）

| slot_id | 名称 | ty | width | flags | dirty_policy | 说明 |
|---:|---|---|---:|---|---|---|
| `0x0001` | `CORE_PC` | `I64` | 8 | `READABLE` | `ALWAYS_WRITE` | 当前 Guest PC；由退出桩从 `ExitInfo.guest_pc` 写入，IR 不得 `state.store` |
| `0x0002` | `CORE_MODE_WORD` | `I64` | 8 | `READABLE\|WRITABLE\|VOLATILE` | `ALWAYS_WRITE` | 规范 `mode_word`（`tlb.md`） |
| `0x0003` | `CORE_FFLAGS` | `I32` | 4 | `READABLE\|WRITABLE\|VOLATILE` | `ALWAYS_WRITE` | guest 浮点异常标志累计 |
| `0x0004` | `CORE_FRM` | `I32` | 4 | `READABLE\|WRITABLE\|VOLATILE` | `ALWAYS_WRITE` | guest 浮点舍入模式（动态 RM） |

`CORE_PC` 是引擎维护槽：退出桩/安全点 MUST 将 `ExitInfo.guest_pc` 写入该槽
（见 §5.5）；Region 内需要读取 PC 时允许 `state.load(0x0001)`。`CORE_FFLAGS`
/`CORE_FRM` 对无 FP 的 ISA/夹具可以仍按核心槽存在；若 ISA 无 FP，其值保持 0
且不产生 FP 语义。

### 4.2 RISC-V 保留 slot

| slot_id 范围 | 内容 | ty | width | 说明 |
|---|---|---|---:|---|
| `0x1000..=0x101F` | `RV_X0..RV_X31` | `I64` | 8 | `RV_X0` 只读零（`READABLE`，非 `WRITABLE`）；其余 `READABLE\|WRITABLE`，`DIRTY_ON_WRITE` |
| `0x1020..=0x103F` | `RV_F0..RV_F31` | `I64` | 8 | 位模式保存（RV64 FLEN=64）；`READABLE\|WRITABLE` |
| `0x1040..=0x10FF` | RISC-V 热 CSR/状态扩展（S1 在工作包内冻结具体 ID 并写入 ISA profile 文档） | — | — | 未分配 ID MUST NOT 使用 |
| `0x1100..=0x1FFF` | 预留 | — | — | — |

### 4.3 AArch64 保留 slot

| slot_id 范围 | 内容 | ty | width | 说明 |
|---|---|---|---:|---|
| `0x2000..=0x201E` | `A64_X0..A64_X30` | `I64` | 8 | `READABLE\|WRITABLE` |
| `0x201F` | `A64_SP` | `I64` | 8 | `READABLE\|WRITABLE` |
| `0x2020..=0x203F` | `A64_V0..A64_V31` | `V128` | 16 | `READABLE\|WRITABLE`，16 字节对齐 |
| `0x2040` | `A64_NZCV` | `I64` | 8 | 条件标志打包（低 4 位 N/Z/C/V；其位布局在 S5 profile 中冻结） |
| `0x2041..=0x20FF` | 其他 AArch64 热状态（S5 冻结） | — | — | 未分配不得使用 |
| `0x2100..=0x2FFF` | 预留 | — | — | — |

合成第二 ISA（isa_id=3）在 `0x3000..=0x3FFF` 内自行声明最小 slot 集，必须
包含 §4.1 全部核心槽，并至少有通用寄存器与条件码/内存相关状态供 fixture
使用。

## 5. ExitKind、ExitInfo、ExitEntry 与 state map

### 5.1 ExitKind

| 值 | 名称 | 含义 |
|---:|---|---|
| 0 | `NORMAL` | 正常块结束/直接分支出口；目标由 `target_pc`/链接处理 |
| 1 | `SIDE` | guard/分支预测失败等侧退出 |
| 2 | `SLOW` | 慢路径出口（TLB miss/MMIO/跨页/非对齐/原子慢路径等） |
| 3 | `TRAP` | guest 同步 trap/fault（精确状态；retired 不含 faulting insn） |
| 4 | `SAFEPOINT` | 预算/IRQ/epoch 安全检查出口 |
| 5 | `INDIRECT` | 间接目标出口（dispatcher/IC） |
| 6 | `HALT` | WFI/halt/停机 |
| `0xFF` | `INVALID` | 失效哨兵；不得作为合法 exit |
| 7..254 | 保留 | MUST 拒绝 |

### 5.2 ExitInfo（运行时，64 字节，align 8）

由退出桩写入每个 hart 的 `HelperContext.exit_info_ptr` 指向的 scratch 块；
随后按链接策略尾跳或返回 runtime。

| 偏移 | 字段 | 类型 | 说明 |
|---:|---|---|---|
| 0 | `version` | `u32` | `0x0001_0000` |
| 4 | `kind` | `u8` | `ExitKind` |
| 5 | `flags` | `u8` | bit0 `HAS_FAULT`（cause/tval 有效），bit1 `TARGET_VALID`（target_pc 有效），其余保留 0 |
| 6 | `reserved0` | `u16` | 0 |
| 8 | `exit_id` | `u32` | Region exit 表索引（若为 runtime 合成出口则 0xFFFF_FFFF） |
| 12 | `reserved1` | `u32` | 0 |
| 16 | `guest_pc` | `u64` | 退出/故障 guest PC |
| 24 | `retired` | `u64` | 自上次 runtime 分派以来累计退休指令数（不含 faulting insn；尾链累加规则见 §6.2） |
| 32 | `fault_cause` | `u64` | guest cause 或慢路径 reason（HAS_FAULT/SLOW 时有效） |
| 40 | `fault_tval` | `u64` | guest tval/辅助值 |
| 48 | `target_pc` | `u64` | 目标/恢复 PC（TARGET_VALID 时有效；TRAP 可为 0） |
| 56 | `reserved2` | `u64` | 0 |

写 ExitInfo 后，退出桩 MUST 先完成 GuestState 物化（§6）再返回/尾跳；
`retired` 为跨尾链累计值（§6.2）。

### 5.3 ExitEntry（静态 exit 表项，48 字节，align 8）

位于 `CompiledRegion` 的 metadata blob 中，偏移由 `CompiledRegionHeader` 给出
（见 `host-backend-hints.md`）。`exit_id` 即数组索引，连续递增。

| 偏移 | 字段 | 类型 | 说明 |
|---:|---|---|---|
| 0 | `exit_id` | `u32` | 等于数组索引 |
| 4 | `kind` | `u8` | `ExitKind` |
| 5 | `flags` | `u8` | bit0 `FULL_WRITEBACK`，bit1 `HAS_STATE_MAP`，bit2 `FAULT`，bit3 `SLOW_STUB`；其余保留 0 |
| 6 | `state_map_len` | `u16` | `CompiledStateMapEntry` 数量 |
| 8 | `guest_pc` | `u64` | 静态退出/故障 PC |
| 16 | `target_pc` | `u64` | 静态目标 PC；动态目标/TRAP 为 0 |
| 24 | `state_map_offset` | `u32` | 相对 `CompiledRegion.meta_base` 的字节偏移；`state_map_len=0` 时为 0；要求 8 字节对齐 |
| 28 | `slow_stub_offset` | `u32` | 相对 code base 的慢桩偏移；无则 0 |
| 32 | `exit_stub_offset` | `u32` | 相对 code base 的退出写回桩偏移；无则 0 |
| 36 | `reserved0` | `u32` | 0 |
| 40 | `reserved1` | `u64` | 0 |

`FULL_WRITEBACK` 为 1 时 `state_map_len` MUST 为 0；否则 `HAS_STATE_MAP`
必须与实际 map 存在性一致（空 map 且需要动态写回时不得设置）。

### 5.4 StateMap 条目

**IR 级 `StateMapEntry`（`ir.md` §4.1）**：8 字节逻辑结构
`{ slot_id: u16, flags: u8=0, reserved: u8=0, value_id: u32 }`，编译期使用；
同一次 exit 中 `slot_id` 唯一、升序，`value_id` 为该退出点的 SSA 值，类型与
slot 匹配。

**编译后 `CompiledStateMapEntry`（16 字节，align 4）**：

| 偏移 | 字段 | 类型 | 说明 |
|---:|---|---|---|
| 0 | `slot_id` | `u16` | canonical slot ID（alias 已归一化） |
| 2 | `source_kind` | `u8` | `1=GPR, 2=VEC/XMM, 3=STACK`；0/4..255 保留/非法 |
| 3 | `flags` | `u8` | v1 MUST 0 |
| 4 | `location_index` | `u32` | GPR/VEC 寄存器索引（由后端定义，x86_64 见 `host-backend-hints.md`）；STACK 时为 0 |
| 8 | `location_offset` | `i32` | STACK：相对后端 `frame_base` 的字节偏移（可为负，按后端约定）；GPR/VEC 时为 0 |
| 12 | `reserved` | `u32` | 0 |

### 5.5 物化（materialization）规则

在写 `ExitInfo` 之前，退出桩/生成代码 MUST 按以下顺序完成 GuestState
物化（顺序中的各个 store 对 GuestState 无故障，且不得穿插 guest 内存访问）：

1. **旧值保持**：Region 未写 slot 的规范 GuestState 值必须保持为进入时值；
2. **full-writeback exit**（`ExitEntry.flags.FULL_WRITEBACK=1`）：
   - 后端 MUST 在写 ExitInfo 前，把 `dirty_slots` 中所有 slot 以及 Region
     写过的 `ALWAYS_WRITE` slot 的最新值写入规范 GuestState（`CORE_PC`
     例外，统一由第 4 步按 `ExitInfo.guest_pc` 写入）；
   - 同一 Region 的 `CompiledStateMapEntry` 数 MUST 为 0；
   - T1 可对所有 exit 使用该模式（全量写 dirty 槽）。
3. **state-map exit**（`FULL_WRITEBACK=0`）：
   - 按 `state_map_offset` 读取 `state_map_len` 个 `CompiledStateMapEntry`（或
     生成代码内联等价物），把每个位置的值写入 `GuestLayout` 对应 slot 的
     偏移/宽度（little-endian 字节写入）；
   - 若同一 exit 出现重复 slot_id 或 slot 不存在/不可写，视为 verifier/编译
     错误；运行时不得部分接受；
   - 未列入 map 的 slot 必须已处于正确规范值（未被写或已提前写规范内存）；
   - Region 写过的 `ALWAYS_WRITE` slot（`CORE_PC` 除外）MUST 在本 exit 的
     map 中；S0.2 先强制此规则，后续版本如需放宽必须提升 ABI minor 并在
     元数据中显式标记可证明的预写优化。
4. **PC 与 ExitInfo**：物化完成后，退出桩 MUST 把 `ExitInfo.guest_pc` 写入
   `GuestLayout` 的 `CORE_PC` 槽（offset 从 layout 查得），并写入完整
   `ExitInfo`；之后才允许尾跳或返回 runtime。
5. **安全点**（`safepoint`）：触发退出时适用同样的物化规则；不触发时对
   GuestState 无可观察改动（除 IR 显式 `state.store`/helper 已写槽按 dirty
   跟踪规则处理）。

`state.load/store` 的 dirty 跟踪：T1/T2 必须保证任意外部观察点（exit/
safepoint/helper 调用前后/读取同一 slot）看到与 T0 相同的结果；`VOLATILE`
slot 不可跨上述边界缓存。

## 6. 调用约定与区域 ABI

### 6.1 区域入口/退出

- 区域入口统一为 `(state_ptr, ctx_ptr)` 两个指针：x86_64 SysV 寄存器
  `rdi = state_ptr`、`rsi = ctx_ptr`；其他宿主后端按角色映射，不把寄存器名
  写入 IR/前端。
- 区域是普通可调用函数：入口 `rsp % 16 == 8`（SysV `call` 后语义）；返回时
  MUST 恢复入口 `rsp`，保留 SysV callee-saved 寄存器（x86_64：`rbx, rbp,
  r12..r15`）；caller-saved 寄存器/标志可被破坏。返回值未定义；runtime
  读取 `ExitInfo`/`HelperContext`。
- 正常退出/链接命中：退出桩已写 GuestState + ExitInfo；若尾跳到下一个
  区域入口，必须恢复调用栈与 callee-saved 状态并把 `(state_ptr, ctx_ptr)`
  放入入口寄存器后跳转（`jmp`/等价）；否则返回 runtime trampoline。
- 侧退出/慢路径/TRAP/SAFEPOINT/INDIRECT 出口遵循同一套 ExitInfo +
  GuestState 物化协议，再由 runtime/共享慢路径处理。

### 6.2 退出链接与 retired 累计

- `ExitInfo.retired` 是**自上次 runtime 分派/进入链条以来的累计退休数**；
  runtime 在首次进入 Region 前将该字段清零（或由入口 trampoline 清零），
  退出桩在写 ExitInfo 时把本 Region 自进入以来的 `retire(n)` 累加进去；
  尾链跳转不得丢弃累计值；若下一 Region 在 chain 内执行后再退出，其退出桩
  在旧值上累加。faulting/side-exit 指令未退休时不得计入。
- 尾链目标必须与当前 `mode_word`/GuestLayout/ABI/代次一致；不满足时清空
  链接槽并回 runtime dispatcher；链接槽的 patch 规则见
  `host-backend-hints.md`。

### 6.3 Helper 调用约定

- **纯值 helper**（`PURE`，无状态/内存）：SysV C ABI；IR 参数从第一个整数/
  FP 参数寄存器开始（x86_64 `rdi,rsi,rdx,rcx,r8,r9` / `xmm0..`）；返回值
  按 SysV 放 `rax`/`xmm0`。可被 CSE/DCE，若其结果未使用。
- **状态 helper**（`STATEFUL`）：SysV C ABI，但前两个参数固定为
  `state_ptr`（`rdi`）与 `ctx_ptr`（`rsi`），IR 参数从后续参数寄存器开始；
  返回值按 SysV。
- 所有 helper MUST 遵守 SysV callee-saved；调用点栈 16 字节对齐；helper 可
  破坏全部 caller-saved。
- 声明读写 slot 的 helper：调用前后端 MUST 将声明为 `read_slots` 的 dirty
  slot 写回 GuestState；调用后 MUST 把 `write_slots` 中所有 slot 视为已修改
  （从 GuestState 重新加载或按 dirty 规则处理）；`ALL` 视作全部可写 slot。
- `MAY_FAULT`/`MAY_EXIT` helper：调用前调用方将
  `ctx.fault_code/fault_tval` 清零；helper 若需要 trap/请求退出，写
  `ctx.fault_code`（bit63=0：guest trap cause；bit63=1：arch slow/exit 请求
  码）、`ctx.fault_tval`，然后正常返回；后端在调用后 MUST 检查
  `ctx.fault_code != 0`，非 0 时按 `call_helper` 的 `guest_pc` 走精确
  TRAP/SLOW 退出（写 ExitInfo + 物化状态），不得继续执行后续 IR。
- helper 表 canonical 编码、排序与 `helper_table_hash` 精确定义见 §6.4；
  **不包含** `entry` 指针/运行时地址。AOT key 使用该 hash。

### 6.4 HelperTable canonical 编码与 `helper_table_hash`

`HelperTable` canonical bytes（little-endian，无 padding）由 16 字节头 +
按 `helper_id` 升序且连续 `0..helper_count-1` 的变长 descriptor 组成：

```text
HelperTableHeader (16 bytes)
  offset 0  : magic[4]       = b"VHLP"
  offset 4  : version u32    = 0x0001_0000
  offset 8  : helper_count u16
  offset 10 : reserved u16   = 0
  offset 12 : reserved2 u32  = 0

CanonicalHelperDesc（每项）
  helper_id u32
  flags u16              // bit0 PURE,bit1 STATEFUL,bit2 MAY_FAULT,bit3 MAY_EXIT,
                         // bit4 READ_MEM,bit5 WRITE_MEM,bit6 ORDER_MEM；其余 0
  param_count u8
  ret_type u8            // 0=void；否则合法 Ty（ir.md §1.1）
  param_types [u8; param_count]   // 每项合法 Ty，按参数顺序
  read_slots SlotSet
  write_slots SlotSet

SlotSet
  kind u8                // 0=EMPTY，1=LIST，2=ALL；其余保留
  reserved u8            // 0
  count u16              // EMPTY/ALL 时 MUST 0；LIST 时为 slots 数量
  slots [u16; count]     // 按数值升序、唯一（canonical）
```

- `helper_id` 必须等于数组索引（0..helper_count-1）；`PURE` 与
  `STATEFUL/READ_MEM/WRITE_MEM/MAY_FAULT/MAY_EXIT/ORDER_MEM` 不得同时置位
  造成语义冲突；`param_types`/`ret_type` 必须是合法 Ty；`SlotSet` 的 slot
  必须存在于对应 GuestLayout；重复/未排序 slot、保留 kind/位非 0 MUST 校验
  失败。
- `helper_table_hash = SHA-256(HelperTableHeader || CanonicalHelperDesc[0] ||
  ... || CanonicalHelperDesc[helper_count-1])`；不含 `entry`/运行时地址。
  AOT key 与 `CompiledRegionHeader.helper_table_hash` 使用此 hash。

## 7. HelperContext（128 字节固定头，align 16）

`ctx_ptr` 指向 `HelperContext`；ISA/前端扩展字段紧跟固定头之后（offset >=
`header_size`），共享后端/T1/T2 MUST NOT 直接访问扩展字段。运行时分配大小
必须 >= `header_size + isa_ext_size`，并把 `header_size` 填为 128。

| 偏移 | 字段 | 类型 | 说明 |
|---:|---|---|---|
| 0 | `version` | `u32` | `0x0001_0000` |
| 4 | `header_size` | `u32` | 固定 128 |
| 8 | `state_ptr` | `u64` | 指向 `GuestState`（16 字节对齐） |
| 16 | `cpu_runtime_ptr` | `u64` | CPU runtime/cold state 指针（不透明给共享后端） |
| 24 | `tlb_base_ptr` | `u64` | 指向 per-hart FastTlbSet（`tlb.md`，64 字节对齐） |
| 32 | `exit_info_ptr` | `u64` | 指向 per-hart ExitInfo scratch（8 字节对齐） |
| 40 | `budget_remaining` | `i64` | 当前调度预算剩余（单位由 scope 层定义，见架构 §7.2） |
| 48 | `irq_pending` | `u32` | 挂起中断摘要位图/标志（arch 扩展详细解释） |
| 52 | `safepoint_counter` | `u32` | 到下一个安全点检查窗口的剩余计数（递减到 0 触发） |
| 56 | `epoch_generation` | `u64` | 当前 translation/mapping epoch |
| 64 | `chain_generation` | `u64` | 当前链接/IC 代次 |
| 72 | `helper_table_ptr` | `u64` | 静态 HelperDescriptor 表指针；表为空时可 0 |
| 80 | `helper_table_len` | `u32` | helper 表项数 |
| 84 | `reserved0` | `u32` | 0 |
| 88 | `stats_ptr` | `u64` | 统计区指针；可为 0 |
| 96 | `fault_code` | `u64` | 0=无；否则 guest trap/slow 请求（高 bit 语义见 §6.3） |
| 104 | `fault_tval` | `u64` | fault 辅助值 |
| 112 | `reserved1` | `[u8;16]` | 全 0 |

所有共享代码在入口/关键路径使用固定偏移断言；`version/header_size` 不匹配
MUST 拒绝执行。`HelperContext` 字段更新由宿主单线程 per-hart 所有权保证；
MTTCG 下 per-hart 私有，跨 hart 共享状态通过 epoch/安全点协议（架构 §5.3/
§7.3）。

## 8. 版本与 ABI 变更

- 任何上述固定偏移/大小/枚举/物化规则的改变 MUST 提升 `ABI` major；新增
  可选 slot/helper 若不改变既有编码可走 minor，但 layout hash/AOT key 必须
  包含版本与 hash。
- S0.1 的 conformance 向量（`vectors/abi.json`）覆盖 layout hash、slot 校验
  边界、ExitInfo/ExitEntry 字段编码、state map 物化顺序/规则。
