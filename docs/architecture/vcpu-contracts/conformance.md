# vCPU 契约 Conformance 与测试向量规范 v1

> 状态：S0.1 契约冻结稿 v1（待评审） · 2026-12-26
>
> 本文件定义 S0.1 冻结的机器可读测试向量格式、覆盖矩阵和 S0 门禁。
> 依据：[`README.md`](README.md) 及本目录其余契约文档。

## 1. 范围与门禁

- **S0.1（当前）**：冻结契约文档 + `vectors/*.json` 测试向量。S0.1 不要求
  可运行 Rust 套件；验收 = 文档评审通过 + `./run.sh status check` +
  所有向量 JSON 可解析且被 `vectors/conformance_manifest.json` 覆盖。
- **S0.2**：创建 `foundation/rhetsim-vcpu` 骨架时实现可执行
  `vcpu-abi-conformance` 测试套件，加载本目录全部向量并逐项执行；任何
  vector 失败/跳过即 S0 门禁失败。S0.2 同时实现 Rust 类型布局的编译期
  断言（`size_of`/`offset_of`）并与向量期望常量交叉校验。
- 向量是**规范的一部分**：修正期望值需提升契约 major 或新增向量覆盖，
  不得静默修改既有向量；`schema` 版本为 `vcpu-conformance-v1`。
- 向量只覆盖契约的确定性字段编码/位域/规则表/算法；具体 JIT 指令发射
  字节级差分、T0↔T1↔T2 对拍、ISA/difftest/boot 仍按架构 §8.3/§10.3
  由各阶段门禁执行。

## 2. 向量文件格式

每个文件：

```json
{
  "schema": "vcpu-conformance-v1",
  "contract": "tlb",
  "version": "0x00010000",
  "vectors": [
    {
      "id": "MODE-RV-001",
      "spec": "tlb.md#1.1",
      "op": "mode_word.encode",
      "input": { "...": "..." },
      "expect": { "...": "..." }
    }
  ]
}
```

- `id` 全局唯一（文件间也不得重复）；`spec` 指向契约文档小节。
- JSON 表示约定：
  - 64 位整数（u64/i64 位模式）统一用 **`0x` 小写十六进制字符串**（如
    `"0x0000000000001000"`），避免 JSON number 精度丢失；
  - ≤32 位无符号整数可用 JSON number；布尔用 `true/false`；枚举名用
    string；字节串/二进制用 `0x` 前缀的小写连续 hex 字符串（长度必须
    匹配固定结构）；
  - 结构表用对象/数组；数组顺序即契约规定的 canonical 顺序。
- 每个 `op` 的输入/期望字段在 §4 定义；未识别的 op/schema/字段 MUST 使
  S0.2 套件失败，不得宽松忽略。

## 3. 向量文件与覆盖矩阵

| 文件 | contract | 覆盖 |
|---|---|---|
| `vectors/conformance_manifest.json` | manifest | 文件清单与 op 索引（自身不含测试用例） |
| `vectors/ir_opcodes.json` | ir | opcode ID/名称/类别/effect 表、类型/谓词/枚举常量 |
| `vectors/mode_word.json` | tlb | RISC-V / AArch64 / 合成 ISA 的 `mode_word.encode` / `validate` |
| `vectors/fast_tlb.json` | tlb | FastTlbEntry encode/decode、索引/匹配、fill flags/无效哨兵 |
| `vectors/flush_matrix.json` | tlb | §4 失效事件 × TLB/区域/链/代码缓存/反向索引/epoch 动作表 |
| `vectors/code_page_index.json` | tlb | 代码页反向索引插入/查询/SMC 失效/移除/重建场景 |
| `vectors/abi.json` | abi | GuestLayout canonical bytes/hash + 校验、ExitInfo/ExitEntry/CompiledStateMapEntry 编码、state map 物化、HelperContext 偏移 |
| `vectors/host_backend.json` | host-backend | CompiledRegionHeader 字段偏移/大小、PatchSlotDesc/EntryTarget 编码/常量 |
| `vectors/platform_hints.json` | platform-hints | PlatformHints canonical bytes/SHA-256 与非法输入校验 |

S0.2 套件还必须覆盖契约中不依赖向量字节的规则（例如 verifier 全错误码、
HostBackend 功能测试、T0/T1 对拍）；向量的通过是 S0 门禁的**必要条件**。

## 4. 操作（`op`）定义

### 4.1 `opcode_table`

- 输入：`{}`。
- 期望：`{ "opcodes": [ { "value": 1, "name": "const", "category":
  "integer", "effects": ["PURE"] }, ... ], "types": [...], "predicates":
  [...], "atomic_ops": [...], "effects": { "PURE": 1, ... } }`。
- S0.2 用编译期枚举/表与期望逐项比较；顺序按 `value` 升序；`ir.md` §2/§3
  未列出的值不得出现在期望中。

### 4.2 `mode_word.encode` / `mode_word.validate`

- `encode` 输入：

  ```json
  { "isa": "riscv" | "aarch64" | "synthetic",
    "priv": 0..3, "mmu_mode": 0..63, "world": 0..2,
    "pmp_or_checker": 0|1, "asid_valid": 0|1, "asid": 0..65535,
    "space_sel": 0..7, "world_id": 0..255,
    "perm_flags": { "sum": bool, "mxr": bool, "mprv": bool,
                    "reserved_bits": 0 } |
                  { "pan": bool, "uao": bool, "epan": bool,
                    "reserved_bits": 0 } |
                  { "raw": 0..15 } }
  ```

  期望：`{ "word": "0x..." }`；非法组合返回 `{ "error": "<reason>" }`。
  `reserved_bits` 可选（默认 0）；非 0 -> `bad_perm_flags`。合法错误名冻结为：
  `"bad_priv"`, `"bad_mmu_mode"`, `"bad_world"`, `"bad_asid"`,
  `"bad_space_sel"`, `"bad_perm_flags"`, `"reserved_bits"`。
- `validate` 输入：`{ "isa": "riscv" | "aarch64" | "synthetic",
  "word": "0x..." }`；期望：`{ "valid": true }` 或
  `{ "valid": false, "reason": "<reason>" }`。`reason` 取上述冻结错误名
  之一（`reserved_bits` 表示 bits 44..63 非 0；其余语义按 `tlb.md` §1）；
  **reason 是规范字段，套件与向量断言精确字符串，不再留待实现对齐**。

### 4.3 Fast TLB 操作

- `fast_tlb.encode` 输入：

  ```json
  { "tag": "0x...", "ctx": "0x...", "addend": "0x...",
    "valid": bool, "allow_load": bool, "allow_store": bool,
    "allow_fetch": bool, "atomic_allowed": bool,
    "unaligned_fast_allowed": bool, "read_only_rom": bool,
    "page_size": "4k", "epoch_lo32": 0..4294967295 }
  ```

  v1 只接受 `"page_size": "4k"`；其他值返回 `{ "error":
  "unsupported_page_size" }`（超页留待后续版本）。期望：
  `{ "flags": "0x...", "bytes": "0x..."（32 字节 hex）}`；
  `fast_tlb.decode` 为其逆操作（输入 `bytes`，期望
  `{"tag":"0x...","ctx":"0x...","addend":"0x...","flags":"0x...",
  "valid":bool}`，保留位/非 4K PAGE_SIZE 非 0 时 `valid=false`）。
- `fast_tlb.match` 输入（v1 固定 4K；`ALLOW_*` 权限位由 fill 约束，快路径
  不检查）：

  ```json
  { "entry": {"tag":"0x...","ctx":"0x...","addend":"0x...","flags":"0x..."},
    "va": "0x...", "mem_ctx": "0x...",
    "size": 1|2|4|8|16, "aligned": bool, "atomic": bool }
  ```

  期望：`{ "hit": bool, "host_addr": "0x..."（hit 时）,
  "slow_reason": "invalid"|"ctx"|"tag"|"cross_page"|"unaligned"|"atomic"
  （miss 时）}`；原因严格按 `tlb.md` §2.2 检查顺序给出，无 `permission`
  slow_reason。
- `fast_tlb.index`：输入 `{ "va": "0x...", "n_entries": N }`，期望
  `{ "index": idx }`（`idx = (va >> 12) & (N-1)`）。
- fill 校验规则（`tlb.md` §2.3，含 store TLB 不填代码页）、权限 fill 约束、
  `code_page_added` 发布协议（`tlb.md` §5.2）由 S0.2 直接单元测试/协议测试
  逐条覆盖，不单独定义 JSON 向量 op。

### 4.4 `flush_matrix.event`

输入：`{ "event": "<tlb.md §4 事件名>", "scope": "all"|"addr" }`；
期望：

```json
{ "load_tlb": "ALL"|"ADDR"|"GUARDED"|"KEEP",
  "store_tlb": "...", "fetch_tlb": "...",
  "regions": "ALL"|"ADDR"|"GUARDED"|"KEEP",
  "links_ic": "ALL"|"ADDR"|"GUARDED"|"KEEP",
  "code_cache": "KEEP"|"RETAIN_UNREACHABLE"|"VALIDATE",
  "reverse_index": "KEEP"|"REBUILD"|"UPDATE",
  "epoch": "NONE"|"BUMP" }
```

事件名与期望取自 `tlb.md` §4 矩阵（`scope` 仅说明 addr/all 变体；向量中
`event` 使用矩阵的规范事件名，例如 `sfence_vma_addr`、
`translation_context_change`、`smc_guest_store` 等）。具体实现允许比最小
动作更保守（例如 `ADDR` 实现为 `ALL`），但套件断言最小语义动作。

### 4.5 `code_page_index.scenario`

输入：

```json
{ "steps": [
  { "action": "insert", "region_id": "0x...", "region_generation": "0x...",
    "pages": [ {"world_tag": 0, "pa_page": "0x..."} ] },
  { "action": "lookup", "world_tag": 0, "pa_page": "0x..." },
  { "action": "smc_store", "world_tag": 0, "pa_page": "0x..." },
  { "action": "remove", "region_id": "0x..." },
  { "action": "rebuild", "regions": [ ... surviving ... ] }
] }
```

期望：`{ "step_results": [ ... ] }`，每个 step 一个结果对象：
`insert -> {"ok":true}`，`lookup -> {"regions":[按 region_id 升序]}`，
`smc_store -> {"invalidated":[按 region_id 升序],"code_page":bool}`（该
step 同时把受影响 region 从索引移除，模拟完整 SMC 失效），
`remove -> {"removed":bool}`，`rebuild -> {"ok":true}`（用 `regions` 重置
索引）。语义按 `tlb.md` §5。

### 4.6 ABI 操作

- `guest_layout.hash` 输入：`{ "isa_id": 3, "state_size": 48,
  "state_align": 8, "slots": [ {slot_id, alias_of, offset, width, ty, flags,
  dirty_policy}, ... ] }`（slots 按 slot_id 升序；`flags`/`dirty_policy` 用
  十进制位值）。期望：`{ "bytes": "0x...", "hash": "0x...（64 位 hex）" }`；
  canonical 字节与 SHA-256 按 `abi.md` §3.2。
- `guest_layout.validate`：输入同结构或含违规；期望 `{ "valid": bool,
  "rule": "overlap"|"misaligned"|"bad_alias"|"reserved_bits"|
  "bad_slot_id"|"bad_type"|"size"|"bad_isa"|"missing_core" }`（`valid=true`
  时无 rule）；校验必须检查 `isa_id ∈ {1,2,3}`、核心槽 `0x0001..0x0004`
  存在且类型/必需 flags 符合 `abi.md` §4.1。
- `exit_info.encode` / `exit_entry.encode` / `compiled_state_map_entry.encode`
  / `patch_slot.descriptor.encode` / `entry_target.encode`：输入字段对象
  （字段值按 `abi.md` §5、`host-backend-hints.md` §1.1/§2.2；64 位值用
  hex string），期望 `{ "bytes": "0x..." }`，字节长度分别 64/48/16/16/32；
  保留字段默认 0。
- `helper_context.layout`：输入 `{}`，期望字段名→`{"offset": n, "size": n}`
  与 `{ "size": 128, "align": 16 }`（`abi.md` §7 表）。
- `compiled_region_header.layout`：输入 `{}`，期望
  `{ "size": 320, "align": 8, "fields": { <name>: {"offset": n, "size": n} } }`
  （`host-backend-hints.md` §2.1 表）。
- `compiled_region_header.encode`：输入 `CompiledRegionHeader` 各字段对象
  （hash 为 `"0x..."` 32 字节 hex），期望 `{ "bytes": "0x..." }`（320 字节
  little-endian，按 §2.1 字段顺序/偏移）。
- `helper_table.hash` 输入：`{ "helpers": [ { "helper_id": 0,
  "flags": 1, "param_count": 2, "ret_type": 4, "param_types": [4,4],
  "read_slots": {"kind": "EMPTY"|"LIST"|"ALL", "slots": [2,...]},
  "write_slots": {...} }, ... ] }`（按 `helper_id` 升序、连续 0..N-1）；
  期望 `{ "bytes": "0x...", "hash": "0x..." }`（canonical 编码与
  SHA-256 按 `abi.md` §6.4；`entry` 指针不参与）。
- `state_map.materialize` 输入：

  ```json
  { "layout_slots": [ {"slot_id": 1, "offset": 0, "width": 8, "ty": 4}, ... ],
    "entries": [ {"slot_id": 1, "source_kind": "GPR"|"VEC"|"STACK",
                  "value": "0x...", "location_index": 0,
                  "location_offset": 0} ],
    "full_writeback": false, "dirty_slots": [...],
    "dirty_values": [ {"slot_id": 2, "value": "0x..."} ],
    "initial_state": "0x...（state_size 字节）" }
  ```

  期望：`{ "writes": [ {"slot_id": 1, "offset": 0, "width": 8,
  "value": "0x..."} ], "final_state": "0x..." }`；`writes` 按 entries 数组
  顺序（entries 已按 slot_id 升序）；`full_writeback=false` 时使用
  `entries`，`full_writeback=true` 时 `entries` 必须为空并使用
  `dirty_values`（按 `dirty_slots` 顺序）；`final_state` 为在
  `initial_state` 上应用 `writes` 后的字节；该 op 只测试写槽部分，不含
  PC/ExitInfo（PC 由 exit stub 单独测试）。

### 4.7 平台/Hints 操作

- `platform_hints.encode_hash` 输入：

  ```json
  { "flags": 5, "hints_revision": "0x...", "hart_count": 1,
    "protection_flags": 5,
    "ram": [ {"base_pa":"0x...","size":"0x...","flags":1,
              "max_granule_log2":12}, ... ],
    "mmio": [ {"base_pa":"0x...","size":"0x...","width_mask":15,
               "flags":15,"component_id":0}, ... ],
    "irq": [ {"irq_id":0,"target_hart":0,"flags":1}, ... ] }
  ```

  位掩码/标志为十进制数（按 `host-backend-hints.md` §4.1 位定义）；期望：
  `{ "bytes": "0x...", "hash": "0x...（SHA-256 hex）" }`；字段编码与
  canonical 排序按 `host-backend-hints.md` §4.1。`encode_hash` 输入 MUST 已
  按 canonical 排序且合法；未排序/非法输入由 `platform_hints.validate`
  以 `order`/对应 rule 拒绝（编码器不得静默重排后哈希）。
- `platform_hints.validate`：输入同上或含违规；期望 `{ "valid": bool,
  "rule": "overlap"|"order"|"bad_size"|"bad_width_mask"|"bad_hart"|
  "reserved_bits"|"bad_granule"|"bad_flags"|"bad_scope_flags" }`；
  `bad_scope_flags` 覆盖 header flags 冲突（`DETERMINISTIC`/`FREE_RUNNING`
  未恰一置位、`SINGLE_HART_EXCLUSIVE` 但 `hart_count != 1`）。

## 5. S0.2 套件行为

- 位于 `foundation/rhetsim-vcpu` 或 `tests/` 下的 conformance 入口读取
  `vectors/conformance_manifest.json` → 逐文件/逐 vector 执行；输出每个
  vector 的 PASS/FAIL 与契约位置；任何失败返回非零退出码。
- 同时以 Rust `const`/`static_assertions` 校验所有固定大小/偏移/枚举值与
  向量清单一致；与向量冲突时以契约文档 + 向量为准并先修正契约版本流程。
- `cargo test -p rhetsim-vcpu --test vcpu-abi-conformance`（或等价入口）作为
  S0 门禁命令；具体 crate/测试目标名在 S0.2 落地时写入模拟器测试文档。
