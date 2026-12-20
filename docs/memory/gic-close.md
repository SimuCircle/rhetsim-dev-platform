---
name: gic-close
description: GIC-CLOSE 收口（2026-12-20）：GICv3 IROUTER affinity/CTLR/level SPI 重挂/跨 GICR-GICD 优先级/校验去 assert、CLINT 访问宽度、RISC-V SEIP 软件注入归属
metadata:
  type: project
---

# GIC-CLOSE 收口：GICv3 / CLINT / SEIP（2026-12-20）

**范围：** 2026-12-20 模拟器评审 simulator-closeout track 第 7 项
（§5.2 M2/M3/M5/M6 与 CLINT/配置 assert 项）。

## 实施

- **GICv3 IROUTER**：从 `bits[63:32]` 解码 affinity，`bit31` 为 IRM；
  `Gicd` 存每 SPI 的 affinity/IRM，`highest_pending_spi` 按 affinity 匹配
  目标 CPU（IRM 允许任意 CPU）；`GICD_IROUTER` 支持 U64 读写及 U32 低
  （IRM）/高（affinity）半字访问，读回保持高 32 位 affinity。
- **GICD_CTLR**：由 bool 改为保存 control 字，保留可写位
  EnableGrp0/1NS/1S、ARE_S/NS、DS、E1NWF，屏蔽保留 bit3；`is_enabled`
  看分组使能位；修复 EDK2 写 ARE 后读回为 0。
- **level SPI 与优先级**：Gicd 增加 SPI line level；`raise` 置 level+pending，
  `lower` 清 level 与 pending；ACK 清 pending 并置 active；EOI 清 active，
  若 level 仍 assert 则重新置 pending；`pulse`（边沿/MSI）只锁存 pending，
  ACK/EOI 后自清除；eoi/ack 用 `(priority, INTID)` 在 GICR SGI/PPI 与 GICD
  SPI 候选间统一选最高优先级（修复跨 GICR/GICD 不比较）。
- **CLINT**：MSIP/SSIP 写入按访问宽度与字节偏移做部分写入（`deposit_bytes`
  后屏蔽 bit0），非位 0 的字节通道不再错误改写整个寄存器；`Clint::try_new`
  校验 hart 数与 base 溢出。
- **配置校验去 assert**：`Gicv3::try_new`/`Gicd::try_new`/`Clint::try_new`
  返回 `InvalidConfig`，工厂改用 `try_new`；兼容构造函数 `new` 对非法计数
  clamp 不再 panic；GICv3 同时校验 `num_spis <= 988` 与 base 溢出。
- **RISC-V SEIP 归属**：新增 `seip_line_owned` 并与 STIP/SSIP 同模式同步；
  平台 SExt 线未置位时不再清除 M-mode 软件注入的 `mip.SEIP`（OpenSBI SBI
  external 注入），只有线自己置位的位在线撤回时清除；reset 清理三个
  line-owned 标志。
- **文档**：更新 `docs/design/interrupt.md` GICv3/CLINT/IE1 语义。

## 测试与验证

- 新增 GICv3 回归（`tests/unit/rhetsim-intc-gicv3/gicv3/tests.rs`）：
  IROUTER 高字 affinity 多核路由 + U32 半字读写、CTLR ARE/保留位掩码、
  跨 GICR/GICD 优先级双向比较、level SPI EOI 重挂与撤回、边沿 pulse
  自清除、try_new 非法配置无 panic；更新既有 level/priority 测试使用
  pulse/lower 并断言 EOI 重挂。
- 新增 CLINT 回归：MSIP/SSIP 字节通道/宽度部分写、try_new 校验与 new clamp。
- 新增 CPU 回归 `seip_software_injection_survives_platform_line_sync`：
  未 assert 的 SExt 线保留软件注入 SEIP，线 assert/撤回时按 owned 清除。
- runtime ARM GICv3 SPI 中断测试改用 pulse 单次流；全量测试、fmt、clippy
  （`-p rhetsim-cpu-riscv -p rhetsim-intc-clint -p rhetsim-intc-gicv3
  -p rhetsim-tests --all-targets -- -D warnings`）、静态 gates 与 5A
  invariants 均通过。

## 提交

- rhetsim `gic-close` / `dev`：`cbb91fce` `feat(intc): close GICv3/CLINT
  compliance and preserve SEIP injection`；`main` 合并 `dev`（`78eedac8`）。
