---
name: plugin-harden
description: PLUGIN-HARDEN 收口（2026-12-20）：宿主侧 entry/vtable panic 隔离、host 回调与 RhErrorV1 有界校验、严格 SemVer 与 ABI 兼容策略
metadata:
  type: project
---

# PLUGIN-HARDEN 收口：插件边界硬化（2026-12-20）

**范围：** 2026-12-20 模拟器评审 simulator-closeout track 第 2 项。按评审
§5.3 / §5.6 收口动态插件 ABI 的宿主侧边界：entry/vtable panic 隔离、
host 回调长度/指针与错误 buffer 校验、SemVer 与 ABI 兼容策略显式化。

## 实施

- **ABI 常量与 SemVer**：`rhetsim-plugin-abi` 新增
  `RH_MAX_TEXT_BYTES`（1 MiB）、`RH_MAX_DMA_BYTES`（64 MiB）、
  `RH_MAX_ERROR_BYTES`（4096），C 头文件同步宏定义；实现严格
  SemVer 2.0.0 解析（`major.minor.patch`、可选 pre-release/build，校验
  数字前导零、空标识符、字符集），`abi_compatible` 明确仅由
  major/minor 决定（major 相等且 plugin minor ≤ host minor）。
- **宿主侧 panic 隔离**：`rhetsim-plugin-host` 新增
  `catch_panic`/`panic_message`，对 `entry`、`validate_config`、`create`、
  `realize`、`reset`、`mmio_read`、`mmio_write`、`mmio_size` 与 Drop
  `destroy` 全部包 `catch_unwind`；panic 转为 `RH_ERR_PANIC`/`OmniError`
  或警告日志。说明：独立 Rust cdylib 的 panic 跨 FFI 边界会触发现有
  Rust runtime abort，不受宿主 `catch_unwind` 保护，因此插件使用 Plugin API 时
  仍必须在导出边界内自行捕获 panic。
- **host 回调校验**：`log`/`trace_emit` 等文本 `RhStr` 拒绝超
  `RH_MAX_TEXT_BYTES` 或空数据指针；DMA `read`/`write` 拒绝超
  `RH_MAX_DMA_BYTES`、空指针、`ptr + len` 与 `addr + len` 溢出，并校验
  实际读回长度；`set_error` 只接受容量 ≤ `RH_MAX_ERROR_BYTES` 的
  out-buffer 并截断写入。
- **错误 buffer 防伪造**：`take_error` 只信任宿主传入的局部 buffer，
  校验 `message` 指针与 `message_capacity`，否则回退默认诊断；非法
  长度/空串安全处理。
- **版本校验**：plugin 与 class 的 `version` 在 load 时严格按 SemVer
  2.0.0 校验，非法字符串返回 `PluginError::Invalid`；ABI 不兼容继续
  返回 `PluginError::Version`。
- **文档**：更新 `docs/architecture/component-kit-abi.md`、
  `docs/design/runtime-safety.md` 与中英文组件开发指南，记录边界策略、
  限制与测试范围。

## 测试与验证

- `tests/unit/rhetsim-plugin-abi/tests.rs`：新增严格 SemVer 正反例与
  ABI 兼容常量测试。
- `tests/plugin/abi.rs`：新增 C 插件负向测试：伪造 entry/create/reset/
  validate error buffer；调用全部 host 回调传入超长 `RhStr`（>1 MiB）、
  超长 DMA（>64 MiB）、空指针、`ptr + len`/`addr + len` 溢出；非法
  SemVer 与 ABI minor 不匹配；panic error code 隔离报告。
- 通过：`cargo fmt --all -- --check`、`cargo clippy --workspace
  --all-targets -- -D warnings`、`cargo test --workspace`、`cargo test
  --test plugin-abi`（15 passed）、`rhetsim-plugin-abi` 单测（8 passed）、
  `cargo test --test cli-plugin`（2 passed），以及
  `check-component-deps.sh`/`check-layer-deps.sh`/
  `check-arch-contracts.py`/`check-doc-crates.py` 的 self-test 与正式检查。
- 另修复模板回归：`templates/timer/tests/manifest.rs` 显式传
  `SecurityWorld::Normal`（提交 `58fceaf3`）。

## 提交

- rhetsim `plugin-harden` / `dev`：`7eb8779c` `feat(harden): harden plugin
  ABI boundary and SemVer policy`；`dev` 已快进到该提交，`main` 合并
  `dev`（`7a910657`）。
