# vCPU TLB、mode_word 与失效契约 v1

> 状态：S0.1 契约冻结稿 v1（待评审） · 2026-12-26
>
> 依据：[`../vcpu-execution-architecture.md`](../vcpu-execution-architecture.md)
> §5、§6.1、§7.3。版本：`VCONTRACT_TLB_LAYOUT_VERSION = 0x0001_0000`。
> 本契约冻结 `mode_word` 位定义、FastTlbEntry/FastTlbSet 二进制布局、
> 快/慢路径协议、flush/失效矩阵和代码页反向索引协议。

## 1. `mode_word`（64 位 canonical 上下文键）

`mode_word` 是翻译/翻译缓存/Region 入口 key 的规范上下文标记，64 位：

| 位范围 | 字段 | 宽度 | 说明 |
|---|---|---:|---|
| 0..2 | `priv` | 3 | 0=User/EL0，1=Supervisor/EL1，2=Hypervisor/EL2，3=Machine/EL3；4..7 保留 |
| 3..8 | `mmu_mode` | 6 | 翻译模式，值按 ISA 映射（见 §1.1/§1.2）；0=off/bare |
| 9..10 | `world` | 2 | 0=Normal/Non-secure，1=Secure，2=Realm/Confidential，3=保留 |
| 11 | `pmp_or_checker` | 1 | 1=访问/翻译受 PMP/MPU/checker/watchpoint 等保护机制影响 |
| 12 | `asid_valid` | 1 | 1=`asid` 字段有效；0 时 `asid` MUST 0 |
| 13..28 | `asid` | 16 | 16-bit ASID/上下文 ID（RISC-V satp.ASID / AArch64 TTBR.ASID） |
| 29..31 | `space_sel` | 3 | 翻译空间选择：RISC-V 固定 0；AArch64 0=TTBR0，1=TTBR1（其他值保留） |
| 32..39 | `world_id` | 8 | 安全/checker world/domain ID；Normal 世界通常 0 |
| 40..43 | `perm_flags` | 4 | ISA 定义的翻译/权限修饰位（见 §1.1/§1.2） |
| 44..63 | `reserved` | 20 | MUST 0 |

**Canonical 规则**：保留位 MUST 为 0；`asid_valid=0` 时 `asid` MUST 0；
非法 `priv/mmu_mode/world/space_sel` 值 MUST 被验证拒绝；比较按完整 64 位
精确相等。`mode_word` 必须由前端按本节映射生成，不得把未定义位带入。

### 1.1 RISC-V 映射

- `priv`：0=U，1=S，3=M；2 保留（v1 不启用 H 扩展）；4..7 非法。
- `mmu_mode`：0=Bare，1=Sv32，2=Sv39，3=Sv48，4=Sv57；5..63 保留。
- `world`：0=Normal，1=Secure（若安全世界未启用则只允许 0）；2/3 保留。
- `pmp_or_checker`：访问/翻译受任一 PMP 条目或 checker/watchpoint 影响时为
  1；否则 0（由前端按 effective access 计算）。
- `asid_valid`：`mmu_mode != 0` 时为 1；Bare 时为 0。
- `asid`：`mmu_mode != 0` 时取 `satp.ASID`（16 位）；Bare 时为 0。
- `space_sel`：固定 0。
- `world_id`：安全/checker world 的引擎分配 ID；Normal 且无 checker 时为 0。
- `perm_flags`：bit40=SUM，bit41=MXR，bit42=MPRV，bit43=保留 0。
  - 数据访存（load/store/atomic/lr/sc）在 `mstatus.MPRV=1` 时，前端 MUST
    令 `priv` = 有效特权 `mstatus.MPP`，并置 bit42=1；`mode_word` 表示该次
    访问的有效翻译上下文。
  - 取指（fetch）不受 MPRV 影响：`priv`=当前特权，bit42 MUST 0。
- 保留位 44..63 MUST 0。

### 1.2 AArch64 映射

- `priv`：0=EL0，1=EL1，2=EL2，3=EL3（v1 不启用的 EL 由 S5 profile 决定）。
- `mmu_mode`：0=Off，1=EL1_4K，2=EL1_16K，3=EL1_64K，4=EL2_4K，5=EL2_16K，
  6=EL2_64K，7=EL3_4K，8=EL2_EL0_4K（stage1+stage2），9=EL2_EL0_16K，
  10=EL2_EL0_64K；11..63 保留。
- `world`：0=Non-secure，1=Secure，2=Realm，3 保留。
- `pmp_or_checker`：MPU/checker/watchpoint 影响该访问时为 1，否则 0。
- `asid_valid`：`mmu_mode != 0` 时为 1；Off 时为 0。
- `asid`：所选中翻译根（见 `space_sel`）的 TTBR ASID（16 位）；Off 时为 0。
- `space_sel`：EL1 模式下 0=TTBR0，1=TTBR1；其他模式 MUST 0。
- `world_id`：安全/Realm/checker 域 ID；普通 Non-secure 为 0。
- `perm_flags`：bit40=PAN，bit41=UAO，bit42=EPAN，bit43 保留 0。
- 保留位 44..63 MUST 0。

### 1.3 合成第二 ISA（isa_id=3）与保留

- 合成夹具：`mmu_mode` 0=off、1=SYNTH_4K；`priv` 0..3；`space_sel=0`；
  `world/world_id/pmp_or_checker` 按夹具需要置 0/1；其余保留。
- 未列出的 ISA/模式值不得静默接受；扩展 `mmu_mode` 语义需要提升本契约版本。

## 2. FastTlbEntry（32 字节，align 8）

每个 per-hart Fast TLB 表由 `FastTlbEntry` 直接映射数组组成。快路径只做
表项选择 + tag/ctx/valid 比较（及页大小/对齐/原子属性检查）；权限/PMP/
安全世界/MMIO/checker 校验在 fill 时完成，**命中快路径绝不 fault**。

| 偏移 | 字段 | 类型 | 说明 |
|---:|---|---|---|
| 0 | `tag` | `u64` | VA 页号：bits 0..51 = `(va >> 12)` 的规范页号（bits 52..63 MUST 0）；v1 固定为 4K 页号 |
| 8 | `ctx` | `u64` | 完整规范 `mode_word`（§1） |
| 16 | `addend` | `u64` | 宿主地址加数：`host_addr = addend.wrapping_add(va)`；fill 计算并验证无溢出/整页连续 |
| 24 | `flags` | `u64` | 位域见 §2.1 |

无效哨兵：全 0 表项（`flags.VALID=0`）为无效；任何 `VALID=0` 表项不可命中。
清空表项 MUST 把 `flags`（含 VALID）清零，建议整项写 0。

### 2.1 `flags` 位域

| 位范围 | 字段 | 说明 |
|---|---|---|
| 0 | `VALID` | 1=有效 |
| 1 | `ALLOW_LOAD` | 允许普通 load/原子读等读访问；默认/只读 ROM 可置 1 |
| 2 | `ALLOW_STORE` | 允许普通 store/原子写等写访问 |
| 3 | `ALLOW_FETCH` | 允许取指 |
| 4 | `ATOMIC_ALLOWED` | 允许对齐单页原子快路径（宿主原子指令） |
| 5 | `UNALIGNED_FAST_ALLOWED` | 允许单页非对齐标量快路径；为 0 时非对齐访问必须走慢路径 |
| 6 | `READ_ONLY_ROM` | 平台只读 ROM 映射（信息位）；置位时 `ALLOW_STORE` MUST 0 |
| 7..9 | `PAGE_SIZE` | v1 固定 0=4K（shift 12）；1..7 预留给后续版本（v1 表项/fill/校验 MUST 拒绝非 0） |
| 10..15 | 保留 | MUST 0 |
| 16..31 | 保留 | MUST 0 |
| 32..63 | `EPOCH_LO32` | fill 时 `mapping_epoch & 0xFFFF_FFFF` 的快照（仅诊断/慢路径校验；快路径不检查） |

约束：

- 有效表项 MUST 至少置一个 `ALLOW_*`；对应访问类型的表项 MUST 置对应
  `ALLOW_*`（load 表 `ALLOW_LOAD=1`，store 表 `ALLOW_STORE=1`，fetch 表
  `ALLOW_FETCH=1`）。`ALLOW_*` 是表项编码/fill 约束位，**快路径不检查**
  这些位（按访问类型分三张表，权限在 fill 时校验）。
- `ctx` MUST 是合法规范 `mode_word`；`tag` 高 12 位 MUST 0。
- **v1（T1 与 T2）fast TLB 只支持 4K 表项**：`PAGE_SIZE` MUST 0；非 0 表项
  在 v1 视为无效/拒绝。超页（64K/2M/1G）fast TLB 留待后续契约版本单独
  设计独立表/索引；v1 中 guest 页表的大页映射只能按 4K 表项展开填充或走
  慢路径，不得生成超页表项。
- 无效/保留位非 0 的表项 MUST 被 fill/加载校验视为无效或拒绝（S0.2 实现
  必须测试）。

### 2.2 表索引、匹配与快路径规则

对访问类型 `K ∈ {load, store, fetch}`，表大小 `N = entries_per_table`：

```text
idx    = (va >> 12) & (N - 1)
entry  = table[K][idx]
```

命中必须同时满足（检查顺序固定，用于 conformance slow_reason）：

1. `flags.VALID == 1`，且 `flags.PAGE_SIZE == 0`、保留位 10..31 为 0、
   `tag` 高 12 位为 0（否则视为 `invalid`）；
2. `entry.ctx == mem_ctx`（完整 64 位，否则 `ctx`）；
3. `entry.tag == (va >> 12)`（4K 页号精确匹配，否则 `tag`）；
4. 访问字节范围不跨 4K 页：`(va & 0xFFF) + size <= 4096`（否则
   `cross_page`）；
5. 非对齐（`va % size != 0`）时要求 `flags.UNALIGNED_FAST_ALLOWED=1`
   （否则 `unaligned`）；
6. 原子/`g.lr`/`g.sc` 快路径要求对齐且单页且 `flags.ATOMIC_ALLOWED=1`
   （否则 `atomic`）。

**快路径不检查 `ALLOW_*` 权限位**：load/store/fetch 分表，表项仅在 fill
校验通过（含对应 `ALLOW_*` 约束）后写入对应表；权限失败不可能出现在合法
快路径表项中。满足条件后 `host_addr = addend.wrapping_add(va)`，直接执行
宿主 load/store/fetch；**命中路径不得产生 guest fault/异常**，不得调用
helper/回 runtime。任一条件不满足 -> 慢路径（按 `abi.md` 精确状态写回/
ExitInfo 协议）。

### 2.3 Fill 校验规则（慢路径）

只有同时满足以下条件的访问才可填入对应 TLB 表项（否则保持 miss/走慢
路径/交付 guest fault）：

- MMU walk/翻译成功，映射为**普通可缓存直接映射 RAM**（`MemBus` 权威，
  `direct_page_host_addr` 验证整页连续宿主直接映射；`PlatformHints` 允许
  direct）；MMIO/设备/动态映射/IOMMU/DMA/未验证页 MUST NOT 填 fast TLB；
- 整页权限/PMP/MPU/安全世界/checker/watchpoint 校验通过；读取/写入/执行
  权限分别对应 `ALLOW_*`；任一权限不满足不得填对应表；
- **代码页规则**：guest 物理代码页（reverse index 中存在该页）MUST NOT 填入
  **store TLB**；store 慢路径必须查反向索引并走 SMC 协议；load/fetch 可填。
  若物理页原先作为数据页已有 store TLB 表项，之后被编译为代码页，则
  `code_page_added` 事件（§4）MUST 使 store TLB 失效（v1 保守为 ALL），
  发布顺序见 §5.2；
- `ATOMIC_ALLOWED` 仅当整页映射支持宿主原子且页非特殊时才置；
  `UNALIGNED_FAST_ALLOWED` 仅当平台/模式允许该页非对齐标量直接访问；
- v1 只填 4K 表项（`PAGE_SIZE=0`）；guest 页表大页映射可按 4K 展开或走
  慢路径；
- `addend` 计算：`addend = host_page_base - guest_page_base`（wrapping
  计算），其中 `guest_page_base` 是 **VA 页基址**（`(va & !0xFFF)`，不是
  PA），使快路径 `host_addr = addend + va` 落在对应宿主页；fill MUST 验证
  `addend.wrapping_add(guest_page_base) == host_page_base` 且
  `host_page_base + 4096` 不溢出宿主地址空间；否则不得填表；
- fill 写表项时先写 `tag/ctx/addend/flags` 的非 VALID 位，最后写置
  `VALID=1` 的 `flags`；单 hart 自写自读，无需跨 hart 共享锁；T2 多 hart
  只见各自 per-hart 表。

## 3. FastTlbSet（per-hart，64 字节头 + 3 张表）

`HelperContext.tlb_base_ptr` 指向 per-hart `FastTlbSet`（64 字节对齐）：

| 偏移 | 字段 | 类型 | 说明 |
|---:|---|---|---|
| 0 | `version` | `u32` | `0x0001_0000` |
| 4 | `entry_size` | `u32` | 固定 32 |
| 8 | `entries_per_table` | `u32` | N，2 的幂，16..65536；默认 256 |
| 12 | `table_count` | `u32` | 固定 3 |
| 16 | `load_offset` | `u32` | 固定 64 |
| 20 | `store_offset` | `u32` | 固定 `64 + N*32` |
| 24 | `fetch_offset` | `u32` | 固定 `64 + 2*N*32` |
| 28 | `flags` | `u32` | bit0 `DIRECT_ENABLED`；其余保留 0 |
| 32 | `generation` | `u64` | 本 hart 表刷新代次（任意 flush 递增；64 位） |
| 40 | `mapping_epoch` | `u64` | 当前 mapping/hints epoch 快照 |
| 48 | `reserved0` | `u64` | 0 |
| 56 | `reserved1` | `u64` | 0 |

三张表分别为 load/store/fetch 直接映射数组，每项 32 字节、连续布局；
`entries_per_table` 属于 TLB 配置，改变 N/版本 MUST 触发编译代码失效
（`tlb_config_change` 行）并重新编译。表项数组总大小 `N*32*3`；所有访问
由 per-hart 独占所有权保证，无共享锁（MTTCG 每 hart 私有）。

## 4. Flush/失效触发矩阵

动作记号（对矩阵各列）：

| 记号 | 含义 |
|---|---|
| `ALL` | 失效/清空全部相关对象（TLB 清表项并递增 generation；regions/chains/IC 全失效并处理延迟回收） |
| `ADDR` | 失效受影响 VA/ASID/PA 范围的对象；允许保守扩大为 `ALL` |
| `GUARDED` | 不强制立即 flush；由 tag/key 比较保证不会错误命中（`mode_word` 进入 FastTlbEntry.ctx 与 RegionKey）；**T1 实现 MUST 在任何 `mode_word` 上下文变化时 flush 全部三张 TLB 表**，T2 MAY 依赖 tag/ctx 保留表项 |
| `KEEP` | 不变，无需动作 |
| `RETAIN_UNREACHABLE` | 不可变 code cache 条目可留在共享存储中，但当前代次/scope 内 MUST 不可被分派命中；经内容哈希/版本校验后才可复用，旧条目按 epoch/quiesce 回收 |
| `VALIDATE` | snapshot 恢复时仅允许经内容哈希 + layout/ABI/backend/hints 版本校验的 code cache 条目复用，否则丢弃 |
| `REBUILD` | 从存活/新编译区域重建反向索引（或指定受影响范围） |
| `UPDATE` | 按事件更新受影响代码页→区域反向索引 |
| `BUMP` | 递增 mapping/translation epoch；各 hart 在下一次慢路径/exit/safepoint 观察并执行必要 flush；MTTCG 发送 shootdown 请求并延迟释放宿主页 |

| 事件 | TLB (load/store/fetch) | regions | links/IC | code cache | reverse index | epoch |
|---|---|---|---|---|---|---|
| `translation_root_or_format_change`（通用别名；实现按具体 ISA 行执行） | `ALL/ALL/ALL` | `ALL` | `ALL` | `RETAIN_UNREACHABLE` | `REBUILD` | `BUMP` |
| `translation_context_change`（`mode_word` 变化且根/格式未变） | `GUARDED/GUARDED/GUARDED` | `GUARDED` | `GUARDED` | `KEEP` | `KEEP` | `NONE` |
| `priv_world_switch`（MRET/SRET/ERET/异常进出、特权/world 切换，根/格式未变） | `GUARDED/GUARDED/GUARDED` | `GUARDED` | `GUARDED` | `KEEP` | `KEEP` | `NONE` |
| `riscv_satp_root_change`（`satp.PPN` 变化，即使 MODE/ASID 相同） | `ALL/ALL/ALL` | `ALL` | `ALL` | `RETAIN_UNREACHABLE` | `REBUILD` | `BUMP` |
| `aarch64_translation_root_or_format_change`（TTBR0/1、TCR、MAIR、SCTLR 根/格式变化） | `ALL/ALL/ALL` | `ALL` | `ALL` | `RETAIN_UNREACHABLE` | `REBUILD` | `BUMP` |
| `sfence_vma_all` / `tlbi_all`（所有地址/ASID） | `ALL/ALL/ALL` | `ALL` | `ALL` | `RETAIN_UNREACHABLE` | `REBUILD` | `BUMP` |
| `sfence_vma_addr` / `tlbi_va`（指定 VA/ASID） | `ADDR/ADDR/ADDR` | `ADDR` | `ADDR` | `RETAIN_UNREACHABLE`（受影响项） | `REBUILD`（受影响） | `BUMP` |
| `fence_i_all` / `ic_iallu` | `KEEP/KEEP/KEEP` | `ALL` | `ALL` | `RETAIN_UNREACHABLE` | `REBUILD` | `BUMP` |
| `fence_i_addr` / `ic_ivau` | `KEEP/KEEP/KEEP` | `ADDR` | `ADDR` | `RETAIN_UNREACHABLE`（受影响项） | `REBUILD`（受影响） | `BUMP` |
| `smc_guest_store`（guest store 命中物理代码页） | `KEEP/KEEP/KEEP`（store TLB 保证不含代码页） | `ADDR`（覆盖该 PA 页的区域） | `ADDR`（指向这些区域/PC 的槽） | `RETAIN_UNREACHABLE`（受影响项） | `UPDATE` | `BUMP` |
| `code_page_added` / `region_publish`（物理页首次被编译为代码页并发布） | `KEEP/ALL/KEEP`（store TLB 可能已有该 PA 的旧表项；v1 无 PA 反向索引，保守清全部；须所有 hart ack） | `KEEP` | `KEEP` | `KEEP` | `UPDATE` | `BUMP` |
| `protection_or_hints_change`（PMP/MPU/checker/watchpoint/安全世界配置、PlatformHints version/hash、MemBus map/unmap/dynamic、DMA/IOMMU、hotplug） | `ALL/ALL/ALL` | `ALL` | `ALL` | `RETAIN_UNREACHABLE` | `REBUILD` | `BUMP` |
| `snapshot_restore`（派生状态不保存/重建） | `ALL/ALL/ALL` | `ALL` | `ALL` | `VALIDATE` | `REBUILD` | `BUMP` |
| `tlb_config_change`（N/布局/版本变化） | `ALL/ALL/ALL` | `ALL` | `ALL` | `RETAIN_UNREACHABLE` | `REBUILD` | `BUMP` |

补充规则：

- 表中 `translation_root_or_format_change` 是 RISC-V/AArch64 入口事件的
  合并别名；实现按具体 ISA 行执行即可。任何未列出但改变 `mode_word`
  位的状态变化按 `translation_context_change`/`GUARDED` 处理；若变化可能改变
  guest 物理代码页映射，必须升级为 root/format 行（`ALL`）。
- `GUARDED` 对 TLB 的语义要求：FastTlbEntry.ctx 完整 64 位匹配与新
  `mode_word` 必不命中；T1 的刷表策略额外保证不保留旧表项；T2 可保留表项
  命中检查失败自然 miss。对 regions/links 的语义：旧 key 自然不命中。
- `RETAIN_UNREACHABLE`/`VALIDATE` 条目的回收必须等所有 hart 越过当前
  epoch（quiesce/safepoint 确认）后再释放宿主内存/代码页，避免其他 hart
  悬垂跳转；退出槽/IC 更新带代次校验或原子补丁。
- flush 必须在安全点或 per-hart 独占执行上下文中完成；MTTCG 的跨 hart
  shootdown 通过请求 + 安全点 ack 实现，快路径不查 epoch（架构 §5.3）。
- 失效/重建期间不得发布半初始化表项或区域；先使旧对象不可达（generation/
  epoch/标志），再构建新对象并原子发布。
- `code_page_added` 的 store TLB `ALL` 是跨全部 hart 的强制动作：MTTCG 下
  发布者通过 shootdown 请求/安全点 ack（或 quiesce）确认每个活跃 hart 已
  清空 store TLB；完成确认前新 Region MUST NOT 可被分派/执行。

## 5. 代码页反向索引（`CodePageIndex`）

### 5.1 逻辑结构

```text
CodePageKey = { world_tag: u16, pa_page: u64 }
  world_tag = (world_id << 2) | world  // 来自 mode_word，规范化 10 位
  pa_page   = (pa >> 12) & 0x000F_FFFF_FFFF_FFFF  // 4K 物理页号，52 位
ReverseIndexValue = set<RegionRef>
RegionRef = { region_id: u64, region_generation: u64 }
```

- 每个已编译 Region 的物理代码页（4K 粒度）必须在编译发布前登记到该
  索引；一个 Region 覆盖的所有 guest 物理代码页（包括任意页表粒度展开的
  每个 4K 页）都必须登记。`Region` 元数据同时保存
  `code_pages: [CodePageKey]`。
- 实现可用分片哈希/RCU/并发结构，不在 IR/快路径中暴露；查询只发生在
  store 慢路径、编译发布/失效、rebuild 等控制路径。
- 单 Region 代码页数上限建议 `MAX_CODE_PAGES_PER_REGION=1024`；超过上限的
  Region 必须拆分，或标记为 `SMC_WILDCARD` 并进入全量 SMC 失效集合（任何
  SMC store 都失效该 Region）；不得漏登记。

### 5.2 生命周期与协议

1. **编译/发布（固定顺序）**：
   1. 编译读出代码字节并验证页面映射，记录 `code_pages` 与每页
      generation/content 快照；
   2. 把 `code_pages` 全部插入反向索引（带 `region_id/region_generation`）；
      插入后 store 慢路径即可看到候选代码页；
   3. 执行 §4 `code_page_added`：使所有 hart 的 **store TLB 失效（ALL）**
      并等待 ack/quiesce（确定性 scope 立即生效）；
   4. 复核代码页 generation/content 自第 1 步以来未变化；若期间发生 SMC
      写入/失效，丢弃本轮编译并重试（不得发布）；
   5. 原子发布 region 入口/exit 表到共享代码缓存，才允许 dispatcher/IC/
      尾跳分派；顺序必须是“反向索引可见 -> store TLB 全失效并确认 ->
      代码/元数据可见”。
2. **查询/SMC**：guest store 慢路径（store TLB 未命中或代码页写保护）完成
   PA 翻译后，先查 `CodePageIndex(world_tag, pa_page)`：
   - 命中：得到全部受影响 `region_id`；按 §4 `smc_guest_store` 行使这些
     Region 的 exit/links/IC 失效（generation/epoch 递增并通知各 hart），
     必要时对编译发布路径加 SMC 同步（编译步骤 4 的复核会检测到并重试）；
     然后执行写入到 MemBus/RAM，保证新指令字节对后续取指可见；再返回/
     重试访问；
   - 未命中：可按普通慢路径写入；当次/后续写入若命中需保证不出现“编译
     读到旧字节并漏登记”的竞态（编译与 store 慢路径通过 per-scope SMC
     锁或上述 generation 复核协议串行化）。
   - store TLB fill 在看到页面为 code page 时必须拒绝填表；命中 SMC 时
     不得直接写宿主代码内存而不失效。
3. **失效/移除**：Region 被 SMC、SFENCE/FENCE.I、hints/保护变化、缓存回收
   失效时，先标记 Region 不可分派（generation/epoch），再移除/更新反向
   索引条目；等所有 hart quiesce/穿过 epoch 后释放代码内存与元数据；
   `rebuild` 时从存活 Region 的 `code_pages` 重新填充索引。
4. **快照/恢复**：反向索引是派生状态，不写入快照；恢复时清空并按
   `VALIDATE` 通过校验的代码缓存 Region 重建；未恢复的代码条目丢弃。
5. **SMC 与 T0/T1/T2**：T0 的解释取指不缓存字节（只可缓存翻译），SMC
   写后自然读取新字节；T1/T2/AOT 已编译 Region 必须经上述失效协议，
   不得继续执行旧物理代码页上的沉旧代码。

## 6. 一致性/并发（确定性 scope 与 MTTCG）

- 确定性 scope：单宿主线程即时执行矩阵中的失效/重建；`BUMP` 在当前
  hart 立刻生效，无 shootdown。
- free-running MTTCG：每 hart 私有 TLB/上下文；共享 code cache/reverse
  index 用无锁读 + epoch/generation 协议发布；任何 `ALL/ADDR` 失效通过
  shootdown 请求，目标 hart 在下一安全点/exit/slow path ack 并清 TLB/
  更新；在全部 hart ack 前不得释放旧宿主页/代码页（RCU/quiesce）。
- 快路径不检查 epoch/generation（架构 §5.3）；因此旧映射/旧代码的宿主
  资源回收必须延迟到 quiesce，且安全点窗口保证 hart 会及时观察失效（默认
  参考窗口见架构 §11）。
- 原子/内存序语义由 IR 的 `g.atomic_rmw`/`g.lr`/`g.sc`/`g.fence` 和
  `order` 属性表达；TLB 快路径仅处理对齐单页且 `ATOMIC_ALLOWED` 的原子，
  其余走慢路径（架构 §5.4）。
