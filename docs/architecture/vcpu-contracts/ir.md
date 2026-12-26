# vCPU 自有 IR v1 契约

> 状态：S0.1 契约冻结稿 v1（待评审） · 2026-12-26
>
> 依据：[`../vcpu-execution-architecture.md`](../vcpu-execution-architecture.md)
> §3、§7.2、§8.1。版本：`VCONTRACT_IR_VERSION = 0x0001_0000`。
>
> 本契约定义 `foundation/rhetsim-vcpu` 的 ISA/宿主无关多基本块 SSA IR。
> T0 共享 IR 解释器是唯一语义源；T1/T2/AOT 必须保持与 T0 相同的可观察
> 语义（tier 不变性）。实现阈值（区域上限、热度、安全点窗口等）见架构
> 文档 §11，不属于本契约。

## 1. 执行单元与结构

- 一个编译单元是一个 **Region**：**单入口、多基本块、显式 CFG** 的 SSA
  函数。入口固定为 `block 0`，其参数列表 MUST 为空。
- **SSA 形式**使用 block parameters，不使用 phi。值 ID 在函数内唯一，按
  定义顺序编号；block 参数在该 block 头部定义。每个 SSA 值 MUST 支配其
  所有使用点。
- 每个 block 以**恰好一个终结符**（terminator）结束；非终结符 op 不得出现
  在终结符之后。所有 block MUST 从入口可达。
- `jump`/`brif` 只连接本 Region 内部 block；跨 Region 控制流必须通过 exit
  表条目（`side_exit`/`guard` 失败/`indirect_exit`/`trap`）。
- Region 入口状态是 `GuestState`（`abi.md`）；Region 内不保留第二份状态。
- Region 的 `entry_pc`、`mode_word`、`ir_version`、`flags` 与 exit 表构成
  Region 元数据；`mode_word` 编码见 `tlb.md`。`RegionKey = (entry_pc,
  mode_word)` 的语义见架构文档 §6.1。

### 1.1 类型（`Ty`）

| 值 | 名称 | 说明 |
|---:|---|---|
| 0 | `INVALID` | 保留，MUST NOT 出现在合法 IR |
| 1 | `I8` | 8 位整数 |
| 2 | `I16` | 16 位整数 |
| 3 | `I32` | 32 位整数 |
| 4 | `I64` | 64 位整数 |
| 5 | `I128` | 128 位整数 |
| 6 | `F16` | IEEE 754 binary16 |
| 7 | `F32` | IEEE 754 binary32 |
| 8 | `F64` | IEEE 754 binary64 |
| 9 | `V128` | 128 位向量/不透明位容器（16 字节） |
| 10 | `COND` | 条件值，`false=0` / `true=1` |
| 11 | `PTR` | 宿主指针；仅允许出现在 runtime/helper 相关位置，不得由 guest 值
| | | 直接构造或暴露给 guest 状态 |

整数运算按类型宽度模 2^width；比较/选择的结果为 `COND` 或与输入同类型
的值（仅 `select`）。任何类型不匹配 MUST 被 verifier 拒绝。

### 1.2 操作性约定

- 所有整数有符号运算（`div_s`/`rem_s`/`shr_s`/`mulh_s` 等）按二补码语义；
  除以零/溢出行为与 guest 架构一致，前端 MUST 在需要时用 `guard`/慢路径
  或 helper 处理，不得寄希望于宿主行为。
- 移位数按 ISA 语义由前端归一化（例如 RISC-V 只取低 6/5 位）；IR 的 `shl`/
  `shr_*`/`rot*` 对移位量使用 `u6`/对应宽度低位的语义由 verifier 保证已
  归一化，超宽移位量行为未定义（前端 MUST 先掩码）。
- `cond` 值只由比较/`cond.*`/`g.sc`/显式 `const` 产生；`brif`/`guard`/`select`
  消费 `cond`。

## 2. 操作码（`Opcode`）

数值 ID 在 v1 冻结；未列出或保留 ID MUST 被 verifier 拒绝。

### 2.1 常量与整数

| 值 | 名称 | 操作数 | 结果 | 属性/语义 |
|---:|---|---|---|---|
| `0x0001` | `const` | — | `ty` | `attrs = ConstAttr { ty: u8, imm: [u8;16] }`：按 `ty` 宽度取低字节，little-endian 位模式；`F32`/`F64` 使用 IEEE 位模式；`COND` 仅允许 0/1 |
| `0x0002` | `i.add` | `a,b: T` | `T` | 整数加法（模 2^width） |
| `0x0003` | `i.sub` | `a,b: T` | `T` | 整数减法 |
| `0x0004` | `i.mul` | `a,b: T` | `T` | 低位乘法 |
| `0x0005` | `i.mulh_s` | `a,b: T` | `T` | 有符号高位乘法（对 `I8/16/32/64` 有效；`I128` v1 不支持） |
| `0x0006` | `i.mulh_u` | `a,b: T` | `T` | 无符号高位乘法 |
| `0x0007` | `i.div_s` | `a,b: T` | `T` | 有符号除法（除零/`MIN/-1` 由前端 guard/helper 保证安全） |
| `0x0008` | `i.div_u` | `a,b: T` | `T` | 无符号除法 |
| `0x0009` | `i.rem_s` | `a,b: T` | `T` | 有符号余数 |
| `0x000A` | `i.rem_u` | `a,b: T` | `T` | 无符号余数 |
| `0x000B` | `i.and` | `a,b: T` | `T` | 按位与 |
| `0x000C` | `i.or` | `a,b: T` | `T` | 按位或 |
| `0x000D` | `i.xor` | `a,b: T` | `T` | 按位异或 |
| `0x000E` | `i.shl` | `a,b: T` | `T` | 逻辑左移；`b` 已按宽度归一化 |
| `0x000F` | `i.shr_s` | `a,b: T` | `T` | 算术右移 |
| `0x0010` | `i.shr_u` | `a,b: T` | `T` | 逻辑右移 |
| `0x0011` | `i.rotl` | `a,b: T` | `T` | 循环左移 |
| `0x0012` | `i.rotr` | `a,b: T` | `T` | 循环右移 |
| `0x0013` | `i.clz` | `a: T` | `T` | 前导零个数 |
| `0x0014` | `i.ctz` | `a: T` | `T` | 尾随零个数 |
| `0x0015` | `i.popcnt` | `a: T` | `T` | 置位数 |
| `0x0016` | `i.sext` | `a: T` | `T2` | `attrs = { from: u8, to: u8 }` 符号扩展，要求 `from < to` |
| `0x0017` | `i.zext` | `a: T` | `T2` | 零扩展，要求 `from < to` |
| `0x0018` | `i.trunc` | `a: T` | `T2` | 截断，要求 `to < from` |
| `0x0019` | `select` | `c: COND, a,b: T` | `T` | `c ? a : b`，`a/b` 同类型 |
| `0x001A` | `i.cmp` | `a,b: T` | `COND` | `attrs = { pred: u8 }`，谓词见 §2.2 |
| `0x001B` | `cond.not` | `c: COND` | `COND` | 逻辑非 |
| `0x001C` | `cond.and` | `a,b: COND` | `COND` | 逻辑与 |
| `0x001D` | `cond.or` | `a,b: COND` | `COND` | 逻辑或 |
| `0x001E` | `cond.xor` | `a,b: COND` | `COND` | 逻辑异或 |

`i.mulh_s/u`、`i.div_s/u`、`i.rem_s/u`、`i.clz/ctz/popcnt`、移位/旋转对
`I8/I16/I32/I64` 合法；`I128` 仅保证 `i.add/sub/mul/and/or/xor/shl/shr_*/
select/const/cmp/sext/zext/trunc`，其余组合由 verifier 拒绝或前端改用
helper。

### 2.2 比较谓词

| 值 | `i.cmp` | 值 | `i.cmp` |
|---:|---|---:|---|
| 0 | `EQ` | 5 | `GE_S` |
| 1 | `NE` | 6 | `LT_U` |
| 2 | `LT_S` | 7 | `LE_U` |
| 3 | `LE_S` | 8 | `GT_U` |
| 4 | `GT_S` | 9 | `GE_U` |

`f.cmp` 谓词独立定义于 §2.5。

### 2.3 控制流、退休与退出

终结符（`jump`/`brif`/`guard`/`side_exit`/`trap`/`indirect_exit`）MUST 是
block 的最后一条 op；其余 op 不是终结符。

| 值 | 名称 | 操作数/属性 | 语义 |
|---:|---|---|---|
| `0x0020` | `jump` | 目标 `block` + 参数列表 | 无条件跳转；参数数量/类型 MUST 匹配目标 block 参数 |
| `0x0021` | `brif` | `cond`, true block+args, false block+args | `cond != 0` 选 true，否则 false |
| `0x0022` | `guard` | `cond`, ok block+args, `attrs = { exit_id: u32 }` | `cond` 真则跳 ok；假则按 `exit_id` 写 `ExitInfo` 侧退出 |
| `0x0023` | `side_exit` | `attrs = { exit_id: u32 }` | 立即按 `exit_id` 退出；`ExitMeta.kind` 可为 NORMAL/SIDE/SLOW/HALT 等 |
| `0x0024` | `trap` | `cause: I64, tval: I64`, `attrs = { exit_id: u32 }` | 立即以 TRAP 退出；`ExitMeta.kind` MUST 为 TRAP；退休计数不含本条指令 |
| `0x0025` | `indirect_exit` | `target_pc: I64`, `attrs = { exit_id: u32 }` | 以运行时 `target_pc` 退出（间接分支/返回等）；`ExitMeta.kind` MUST 为 INDIRECT |
| `0x0026` | `retire` | `attrs = { n: u16, guest_pc: u64 }` | 退休 `n` 条 guest 指令并推进退休计数/伪时间；`guest_pc` 为退休后的下一条 guest PC；`n >= 1` |
| `0x0027` | `safepoint` | `attrs = { exit_id: u32, guest_pc: u64 }` | 安全点检查（预算/IRQ/epoch）；触发时按 `exit_id` 退出，否则继续；不得被优化删除/跨越 |
| `0x0028` | `call_helper` | 参数列表, `attrs = { helper_id: u32 }` | 调用静态 helper；签名/副作用来自 `HelperDescriptor`（`abi.md`）；可能 fault/退出 |

`retire`/`safepoint` 的 `guest_pc` 属于 op 元数据；`retire` 在每条 guest 指令
路径上 MUST 恰好计数一次（可合并为 `retire(n)`），且 MUST 在对应指令的所有
可观察效果之后、下一条指令之前。`trap`/fault 的指令不得计入 `retired`。
`exit_id` MUST 在 Region exit 表中存在，且 `ExitMeta.kind` 与使用方式一致。
`safepoint` 的退出 Entry 必须带 state map 或 full-writeback 标记（`abi.md`
§5）。

### 2.4 状态访问

| 值 | 名称 | 操作数/属性 | 结果 | 语义 |
|---:|---|---|---|---|
| `0x0030` | `state.load` | `attrs = { slot_id: u16 }` | 槽类型 | 从规范 `GuestState` 读取槽；slot 必须存在于 `GuestLayout`，类型匹配 |
| `0x0031` | `state.store` | `value: 槽类型`, `attrs = { slot_id: u16 }` | — | 写槽；slot 必须存在、可写、类型匹配；写后该槽进入 dirty 集 |

`state.load`/`state.store` 的 slot 语义见 `abi.md` §3；`MODE_WORD` 等核心
slot ID 见 `abi.md` §4。

### 2.5 浮点操作

所有 FP 操作的操作数/结果是 `F16/F32/F64`；FP 操作 MUST 按 guest 语义
精确更新 `FFLAGS`（GuestLayout 核心槽），`rm = DYN` 时读取 `FRM` 槽。后端
可走宿主 FP 快路径，但 MUST 保证在 exit/safepoint/任何读取 `FFLAGS`/`FRM`
的观察点得到与 T0 一致的 `FFLAGS`/结果（惰性 fflags 必须按此物化）。
`f.move_bits`/`f.class` 不设置 `FFLAGS`。

| 值 | 名称 | 操作数 | 结果 | 属性/语义 |
|---:|---|---|---|---|
| `0x0060` | `f.add` | `a,b: F` | `F` | `attrs = { fmt: u8, rm: u8 }` |
| `0x0061` | `f.sub` | `a,b: F` | `F` | 同上 |
| `0x0062` | `f.mul` | `a,b: F` | `F` | 同上 |
| `0x0063` | `f.div` | `a,b: F` | `F` | 同上 |
| `0x0064` | `f.sqrt` | `a: F` | `F` | 同上 |
| `0x0065` | `f.fma` | `a,b,c: F` | `F` | `attrs = { fmt, rm }`；单次舍入 `a*b+c`（与 guest 语义一致） |
| `0x0066` | `f.min` | `a,b: F` | `F` | `attrs = { fmt: u8, rm: u8, nan_policy: u8 }`；`0=IEEE minNum`，`1=guest/RISC-V minmax 语义` |
| `0x0067` | `f.max` | `a,b: F` | `F` | 同 `f.min` |
| `0x0068` | `f.cmp` | `a,b: F` | `COND` | `attrs = { fmt: u8, pred: u8, signaling: u8 }`；`signaling: 0=quiet, 1=signaling`；谓词见下表 |
| `0x0069` | `f.conv` | `a: 源类型` | 目标类型 | `attrs = { src_kind: u8, dst_kind: u8, src_fmt: u8, dst_fmt: u8, signed: u8, rm: u8 }`；编码与合法组合见下注 |
| `0x006A` | `f.class` | `a: F` | `I64` | 返回规范化 10 位分类掩码（见 §2.6） |
| `0x006B` | `f.move_bits` | `a: F 或整数` | 另一个 | `attrs = { from_kind: u8, to_kind: u8, fmt: u8 }`；位模式不变，`F32↔I32`、`F64↔I64`；`kind: 0=INT,1=FP` |

`fmt`：`0=F16, 1=F32, 2=F64`。`rm`：`0=DYN, 1=RNE, 2=RTZ, 3=RDN, 4=RUP,
5=RMM`。

`f.cmp` 谓词语义（IEEE 754）：`0=EQ, 1=LT, 2=LE, 3=GT, 4=GE, 5=NE, 6=ORD,
7=UNO`；`EQ/LT/LE/GT/GE/ORD` 对 NaN 为 false，`UNO` 对 NaN 为 true，`NE`
对 NaN 为 true。`FFLAGS.NV` 置位规则由 `signaling` 决定：`signaling=0`
（quiet）仅 sNaN 置 NV，qNaN 不置；`signaling=1`（signaling）sNaN 或 qNaN
均置 NV。前端 MUST 按 guest 指令语义设置 `signaling`（例如 RISC-V
`feq`=0、`flt/fle`=1），不得依赖 helper 或把异常标志移出 `f.cmp` 语义。

> 注（`f.conv`）：`src_kind`/`dst_kind`：`0=INT, 1=FP`；`src_fmt`/`dst_fmt`
> 按对应 kind 解释：FP 时 `0=F16, 1=F32, 2=F64`，INT 时 `0=I8, 1=I16,
> 2=I32, 3=I64`。操作数/结果类型由对应 kind+fmt 唯一决定（如 `I32→F64`、
> `F32→I64`、`F64→F32`）。合法组合：INT↔FP、FP↔FP；**INT→INT 非法**
> （使用 `i.sext/zext/trunc`）。`signed` 仅用于 INT 侧：INT→FP 时 1=有符号
> 源/0=无符号源；FP→INT 时 1=有符号结果/0=无符号结果；FP↔FP 时 MUST 0。
> `rm` 仅用于含 FP 的转换（FP→INT/FP↔FP/INT→FP 的舍入）；`rm` 非法值
> 由 verifier 拒绝。guest 特定位宽/NaN-box 规则由前端用 IR 组合/helper
> 处理，不得让宿主 C 转换行为泄漏到 guest。

### 2.6 `f.class` 输出位

| bit | 含义 | bit | 含义 |
|---:|---|---:|---|
| 0 | 负无穷 | 5 | 正非规格化数 |
| 1 | 负规格化数 | 6 | 正规格化数 |
| 2 | 负非规格化数 | 7 | 正无穷 |
| 3 | 负零 | 8 | quiet NaN |
| 4 | 正零 | 9 | signaling NaN |

bit 10..63 MUST 为 0。前端负责把该规范化掩码映射为 guest 的 class 编码。

### 2.7 Guest 访存与内存序

所有 guest 访存操作携带 `MemAttrs`：
`width_bytes: u8 ∈ {1,2,4,8,16}`、`align_log2: u8 ∈ 0..4`、`flags: u8`
（bit0=`SIGNED`：用于 `g.load`/`g.atomic_rmw`/`g.lr` 的返回值扩展；
`g.store`/`g.sc` 忽略；`g.fetch` MUST 0；其余保留 0）、`order: u8`
（`0=RELAXED,1=ACQUIRE,2=RELEASE,3=ACQ_REL,4=SEQ_CST`）、`reserved: u8 = 0`、
`guest_pc: u64`（fault/慢路径精确 PC）。

| 值 | 名称 | 操作数 | 结果 | 语义/属性 |
|---:|---|---|---|---|
| `0x0040` | `g.load` | `addr: I64, mem_ctx: I64` | `I64`（≤8B）或 `V128`（16B） | `MemAttrs`；`mem_ctx` 为当前 `mode_word`（`tlb.md`）；读 1/2/4/8B 按 `SIGNED` 扩展或不扩展到 I64 |
| `0x0041` | `g.store` | `addr: I64, mem_ctx: I64, value: I64 或 V128` | — | `MemAttrs`；写宽度必须匹配 value 类型 |
| `0x0042` | `g.atomic_rmw` | `addr: I64, mem_ctx: I64, operand: I64` | `I64` | `MemAttrs` + `atomic_op: u8`（§2.8）；要求对齐单页；返回旧值（按 `SIGNED` 扩展规则见下） |
| `0x0043` | `g.lr` | `addr: I64, mem_ctx: I64` | `I64` | `MemAttrs`；建立 per-hart reservation；返回值按 `SIGNED` 扩展；可 fault |
| `0x0044` | `g.sc` | `addr: I64, mem_ctx: I64, value: I64` | `COND` | `MemAttrs`；使用 value 低 `width_bytes` 位；成功返回 true 并写内存，失败 false；不写内存 |
| `0x0045` | `fence` | `mem_ctx: I64`（通过 `attrs.mem_ctx_operand` 引用） | — | `attrs = { pred: u8, succ: u8, mem_ctx_operand: u32 }`；`pred/succ` 位：`bit0=READ, bit1=WRITE, bit2=FETCH`；按 guest 语义约束重排；RM 宿主映射见架构 §5.4 |
| `0x0046` | `g.fetch` | `addr: I64, mem_ctx: I64` | `I64`（2/4/8B，零扩展）或 `V128` | `MemAttrs`（`SIGNED=0`）；走 fetch 翻译；可 fault |

- `mem_ctx` 是 `I64` SSA 值，内容为 `tlb.md` 定义的规范 `mode_word`；前端
  从核心 `MODE_WORD` 槽读取或常量折叠；verifier 不要求它是常量。
- 快路径（TLB 命中）命中后不得产生 guest fault；任何可能 fault/跨页/MMIO/
  慢路径的元素 MUST 通过慢桩精确写回状态并按 `guest_pc` 交付 `ExitInfo`
  （fault 时 `retired` 不含该指令）。
- `fence` 的操作数列表只含一个 `mem_ctx: I64`（由 `attrs.mem_ctx_operand`
  指向该 ValueId；该字段为必填且必须指向操作数中的合法 `I64` 值）；前端若
  不需要上下文约束可传 0 常量。
- **原子/lr/sc 宽度与扩展**：v1 `g.atomic_rmw`/`g.lr`/`g.sc` 的
  `width_bytes` 只允许 1/2/4/8（16 由 verifier 拒绝或前端改用 helper）。
  `g.atomic_rmw` 的 operand 与 `g.sc` 的 value 只使用低 `width_bytes` 位；
  `g.atomic_rmw`/`g.lr` 返回的旧值在 `width_bytes < 8` 时按
  `MemAttrs.flags.SIGNED` 做符号扩展（1）或零扩展（0）到 I64；`width_bytes=8`
  原样返回；`g.sc` 忽略 `SIGNED`。前端按 guest ISA 语义设置（例如 RISC-V
  `*.w` 返回符号扩展，AArch64 W 原子返回零扩展）。
- 访存 op 的 `MAY_FAULT`/`MAY_EXIT` 效果见 §3。

### 2.8 原子操作枚举（`atomic_op`）

| 值 | 操作 | 值 | 操作 |
|---:|---|---:|---|
| 0 | `ADD` | 5 | `MIN_U` |
| 1 | `AND` | 6 | `MAX_S` |
| 2 | `OR` | 7 | `MAX_U` |
| 3 | `XOR` | 8 | `XCHG` |
| 4 | `MIN_S` | 9..255 | 保留 |

## 3. 效果元数据（`Effect`）

每个 op 的 effect 是其语义的固定集合；`call_helper` 由对应
`HelperDescriptor` 声明 OR 得到。位定义：

| 位 | 名称 | 含义 |
|---:|---|---|
| `0x0001` | `PURE` | 只依赖输入、无副作用；可 DCE/CSE/GVN |
| `0x0002` | `READ_MEM` | 读 guest 内存 |
| `0x0004` | `WRITE_MEM` | 写 guest 内存 |
| `0x0008` | `MAY_FAULT` | 可能产生 guest fault/slow exit |
| `0x0010` | `MAY_EXIT` | 可能离开当前 Region（侧退出/慢路径/安全点/陷阱） |
| `0x0020` | `READ_STATE` | 读 GuestState slot |
| `0x0040` | `WRITE_STATE` | 写 GuestState slot |
| `0x0080` | `ORDER_MEM` | 访存序/fence 语义 |
| `0x0100` | `CONTROL` | 终结符/控制流 |
| `0x0200` | `RETIRE` | 退休计数/伪时间 |
| `0x0400` | `SAFEPOINT` | 安全点屏障 |
| `0x0800` | `CALL` | 调用 helper |

固定效果约定（未列出的 op 默认 `PURE`）：

- `Const`/`i.*`/`select`/`cond.*`（非 `state` 访问）为 `PURE`。
- `state.load` = `READ_STATE`；`state.store` = `WRITE_STATE`。
- `g.load`/`g.lr`/`g.fetch` = `READ_MEM | MAY_FAULT | MAY_EXIT`；
  `g.store`/`g.sc` = `WRITE_MEM | MAY_FAULT | MAY_EXIT`；
  `g.atomic_rmw` = `READ_MEM | WRITE_MEM | MAY_FAULT | MAY_EXIT | ORDER_MEM`；
  `g.lr` 另含 `ORDER_MEM`；`g.sc` 另含 `ORDER_MEM`；`fence` = `ORDER_MEM`。
- `f.add/sub/mul/div/sqrt/fma/min/max/cmp/conv` =
  `READ_STATE | WRITE_STATE`（读 `FRM`（当 `rm=DYN`）/写 `FFLAGS`）；
  `f.move_bits`/`f.class` = `PURE`；`f.conv` 若 `src_kind==dst_kind==INT` 仍
  按整数转换；具体语义由前端选择正确 op/helper。
- 终结符：`jump`/`brif` = `CONTROL`；`guard`/`side_exit`/`indirect_exit` =
  `CONTROL | MAY_EXIT`；`trap` = `CONTROL | MAY_EXIT | MAY_FAULT`；
  `retire` = `RETIRE`；`safepoint` = `SAFEPOINT | MAY_EXIT`。
- `call_helper`：effect 来自 `HelperDescriptor.effect`（`CALL` 始终置位）；
  `call_helper` 不得被声明为 `PURE` 若其有任一状态/内存/退出效果。
- 优化规则：不得删除/重排 `RETIRE`/`SAFEPOINT` 跨越 exit/可观察点；
  不得把 `WRITE_STATE`/`WRITE_MEM`/`CALL` 移过 exit/safepoint（除非别名/
  effect 分析证明安全且不改变 state map 语义）；`state.load` 不能在无中间
  `WRITE_STATE`/`call_helper` 写状态时被假定不变跨越 safepoint/exit。

## 4. 元数据与 Region 结构

### 4.1 Region 元数据

| 字段 | 类型 | 说明 |
|---|---|---|
| `ir_version` | `u32` | `0x0001_0000` |
| `entry_pc` | `u64` | Region 入口 guest PC |
| `mode_word` | `u64` | `tlb.md` 规范编码 |
| `flags` | `u32` | 保留，v1 MUST 0 |
| `blocks` | `[Block]` | `blocks[0]` 为入口 |
| `exits` | `[ExitMeta]` | `exit_id` 为索引；连续 0..exit_count-1 |
| `dirty_slots` | `[u16]` | 静态写槽集合：所有 `state.store` 与 stateful helper 声明写槽的并集（helper 声明 `ALL` 时按 `GuestLayout` 全部可写槽）；排序去重 |

`Block`：`block_id`（等于数组索引，0 入口）、`params: [Ty]`、
`source_pc_begin: u64`、`source_pc_end: u64`、`ops: [Op]`（最后一项必须是
终结符）、`guest_pc` 元数据。

`Op`：`opcode: u16`、`result: Option<(ValueId, Ty)>`、`operands:
[ValueId]`、`attrs`（opcode-specific）、`guest_pc: Option<u64>`。带有
`MAY_FAULT`/`MAY_EXIT` 的 op、`retire`、`safepoint` 以及 `trap` MUST 带
`guest_pc`；`g.*` 的 `guest_pc` 与 `MemAttrs.guest_pc` MUST 一致。

`ExitMeta`：

| 字段 | 类型 | 说明 |
|---|---|---|
| `exit_id` | `u32` | 等于表索引 |
| `kind` | `u8` | `abi.md` §5.1 的 `ExitKind` |
| `flags` | `u8` | bit0 `FULL_WRITEBACK`，bit1 `HAS_STATE_MAP`，bit2 `FAULT`，bit3 `SLOW_STUB`，其余保留 0（与 `abi.md` §5.3 一致） |
| `guest_pc` | `u64` | 退出/故障 PC（侧退出 target 或触发指令 PC） |
| `target_pc` | `u64` | 静态目标 PC（NORMAL/SIDE/SLOW 等）；动态目标（INDIRECT）为 0 |
| `state_map` | `[StateMapEntry]` | 8 字节逻辑结构 `entry = { slot_id: u16, flags: u8 = 0, reserved: u8 = 0, value_id: u32 }`（与 `abi.md` §5.4 一致）；按 `slot_id` 升序、唯一 |

- `state_map` 的 `value_id` MUST 是该退出点可用的 SSA 值，类型 MUST 与
  `GuestLayout` 中 slot 类型一致。
- 若 `ExitMeta.flags & FULL_WRITEBACK != 0`，`state_map` MUST 为空；退出时
  按 `abi.md` §5 用 `dirty_slots` + `ALWAYS_WRITE` 槽全量写回。
- 若未设 `FULL_WRITEBACK`，本 Region 写过的每个 `ALWAYS_WRITE` 槽 MUST 在
  每个 exit 的 `state_map` 中出现（`CORE_PC` 除外，见 `abi.md` §5.5 由
  退出桩从 `ExitInfo.guest_pc` 统一写入）。
- `guard` 的退出点 `kind` MUST 为 `SIDE` 或 `SLOW`；`side_exit` 不得用
  TRAP/INDIRECT；`trap` MUST 用 TRAP；`indirect_exit` MUST 用 INDIRECT；
  `safepoint` MUST 用 `SAFEPOINT` 或 `SLOW`。

### 4.2 `call_helper` 与 HelperDescriptor

`call_helper` 的 `helper_id` 索引当前 CPU profile 的 helper 表；表版本为
`VCONTRACT_HELPER_TABLE_VERSION`，AOT key 包含 helper 表 canonical hash。
`HelperDescriptor` 字段（逻辑 schema）：

```
HelperDescriptor {
  helper_id: u32,
  flags: u16,          // bit0 PURE, bit1 STATEFUL, bit2 MAY_FAULT, bit3 MAY_EXIT,
                       // bit4 READ_MEM, bit5 WRITE_MEM, bit6 ORDER_MEM
  param_count: u8,
  param_types: [u8],   // Ty 值
  ret_type: u8,        // Ty 值或 0=void
  read_slots: SlotSet, // 精确 slot 列表或 ALL
  write_slots: SlotSet,
  entry: *const u8,    // 运行时地址；不进入 AOT key
  abi_version: u32,    // 0x0001_0000
}
```

`SlotSet = { kind: u8 /* 0=EMPTY,1=LIST,2=ALL */, reserved: u8, count: u16,
slots: [u16] }`（排序去重）。helper 调用约定见 `abi.md` §7。verifier 检查
操作数数量/类型匹配 `param_types`，结果类型匹配 `ret_type`，effect 与
`opcode` 的 `CALL` 合并后一致。

## 5. Verifier 规则

Verifier 接收 `Region` + `GuestLayout` + `HelperTable`，任一违反 MUST 以
稳定错误码拒绝（不得进入 T0/T1/T2）：

| 错误码 | 触发条件 |
|---|---|
| `E_VERSION` | `ir_version != VCONTRACT_IR_VERSION` |
| `E_TYPE` | 操作数/结果类型不匹配、非法类型、`ty=INVALID` |
| `E_DOMINANCE` | 使用未定义/不支配的 SSA 值 |
| `E_CFG` | 非单入口、不可达 block、缺/多终结符、终结符后还有 op、块参数数量/类型不匹配 |
| `E_EXIT` | `exit_id` 越界/kind 不匹配/exit 表不连续/重复 id |
| `E_STATE_MAP` | 违反 `abi.md` §5.4 的 IR StateMapEntry schema（slot 不存在/类型不匹配/重复/非升序/保留位非 0/值不可用）；`FULL_WRITEBACK` 与非空 map 冲突；`ALWAYS_WRITE` 写槽未物化 |
| `E_SLOT` | `state.*` slot 不存在/不可写/类型不匹配 |
| `E_HELPER` | helper_id 未定义/签名或 effect 不匹配 |
| `E_MEM_ATTR` | width/align/order/flags/guest_pc 非法或缺失 |
| `E_OPCODE` | 未定义/保留 opcode |
| `E_EFFECT` | effect 元数据与 opcode/helper 固定规则不一致 |
| `E_PC` | 缺必需 guest_pc 或与 `MemAttrs.guest_pc` 不一致 |
| `E_RETIRE` | 缺 retire、n=0、retire 在终止路径外/跨越 safepoint 非法 |
| `E_FULL_WRITEBACK` | full-writeback 区域缺 `dirty_slots` 或含不可写 slot |

## 6. T0 语义参考与 tier 不变性

- **T0** 按上述 op 语义直接解释 IR：维护精确的 `GuestState`、退休计数、
  伪时间（1 条退休指令 = 1 模拟 ns）、`FFLAGS/FRM`、fault/exit 状态；所有
  内存访问走 `MemoryOps`/MemBus 慢路径或合法快路径，fault 时按
  `ExitInfo`/`ExitMeta` 精确交付。
- T0 是语义参考；T1/T2/AOT MUST 在相同 guest 状态/输入下产生相同的
  `GuestState`、退休计数、校验和、canonical 事件和 replay 结果（架构
  §6.4/§10.3 tier 不变性）。
- 优化不得改变 exit state map 的可观察物化结果；不得因为宿主求值顺序而
  改变 `MAY_FAULT`/`retire`/`safepoint` 的顺序或 PC。
- T0 必须支持所有 verifier 接受的 IR；遇到未实现的合法 op/属性 MUST 明确
  fail-stop（不得静默降级为错误语义）。

## 7. 文本 dump 规范（调试/测试）

Verifier 通过后可输出规范化文本 dump（便于测试/差分，不要求作为 AOT 输入
格式）：

```text
region entry_pc=0x80000000 mode=0x00000000 version=0x00010000 {
block0 (params=[]):
  v0 = const ty=I64 imm=0x0000000000000001
  v1 = state.load slot=0x0001 -> I64
  retire n=1 guest_pc=0x80000004
  brif v0, block1(), block2()
block1 (params=[]):
  side_exit exit=0
block2 (params=[]):
  side_exit exit=1
}
exit0 kind=NORMAL flags=0x0 guest_pc=0x80000004 target=0x80000004 state_map=[]
exit1 kind=SIDE flags=0x0 guest_pc=0x80000008 target=0x80000008 state_map=[]
```

规则：每行一条 op；值以 `v<id>`；常量/PC/模式用 `0x` 十六进制小写；block
按索引顺序；exit 按 id 顺序；`-> Ty` 仅结果存在时输出；属性按本契约字段
顺序输出。dump 文本不参与 AOT key，不要求字节级稳定（语义信息必须完整）。
