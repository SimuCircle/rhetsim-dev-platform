# vCPU 宿主后端与 PlatformHints 契约 v1

> 状态：S0.1 契约冻结稿 v1（待评审） · 2026-12-26
>
> 依据：[`../vcpu-execution-architecture.md`](../vcpu-execution-architecture.md)
> §4.5、§6.2、§8.2、§9。版本：
> `VCONTRACT_BACKEND_ABI_VERSION = VCONTRACT_PLATFORM_HINTS_VERSION =
> 0x0001_0000`。
>
> 本契约冻结 `HostBackend` trait / 编译产物元数据 / patch slot / PC map /
> AOT 序列化布局，以及 `PlatformHints` 类型、canonical 编码、哈希与校验/回退
> 规则。IR 语义见 [`ir.md`](ir.md)，GuestState/exit/state map 见
> [`abi.md`](abi.md)，TLB/code page index 见 [`tlb.md`](tlb.md)。

## 1. HostBackend 接口

`rhetsim-vcpu` 引擎按后端泛型单态化（架构 A4）；后端 MUST NOT 引用 guest ISA
类型，只消费共享 IR/ABI 元数据。

```rust
pub trait HostBackend {
    fn backend_id(&self) -> u32;             // 1=x86_64, 2=aarch64
    fn abi_version(&self) -> u32;            // 0x0001_0000
    fn capabilities(&self) -> BackendCapabilities;

    fn compile_region(
        &mut self,
        request: &CompileRequest,
        ir: &Region,
    ) -> Result<CompiledRegion, BackendError>;

    fn patch_slot(
        &mut self,
        region: &CompiledRegion,
        patch_id: u32,
        target: Option<EntryTarget>,
    ) -> Result<(), BackendError>;

    fn patch_ic(
        &mut self,
        region: &CompiledRegion,
        ic_id: u32,
        way: u8,
        target: Option<EntryTarget>,
    ) -> Result<(), BackendError>;

    fn flush_instruction_cache(&mut self, range: Option<CodeRange>);

    // dev/调试用途，可返回 BackendError::Unsupported
    fn disassemble(&self, code: &[u8], base_offset: u32) -> Result<String, BackendError>;

    // T3/AOT 可选能力；v1 若不支持 MUST 返回 BackendError::Unsupported
    fn serialize_region(&self, region: &CompiledRegion) -> Result<Vec<u8>, BackendError>;
    fn deserialize_region(
        &mut self,
        bytes: &[u8],
        request: &CompileRequest,
    ) -> Result<CompiledRegion, BackendError>;
}
```

### 1.1 类型

```rust
pub struct EntryTarget {
    pub region_id: u64,
    pub entry_ptr: u64,      // 宿主可执行地址
    pub generation: u64,     // 目标区域代次
    pub mode_word: u64,      // 目标 region 的规范 mode_word
}

pub struct CodeRange { pub offset: u32, pub len: u32 }

pub struct CompileRequest {
    pub ir_version: u32,                 // 0x0001_0000
    pub abi_version: u32,                // 0x0001_0000
    pub guest_isa_id: u16,               // 1=RISC-V,2=AArch64,3=Synthetic
    pub guest_profile_id: u16,           // 0=UNSPECIFIED；非 0 由 S1/S5 profile 契约分配
    pub guest_profile_hash: [u8; 32],    // profile 描述 SHA-256；0 时必须全 0
    pub guest_layout_version: u32,
    pub guest_layout_hash: [u8; 32],
    pub guest_code_hash: [u8; 32],       // region 覆盖 guest 代码字节的 SHA-256
    pub tlb_layout_version: u32,         // 0x0001_0000
    pub tlb_entries_per_table: u32,      // N，见 tlb.md §3
    pub platform_hints_version: u32,
    pub platform_hints_hash: [u8; 32],
    pub platform_hints_revision: u64,
    pub helper_table_version: u32,
    pub helper_table_hash: [u8; 32],
    pub tier: u8,                        // 1=T1, 2=T2（AOT 复用同一编译产物）
    pub mode_word: u64,
    pub entry_pc: u64,
    pub flags: u32,                      // bit0=debug/observability；其余保留 0
}

pub struct BackendCapabilities {
    pub host_arch: u8,                   // 1=x86_64, 2=aarch64
    pub host_abi_version: u32,           // 0x0001_0000
    pub gpr_count: u8,
    pub vector_reg_count: u8,
    pub max_atomic_bytes: u8,            // 1/2/4/8/16；无原子能力可 0
    pub unaligned_native: u8,            // 0/1
    pub host_features: u64,              // bitmask，见 §1.2
    pub page_size: u32,
    pub flags: u32,                      // bit0=支持硬件标志融合；其余保留 0
}
```

### 1.2 `host_features` 位（AOT key/变体的一部分）

| 位 | 名称 | 位 | 名称 |
|---:|---|---:|---|
| 0 | `SSE2` | 5 | `AES` |
| 1 | `AVX` | 6 | `SHA` |
| 2 | `AVX2` | 7 | `PCLMUL` |
| 3 | `BMI1` | 8 | `LSE`（aarch64） |
| 4 | `BMI2` | 9..63 | 保留（MUST 0） |

T1 生成代码只使用 §8.2 T1 子集（不发射 SSE/AVX），`host_features` 仍作为
AOT/后端变体 key 记录实际宿主能力；T2 的每个特性变体（§8.2 分族）必须按
实际 `host_features` 校验。

### 1.3 后端行为约束

- `compile_region` 接收已通过 verifier 的 IR；若遇到不支持但合法的 op/属性/
  越界请求，返回 `UnsupportedOpcode`/`UnsupportedFeature`/`InvalidRequest`，
  不得静默生成错误代码；不得执行 guest 代码或修改 GuestState。
- code 内存由后端分配（W^X/双映射）；`CompiledRegion.code_base` 在调用期间
  有效；编译/补丁期间通过可写别名写入，发布前恢复可执行权限；x86_64 I-cache
  一致无需额外操作，aarch64 后端在 `patch_slot`/`patch_ic`/发布后调用
  `flush_instruction_cache`。
- 生成代码遵守 `abi.md` §6 的区域/helper ABI、exit 物化协议与 `ir.md` §6
  tier 语义；必须为每个 exit 生成/引用 `ExitEntry` 与 `state_map` 数据，
  并在入口/安全点检查预算/IRQ/epoch（按共享模板）。
- 后端 MUST 支持 `compile_region` 返回的 `CompiledRegion` 元数据校验接口
  （`validate_region`/加载校验，见 §2）；任何损坏元数据/版本不匹配拒绝。
- `patch_slot`/`patch_ic`：目标 `EntryTarget` 必须由引擎验证
  `target.mode_word == region.header.region_mode_word`、目标 `region_id`
  有效且 `generation` 匹配；后端检查 `patch_id`/`ic_id`/`way` 范围与槽
  kind，按 §3 的原子补丁语义写入；`None` 恢复编译时 fallback。
- 每个后端 MUST 提供契约 conformance 测试（字节级差分 + T0↔T1/T2 对拍，
  架构 §8.2/§8.3）后才能合入；第三方 encoder 仅 dev 对照，不进热路径。

## 2. CompiledRegion 与元数据二进制布局

### 2.1 `CompiledRegionHeader`（320 字节，align 8）

**元数据基址 `meta_base`** = header 起始地址；所有 `*_offset` 字段（除
`entry_offset` 及 code 偏移外）均相对 `meta_base`。所有 section 偏移 MUST
8 字节对齐、位于 `[header_size, meta_size]` 内、互不重叠；count=0 时 offset
MUST 0。Code 基址 `code_base` 单独给出；`entry_offset`/`code_offset`/
`slow_stub_offset`/`exit_stub_offset` 相对 `code_base`。

| 偏移 | 字段 | 类型 | 说明 |
|---:|---|---|---|
| 0 | `magic` | `[u8;4]` | `b"RVCR"` |
| 4 | `header_size` | `u32` | 固定 320 |
| 8 | `abi_version` | `u32` | `0x0001_0000` |
| 12 | `ir_version` | `u32` | `0x0001_0000` |
| 16 | `guest_layout_version` | `u32` | `0x0001_0000` |
| 20 | `host_backend_id` | `u32` | 1=x86_64，2=aarch64 |
| 24 | `host_backend_abi_version` | `u32` | `0x0001_0000` |
| 28 | `flags` | `u32` | bit0 `EXIT_TABLE_PRESENT`，bit1 `PATCH_SLOTS_PRESENT`，bit2 `IC_PRESENT`，bit3 `AOT_SERIALIZABLE`，bit4 `CODE_PAGES_PRESENT`；其余保留 0 |
| 32 | `guest_layout_hash` | `[u8;32]` | 对应 GuestLayout hash |
| 64 | `helper_table_hash` | `[u8;32]` | helper 表 canonical hash |
| 96 | `platform_hints_hash` | `[u8;32]` | PlatformHints `hint_hash` |
| 128 | `host_features` | `u64` | 编译时宿主特性位（§1.2） |
| 136 | `region_entry_pc` | `u64` | Region 入口 PC |
| 144 | `region_mode_word` | `u64` | 入口 `mode_word` |
| 152 | `tlb_layout_version` | `u32` | `0x0001_0000` |
| 156 | `tlb_entries_per_table` | `u32` | N（`tlb.md` §3） |
| 160 | `guest_isa_id` | `u16` | 1/2/3 |
| 162 | `guest_profile_id` | `u16` | 0=UNSPECIFIED；非 0 由 S1/S5 profile 契约分配（见下） |
| 164 | `reserved0` | `u32` | 0 |
| 168 | `platform_hints_revision` | `u64` | PlatformHints revision |
| 176 | `code_size` | `u32` | code 字节数 |
| 180 | `code_align` | `u32` | code 基址对齐（MUST ≥16 的 2 的幂） |
| 184 | `entry_offset` | `u32` | 入口代码偏移（相对 code_base） |
| 188 | `exit_count` | `u32` | ExitEntry 数量 |
| 192 | `exit_table_offset` | `u32` | 相对 meta_base |
| 196 | `state_map_count` | `u32` | CompiledStateMapEntry 数量 |
| 200 | `state_map_offset` | `u32` | 相对 meta_base |
| 204 | `patch_slot_count` | `u32` | PatchSlotDesc 数量 |
| 208 | `patch_slot_offset` | `u32` | 相对 meta_base |
| 212 | `dirty_slot_count` | `u32` | dirty slot 数量（u16 数组） |
| 216 | `dirty_slots_offset` | `u32` | 相对 meta_base |
| 220 | `pc_map_count` | `u32` | PcMapEntry 数量 |
| 224 | `pc_map_offset` | `u32` | 相对 meta_base |
| 228 | `code_page_count` | `u32` | CodePageEntry 数量 |
| 232 | `code_pages_offset` | `u32` | 相对 meta_base |
| 236 | `ic_count` | `u32` | IcDesc 数量 |
| 240 | `ic_offset` | `u32` | 相对 meta_base |
| 244 | `reserved1` | `u32` | 0 |
| 248 | `meta_size` | `u64` | 元数据 blob 总字节数（含 320 字节头） |
| 256 | `guest_code_hash` | `[u8;32]` | guest 代码字节 SHA-256 |
| 288 | `guest_profile_hash` | `[u8;32]` | guest profile 描述 SHA-256（profile_id=0 时全 0） |

**`guest_profile_id` / `guest_profile_hash` v1 规则**：`guest_profile_id=0`
表示 `UNSPECIFIED`（未冻结的通用/早期原型），此时 `guest_profile_hash` MUST
全 0，且 `CompiledRegionHeader.flags.AOT_SERIALIZABLE` MUST NOT 置位，AOT
加载 MUST 拒绝（deserialize 返回 `InvalidMetadata`/`UnsupportedFeature`）。
非 0 profile ID 及其 canonical descriptor/hash 由 S1（RISC-V）与 S5
（AArch64）的 profile 契约冻结；在这些契约冻结前不得把实际 profile 用于
AOT 持久化（S0.1 的 header 编码向量中 `guest_profile_id=1`/任意 hash 仅
用于字节编码测试，不代表真实 profile）。同一 profile ID 的 descriptor
schema 改变必须提升 profile 版本并改变 hash。

### 2.2 Section 格式

- `ExitEntry[exit_count]`：48 字节/项，格式严格按 `abi.md` §5.3，
  `exit_id` 连续从 0 开始且等于数组索引；`FULL_WRITEBACK` 与
  `state_map_len` 冲突见 `abi.md` §5.5。
- `CompiledStateMapEntry[state_map_count]`：16 字节/项（`abi.md` §5.4），
  按 `(exit_id, state_map 顺序)` 连续存储（exit 的 `state_map_offset` 指向
  首项；各 exit 的区间互不重叠、可共享相同 entry 仅当内容等价且 offset
  一致）；slot_id 为 canonical slot。
- `PatchSlotDesc[patch_slot_count]`（16 字节/项）：

  | 偏移 | 字段 | 类型 | 说明 |
  |---:|---|---|---|
  | 0 | `patch_id` | `u32` | 等于数组索引 |
  | 4 | `kind` | `u8` | 1=`JMP_REL32_8`，2=`TARGET_PTR_8`；3..255 保留 |
  | 5 | `flags` | `u8` | v1 MUST 0 |
  | 6 | `reserved` | `u16` | 0 |
  | 8 | `code_offset` | `u32` | 相对 code_base，8 字节对齐，槽 8 字节 |
  | 12 | `reserved2` | `u32` | 0 |

  槽语义见 §3。
- `DirtySlotEntry[dirty_slot_count]`：`u16` 数组（每项 2 字节），按 slot_id
  升序且唯一；对应 `abi.md` 的 dirty slots（canonical slot）。
- `PcMapEntry[pc_map_count]`（16 字节/项）：

  | 偏移 | 字段 | 类型 | 说明 |
  |---:|---|---|---|
  | 0 | `guest_pc` | `u64` | guest PC |
  | 8 | `code_offset` | `u32` | 相对 code_base |
  | 12 | `flags` | `u32` | bit0 `ENTRY`，bit1 `EXIT_TARGET`，bit2 `FAULT_POINT`；其余 0 |

  按 `(guest_pc, code_offset)` 升序、唯一；`ENTRY` 项必须包含
  `region_entry_pc` 且 `code_offset == entry_offset`。
- `CodePageEntry[code_page_count]`（16 字节/项）：

  | 偏移 | 字段 | 类型 | 说明 |
  |---:|---|---|---|
  | 0 | `pa_page` | `u64` | 4K 物理页号（PA>>12，52 位，高位 0） |
  | 8 | `world_tag` | `u16` | `(world_id << 2) | world`（`tlb.md` §5.1） |
  | 10 | `reserved` | `[u8;6]` | 0 |

  按 `(world_tag, pa_page)` 升序、唯一。
- `IcDesc[ic_count]`（16 字节/项）：

  | 偏移 | 字段 | 类型 | 说明 |
  |---:|---|---|---|
  | 0 | `ic_id` | `u32` | 等于索引 |
  | 4 | `way_count` | `u8` | 1..7 |
  | 5 | `flags` | `u8` | v1 MUST 0 |
  | 6 | `reserved` | `u16` | 0 |
  | 8 | `code_offset` | `u32` | IC 数组起点，16 字节对齐 |
  | 12 | `reserved2` | `u32` | 0 |

  way 的表项字节布局由具体后端在 code 段内定义（不在 hot path 由 runtime
  解析）；`patch_ic` 必须按元数据 `ic_id/way_count` 校验并原子更新。

### 2.3 内存对象与序列化 blob

运行时 `CompiledRegion` 至少包含：

```rust
pub struct CompiledRegion {
    pub header: CompiledRegionHeader,
    pub code_base: u64,       // 宿主可执行地址
    pub meta_base: u64,       // 指向 header
    pub entry_ptr: u64,       // = code_base + entry_offset
    pub region_id: u64,       // 引擎分配，不写入 AOT blob
    pub generation: u64,      // 引擎分配，不写入 AOT blob
    // 以下为从 meta blob 解析出的只读 slice/句柄（按 count/offset 校验）
    pub exits: ..., pub state_maps: ..., pub patch_slots: ...,
    pub dirty_slots: ..., pub pc_map: ..., pub code_pages: ..., pub ics: ...,
}
```

T3 序列化 blob（`serialize_region`）布局冻结为：

```text
[ CompiledRegionHeader (320 bytes) ]
[ code section (code_size bytes, zero-padded to code_align) ]
[ metadata blob (meta_size bytes, 从 header 起算；相对偏移仍以 meta_base 为基准) ]
```

`deserialize_region` MUST 校验 magic/version/所有 hash 与 `CompileRequest`
预期一致（`guest_layout`、`guest_profile`、`guest_code`、`helper_table`、
`platform_hints`、`tlb_layout_version`/N、`host_features`、backend id/ABI、
`mode_word`/`entry_pc` 等），校验 header/offset/count/section 不重叠与
对齐；任何不匹配/损坏返回 `BackendError::InvalidMetadata`，不得执行。

## 3. 补丁槽与 IC 更新语义

- `JMP_REL32_8`：8 字节对齐槽，初始/补丁后为 `E9 <rel32> 90 90 90`，
  `rel32 = target.entry_ptr - (code_base + code_offset + 5)`（有符号 32 位）；
  要求目标距离在 rel32 范围内，否则 `patch_slot` 返回 `PatchOutOfRange`。
  更新 MUST 用对齐的 8 字节原子 store 写整个新槽字节（或等价安全序列），
  避免执行线程看到半写的跳转。
- `TARGET_PTR_8`：8 字节对齐槽，存 0=fallback 或目标 `entry_ptr`（宿主
  可执行地址）；更新 MUST 用对齐 8 字节原子 store；执行线程读到非 0 指针
  才直接跳转，读到 0 走 fallback/dispatcher。
- 所有 patch 槽只能由 `HostBackend` 写入；引擎在写前校验目标
  `EntryTarget` 的 `mode_word`/`generation`，失效目标 MUST 清除/回 fallback；
  `None` 恢复编译时 fallback 字节/值。
- `patch_ic`：`ic_id`/`way` 越界返回 `InvalidRequest`；way 项更新必须原子
  （16 字节或后端等价安全序列），写入 `mode_word`/target PC/generation +
  entry；`None` 清空该 way；x86 no-op I-cache，aarch64 后端完成后 flush。
- 代码页 W^X：补丁通过可写别名完成后切回可执行；不允许同时存在可写且可
  执行的代码页；补丁期间若其他 hart 可执行该代码，按引擎 epoch/shootdown
  /安全点协议保证一致性（架构 §6.2/§7.3）。

### 3.1 x86_64 寄存器索引（CompiledStateMapEntry 用）

`source_kind=GPR(1)` 的 `location_index`：`0=RAX,1=RCX,2=RDX,3=RBX,
4=RSP,5=RBP,6=RSI,7=RDI,8=R8,9=R9,10=R10,11=R11,12=R12,13=R13,14=R14,
15=R15`。`source_kind=VEC(2)`：`0..15=XMM0..XMM15`。`source_kind=STACK(3)`：
`location_offset` 相对 `frame_base`（x86_64 为函数序言后的 RBP；后端可
选择不分配 RBP 但 v1 state map 序列化要求 frame_base=RBP，否则
`UnsupportedFeature`）。其他宿主后端在各自实现文档中给出等价映射，不改变
结构格式。

## 4. `PlatformHints` 类型、canonical 编码与哈希

`PlatformHints` 由 realize/scope 绑定根据 manifest/realizer 与组件自声明
能力产生；ISA 无关、类型化、带版本与 hash/revision（架构 §9）。运行时结构
可含宿主后备指针等非规范字段，这些字段 MUST NOT 进入 canonical bytes；
canonical bytes 只含下列字段。

### 4.1 Canonical 布局

`HintsHeader`（40 字节）：

| 偏移 | 字段 | 类型 | 说明 |
|---:|---|---|---|
| 0 | `magic` | `[u8;4]` | `b"VPH1"` |
| 4 | `version` | `u32` | `0x0001_0000` |
| 8 | `header_size` | `u32` | 40 |
| 12 | `flags` | `u32` | bit0 `DETERMINISTIC`，bit1 `FREE_RUNNING`（与 bit0 恰一置位），bit2 `EVIDENCE_ENABLED`，bit3 `TRACE_ENABLED`，bit4 `SINGLE_HART_EXCLUSIVE`（要求 `hart_count==1`）；其余保留 0 |
| 16 | `hints_revision` | `u64` | 单调递增修订号；任何 hint 变化 MUST 递增 |
| 24 | `hart_count` | `u16` | hart 数量（>=1） |
| 26 | `ram_count` | `u16` | RamRegionHint 数量 |
| 28 | `mmio_count` | `u16` | MmioWindowHint 数量 |
| 30 | `irq_count` | `u16` | IrqHint 数量 |
| 32 | `protection_flags` | `u32` | bit0 `PMP_MPU_ACTIVE`，bit1 `SECURE_WORLD`，bit2 `CHECKER_ACTIVE`，bit3 `WATCHPOINTS_ACTIVE`，bit4 `DYNAMIC_MAPPING`，bit5 `DMA_IOMMU`；其余保留 0 |
| 36 | `reserved` | `u32` | 0 |

`RamRegionHint`（32 字节/项）：

| 偏移 | 字段 | 类型 | 说明 |
|---:|---|---|---|
| 0 | `base_pa` | `u64` | 物理基址 |
| 8 | `size` | `u64` | 大小（>0） |
| 16 | `flags` | `u32` | bit0 `DIRECT_ALLOWED`，bit1 `READ_ONLY_ROM`；其余 0 |
| 20 | `max_granule_log2` | `u8` | 4K=12，64K=16，2M=21，1G=30（其他值非法） |
| 21 | `reserved` | `[u8;3]` | 0 |
| 24 | `reserved2` | `u64` | 0 |

`MmioWindowHint`（32 字节/项）：

| 偏移 | 字段 | 类型 | 说明 |
|---:|---|---|---|
| 0 | `base_pa` | `u64` | 物理基址 |
| 8 | `size` | `u64` | 大小（>0） |
| 16 | `width_mask` | `u8` | bit0=1B，bit1=2B，bit2=4B，bit3=8B 合法宽度；bit4..7 0 |
| 17 | `flags` | `u8` | bit0 `FAST_STUB_ALLOWED`，bit1 `THREAD_SAFE`，bit2 `TIME_INDEPENDENT`，bit3 `BOUNDED`，bit4 `OBSERVABLE`（直接桩仍需经观测钩子产生 canonical 事件，不可退化为无观测直接调用）；bit5..7 0 |
| 18 | `reserved` | `u16` | 0 |
| 20 | `component_id` | `u32` | 稳定组件/Unit ID（由平台注册表定义） |
| 24 | `reserved2` | `u64` | 0 |

`IrqHint`（8 字节/项）：

| 偏移 | 字段 | 类型 | 说明 |
|---:|---|---|---|
| 0 | `irq_id` | `u32` | 平台 IRQ 源/线性 ID |
| 4 | `target_hart` | `u16` | 目标 hart 下标（< hart_count） |
| 6 | `flags` | `u16` | bit0 `TIMER`，bit1 `WAKEUP`；其余 0 |

Canonical 排序/约束：

- `ram` 按 `(base_pa, size)` 升序；`mmio` 按 `base_pa` 升序；`irq` 按
  `(irq_id, target_hart)` 升序；数组内不得重复/重叠；**RAM 与 MMIO 之间
  也不得重叠**；区间 `base + size` 不得溢出。
- **header flags 合法组合**：`DETERMINISTIC`（bit0）与 `FREE_RUNNING`
  （bit1）必须恰一置位（同时置位或都不置位 -> `bad_scope_flags`）；
  `SINGLE_HART_EXCLUSIVE`（bit4）置位时要求 `hart_count == 1`（否则
  `bad_scope_flags`）；`hart_count >= 1`；bit5..31 保留 MUST 0
  （`reserved_bits`）。
- `width_mask != 0`（否则 `bad_width_mask`）；size > 0（否则 `bad_size`）；
  `base_pa`/`size` 对齐未强制但 realizer 应按设备实际要求校验；
  `target_hart < hart_count`（否则 `bad_hart`）；`max_granule_log2` 必须
  为 {12,16,21,30}（否则 `bad_granule`）；各结构内保留位/未知 flags 位
  MUST 0（entry flags 非 0 保留位 -> `bad_flags`；header 保留位 ->
  `reserved_bits`）；未按上面 canonical 排序/存在重复 -> `order`；任一
  区间重叠 -> `overlap`。
- `MmioWindowHint.flags` 语义：`FAST_STUB_ALLOWED` 允许平台生成直接桩；
  `THREAD_SAFE`/`TIME_INDEPENDENT`/`BOUNDED` 为直接桩启用前提；
  `OBSERVABLE` 表示设备访问必须产生 canonical 观测事件，即使使用直接桩
  也必须经共享 `MmioOp`/观测钩子，不得变成无事件直接调用。
- `hint_hash = SHA-256(HintsHeader || RamRegionHint[] || MmioWindowHint[] ||
  IrqHint[])`（canonical bytes，不含 hash 字段本身）；`hints_revision` 在
  哈希内。`CompileRequest`/`CompiledRegionHeader` 记录
  `platform_hints_version/hash/revision`；任何变化触发新编译变体与 TLB/
  区域失效（`tlb.md` §4 `protection_or_hints_change`）。
- **canonical 输入要求**：`PlatformHints` builder 负责排序；`encode_hash`
  只接受已 canonical 排序且合法的输入，编码实现 MUST NOT 静默重排后哈希；
  乱序/非法输入由 validator 以 `order`/对应 rule 拒绝。
- **校验失败回退**：realizer/引擎校验不通过时 MUST 拒绝使用 hints、回退
  通用 slow path/关闭无检查变体并记录诊断；不得部分采用不合法的 hint。
- T2 平台特化（MMIO direct stub、ROM 缓存、无检查变体）只能在 hints 有效
  且 guard/epoch 规则满足时启用；超页 TLB 留待 v1 后契约扩展，v1 Fast TLB
  仅 4K 表项（`tlb.md` §2.1）；观测/evidence/trace 开启时按架构 §9 回退
  到带 `MmioOp` 钩子/通用慢路径。
