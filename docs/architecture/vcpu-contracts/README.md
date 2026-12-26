# vCPU 执行契约冻结 v1（S0.1）

> 状态：**S0.1 契约冻结稿 v1（待评审）** · 2026-12-26
>
> 权威架构：[`../vcpu-execution-architecture.md`](../vcpu-execution-architecture.md)。
> 本目录是 S0.1 的可测试契约正文与测试向量；S0.1 只冻结文档与机器可读
> 测试向量，可执行 `vcpu-abi-conformance` Rust 套件在 S0.2 随
> `foundation/rhetsim-vcpu` 骨架落地。
>
> 适用范围：新 vCPU 路径（`foundation/rhetsim-vcpu` 与 CPU 薄前端）。legacy
> `foundation/rhetsim-tcg` 与旧 JIT 在退役前按架构文档豁免，不受这些新契约
> 约束。

## 1. 文档索引

| 文档 | 冻结内容 |
|---|---|
| [`ir.md`](ir.md) | 自有 ISA/宿主无关 SSA IR：多块 CFG、类型、op 集合与签名、effect/PC 元数据、verifier、dump、版本与 T0 语义 |
| [`abi.md`](abi.md) | GuestLayout/GuestState 编码与哈希、slot ID、ExitInfo/ExitEntry/StateMap 二进制与物化规则、HelperContext、区域与 helper 调用约定 |
| [`tlb.md`](tlb.md) | `mode_word` 位定义与 RISC-V/AArch64 映射、FastTlbEntry tag/flags 位域、FastTlbSet 布局、fill/快路径规则、flush/失效矩阵、代码页反向索引 |
| [`host-backend-hints.md`](host-backend-hints.md) | `HostBackend` trait、`CompiledRegion` 元数据/exit 表/state map/patch slot/PC map、`PlatformHints` 类型与 canonical 编码/哈希 |
| [`conformance.md`](conformance.md) | `vcpu-abi-conformance` 测试矩阵、向量 JSON 格式、S0.1/S0.2 门禁与版本规则 |
| [`vectors/`](vectors/) | 机器可读测试向量（见 `vectors/conformance_manifest.json`） |

## 2. 规范用语

本文档使用 **MUST**（必须）、**MUST NOT**（禁止）、**SHOULD**（建议）、
**MAY**（可选）。所有多字节整数在二进制编码中均为 **little-endian**；位域
编号从最低有效位 bit 0 开始；保留位/保留字段 MUST 写 0，读取时 MUST 验证
为 0（除非对应条目明确允许忽略）。未定义的枚举值/opcode/标志位 MUST 被
拒绝（verifier/加载校验失败），不得静默当作合法值。

## 3. 公共版本与哈希

### 3.1 版本编码

所有 v1 契约使用统一的 packed `u32` 版本格式：

```text
version = (major << 16) | minor
v1.0    = 0x0001_0000
```

| 常量 | 值 | 所属契约 |
|---|---:|---|
| `VCONTRACT_IR_VERSION` | `0x0001_0000` | `ir.md` |
| `VCONTRACT_ABI_VERSION` | `0x0001_0000` | `abi.md` |
| `VCONTRACT_GUEST_LAYOUT_VERSION` | `0x0001_0000` | `abi.md` |
| `VCONTRACT_TLB_LAYOUT_VERSION` | `0x0001_0000` | `tlb.md` |
| `VCONTRACT_BACKEND_ABI_VERSION` | `0x0001_0000` | `host-backend-hints.md` |
| `VCONTRACT_PLATFORM_HINTS_VERSION` | `0x0001_0000` | `host-backend-hints.md` |
| `VCONTRACT_HELPER_TABLE_VERSION` | `0x0001_0000` | `abi.md` |

### 3.2 哈希

需要内容哈希的契约字段（`GuestLayout.hash`、`PlatformHints.hint_hash`、
`helper_table_hash`、AOT key 的 guest/平台内容部分等）使用 **SHA-256**
（32 字节），输入为该契约定义的 **canonical bytes**。哈希字段本身不包含在
被哈希的输入字节内；canonical bytes 中的保留位 MUST 为 0。哈希是编译/缓存
路径字段，不进入逐指令热路径。

### 3.3 版本演进规则

- v1 内任何字段布局、位域、枚举值、opcode 语义或 canonical 编码变化 MUST
  提升对应 `major`；纯新增**可选**能力且不改变既有编码/语义时可提升
  `minor`，并同步 `conformance.md` 与向量。
- `AOT key` / `CompiledRegion` / `GuestLayout` 必须携带对应契约版本；加载
  时版本不匹配 MUST 拒绝（回退 JIT/T0），不得猜测兼容。
- S0.1 冻结的向量不可原地修改期望值；修正性变更需要新增向量或提升版本。

## 4. 公共边界

- 本目录只规定**契约**，不规定具体 Rust 内部模块组织、优化算法或阈值
  （阈值见架构文档 §11）。
- 宿主指针（`state_ptr`、`ctx_ptr`、TLB/host RAM 指针）只出现在运行时 ABI
  字段中，MUST NOT 进入 canonical 哈希/AOT key。
- 所有主机 ISA ABI 字段按 64 位宿主（x86_64 先做）定义；aarch64 后端后置
  且必须保持同一 IR/ABI 语义。
- 相关计划：[`../../plans/projects/vcpu-execution.md`](../../plans/projects/vcpu-execution.md)；
  S0.2 将创建 `foundation/rhetsim-vcpu` 并按 [`conformance.md`](conformance.md)
  消费本目录向量。
