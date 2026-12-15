# IP 交付包与 ip.toml 草案（2026-12，归档快照）

> 来源：模拟器仓库 `rhetsim:docs/` 清理前的历史内容（基线 commit `a95b6c9`）。当前设计/规范以对应文档和 dev-platform `docs/status/roadmap.md` 为准。
> 原文：`rhetsim:docs/architecture/ip-model.md` §3（实现前的草案格式）。

## 3. IP 交付包

每个 IP 是一个自包含目录（分发时打包为 `rhetsim-ip-<kind>-<version>`）：

```text
my-ip/
├── ip.toml            # 自描述元数据：kind、version、caps、schema、fidelity
├── models/            # functional / performance / timing 模型入口
├── regs.json          # 寄存器图（RegisterBank 规范）
├── conformance/       # 合规测试 + golden data
├── dts/               # 可选：设备树片段
└── docs/              # 集成说明、寄存器手册、已知限制
```

`ip.toml` 与运行时 `ComponentDesc` 同源（草案）：

```toml
name    = "acme-uart16550"
kind    = "acme-io-uart16550"
version = "1.2.0"
abi     = 1

[component]
category = "char"
roles    = ["serial"]
caps     = ["mmio", "irq"]
schema   = "schema.json"

[[models]]
fidelity = "functional"
entry    = "models/functional"
guarantees = { io_contract = true, preserves_invariant_metrics = true,
               latency_modeled = false, deferred_completion = false,
               deterministic = true }
metrics  = ["jobs", "bytes"]

[[models]]
fidelity = "loose"
entry    = "models/performance"
guarantees = { io_contract = true, preserves_invariant_metrics = true,
               latency_modeled = true, deferred_completion = true,
               deterministic = true }
metrics  = ["jobs", "bytes", "last_duration_ns"]

[conformance]
suite = "conformance/uart16550.toml"

[[dts.node]]
compatible = ["acme,uart16550"]
```

内置组件同样用这个格式描述，只是以静态注册进入二进制；外部组件以动态
加载进入。**同一份 `ip.toml`，两种加载方式。**

A4 的运行时投影是 `ComponentDescriptor`（含 `ModelDesc` 的
name/fidelity/guarantees/metrics）加 `ComponentClass.model_factories`；
`ip.toml` 的 `entry` 动态绑定仍属 A7。`fidelity` 取值是
`functional|analytical|loose|approximate|cycle_accurate`；预设
`fast|balanced|accurate` 只在 manifest/CLI 中使用。
