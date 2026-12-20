---
name: post-review-work-plan-2026-12-18b
description: 两份评审（12-17 全仓 + 12-18 架构/代码）与 CPU-as-unit 计划的合并总计划（方案 A 排序）：先修正确性/安全，再做 CPU-as-unit P0 契约（吸收元数据收尾），随后契约闭合与架构归位
status: completed
metadata:
  type: project
---

# 评审修复 + CPU-as-unit 合并总计划（2026-12-18b）

依据 [[simulator-architecture-code-review-2026-12-18]]（5ad37f3）、
[[rhetsim-code-review-2026-12]]（a9d1f09）与
[[cpu-as-unit-refactor-plan]] 合并整理。排序采用**方案 A**：

```text
阶段 A（正确性/安全，评审 P0）
  → 阶段 B（CPU-as-unit P0 契约；吸收元数据收尾）
  → 阶段 C（A2/A3 契约闭合 + 运行时并发）
  → 阶段 D（CPU-as-unit P1/P2/P3 + 源码卫生）
```

原则：每步单独提交与验证；L 级步骤用任务分支（从最新 `dev` 切出），
S/M 级直接在 `dev` 小步提交；每批完成走 pin 收口。

## 阶段 0：决策（已定）

1. **排序**：方案 A（先正确性 → 再 CPU-as-unit P0 契约 → 契约闭合 →
   架构归位）。
2. **CLI 单二进制**：统一为 `rhetsim`，不留兼容 shim；发布链校验脚本、
   `run.sh`、options.toml/`--version` flavor 键同步改名。
3. **virtio-pci 通用 PciHost 分支**：不支持真实 MSI/IOMMU 绑定时**明确
   拒绝**（报错），不静默降级；真实绑定列为后续。
4. **A2 多单元**：按 unit 维度收集 observation/metrics/model。
5. **元数据收尾并入 CPU-as-unit P0**：`BootRole`/kind 表等词汇问题由
   P0 契约一次做干净，不再单独做第 9 步。

## 阶段 A：正确性与安全（评审 P0，先行）

| 步 | 内容 | 来源 | 验收要点 |
|---|---|---|---|
| A1 | CLI 单二进制收尾：rhetsim `run.sh`、options.toml usage 块、`--version`/error/usage flavor 键、completion 测试（`dd928bf` 已修）；dev-platform 发布链（`write_release_manifest.py`/`verify_release_manifest.py`/`sdk-release.sh`）、残留 closeout 脚本、golden 标题；CI 加跑 closeout/golden/self-test | 〔18〕C1 | 两仓 grep 无旧二进制路径；发布链 `package`/`verify` 脚本跑通；completion/usage 一致 |
| A2 | 内存/DMA 安全边界：MemBus read/write/read_bytes/write_bytes 统一 world+权限强制（Off/Warn 不放行越权）；范围访问逐块查 security；`SecurityBoundary::check` 与 MemBus 规则对齐；插件 host DMA 走 DmaPort/initiator/world；直连 MemBus 的 DMA 改走 DmaPort | 〔18〕C2 =〔17〕C6 | 越权负例测试（含跨 mapping、插件路径）红转绿；`security.md` 契约与实际一致 |
| A3 | guest 可触发 panic/OOM：AI2D checked 减法/clamp；NPU/virtio-blk/console/rng 长度上限（分配前校验）；SDHCI 0x600..0xFFF 保护与数据长度上限；ARM Flat checked 运算 | 〔18〕C4 | 恶意 guest 输入回归测试全部通过（无 panic/OOM） |
| A4 | virtio-pci MSI-X/IOMMU：通用 PciHost 分支按决策 3 明确拒绝；`AccessPlatformBackend` 转发 `rx_queue`/`handles_queue`；slot fixture MSI-X sender/vector/PBA | 〔18〕C3 +〔17〕C4/C5 | vnet+virtio-iommu host RX 测试通过；不支持的 host 组合明确报错 |
| A5 | MTTCG/JIT 失效语义：`fence_epoch` 提升 platform 级跨 slice 存活；多 hart 共享 `AtomicMonitor`；解释器冷 FENCE.I 失效 JIT；默认 `hot_threshold=64` 下补回归 | 〔18〕C5/C6 =〔17〕C7 | 跨 slice 自修改代码测试；多核 AMO 串行化测试；冷 FENCE.I 测试 |
| A6 | boot 三高危回归：composite 展开幂等（realizer 接受已展开输入）；boot+slot 复用同一 PciHost 且 IRQ 挂对 host；DTB memory 仅显式 override 时 patch（含 base+size 范围校验） | 〔17〕C1/C2/C3 | 含 DPU 的 boot 文档可启动；boot+slot 共存构建/IRQ 正确；K230 DTB 不被改写 |

## 阶段 B：CPU-as-unit P0 契约 + 元数据收尾

按 [[cpu-as-unit-refactor-plan]] §5 的 6 份契约落地（每份含验收）：

| 步 | 内容 | 说明 |
|---|---|---|
| B1 | 能力与角色契约（替换 `BootRole`）；`default_behavior` kind 表收敛为明确 reference 模式或删除 | 吸收原元数据收尾；插件 ABI 支持 behavior 元数据（v1 扩展） |
| B2 | 中断/定时器契约（`HartIrqLine` 去 RISC-V 词汇） | |
| B3 | 启动资产与通用 Boot 流程（boot_plan 按能力选角色，去 `units_of_kind`） | 接 A6 幂等展开 |
| B4 | 系统描述契约（DTB 写入容器；去 `riscv,isa` 平台侧读取；aarch64 占位 → 契约） | |
| B5 | Profile 契约（删除 `CpuArch` 枚举与 kind→arch 映射） | |
| B6 | 控制面端点（console/shutdown/reset 去 RISC-V 特化） | |
| B7 | 收尾验收：作者 manifest 通用路径贯穿 catalog；DTB/boot_prepare/validator/manifest_overrides/free_running 的 kind 判断清零；P0 验收矩阵（CPU-as-unit 计划 §5.9） | |

## 阶段 C：契约闭合（评审 P1）

| 步 | 内容 | 来源 |
|---|---|---|
| C1 | A2 `--cross-model` 修复：unit 维度收集、Deterministic/FreeRunning/KVM 比较规则区分、Fail 模式写 evidence、quick mode 拒绝或支持、多单元/负向测试 | 〔18〕A2 |
| C2 | A3 timed adapter 修复：翻译/安全检查通过后计费、generic 路径时间推进、增量计划替代全历史重放、`emitted` 边界、优先级/class 传递 | 〔18〕A3 |
| C3 | 运行时并发/调度批次：共享组时钟双重除法、wake hook 覆盖、`max_steps` 语义、timeline 单调、WFI/wake 残留、Sv39 SUM/MXR、PMP TOR/Smepmp、跨页访问、KVM SIGUSR1、ELF/BSS | 〔18〕Major +〔17〕分区 |

## 阶段 D：CPU-as-unit P1/P2/P3 + 源码卫生

| 步 | 内容 | 来源 |
|---|---|---|
| D1 | cpu-riscv 组件内部归位（模块结构/依赖方向/移除设备行为），保持回归 | CPU 计划 P1 |
| D2 | cpu-arm 补齐到契约等价并走通通用 boot（抽象成立的试金石） | CPU 计划 P2 |
| D3 | 门禁固化：三条证明线 + 静态架构耦合检查 + 动态验收（虚拟 CPU 组件）+ 回归矩阵 | CPU 计划 P3 |
| D4 | 锁策略正则扩展 + self-test；文档漂移、skip 统一、CLI 细节（`--quantum 0` 等）、模型语义漂移、热点/`too_many_arguments` 继续 | 〔18〕P2 |

## 每步验证

`cargo fmt --all -- --check`、`scripts/check-layer-deps.sh`、
`scripts/check-component-deps.sh`、dev-platform `check_5a_invariants.py`
（含 `--self-test`）、workspace 测试、定向 clippy `-D warnings`、
`./run.sh status check` / `a6-coverage`、`./run.sh test boot`（涉及 boot
的步骤）；批量完成后 `./run.sh pin rhetsim <commit>` + `status accept-pins`。

## 相关

[[simulator-architecture-code-review-2026-12-18]]、
[[rhetsim-code-review-2026-12]]、[[cpu-as-unit-refactor-plan]]、
[[post-review-work-plan-2026-12-18]]、[[simulator-review-2026-12-18]]、
[[code-architecture-review-2026-12-17]]、[[source-review-2026-12-17]]。
