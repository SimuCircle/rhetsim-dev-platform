---
name: k230-modeling-plan
plan_id: PLAN-K230
description: "K230 建模计划（已完成）：machine=board=canmv-k230、soc=k230 的分层、模型清单与 K0–K4 阶段；K5–K8 性能扩展与收口索引"
status: completed
metadata:
  type: project
---

# K230 建模计划（2026-12-05，已完成）

**分层决策**：遵循 `machine ⊃ board ⊃ soc` 契约。

- **SoC = `k230`**：CPU0/CPU1、PLIC、CLINT、KPU、AI2D、PDMA/SDMA、SRAM 等
  芯片级单元与地址映射；
- **Board = `canmv-k230`**：CanMV-K230 V1.x 板级资源（LPDDR3 512MB、TF、
  OSPI NOR、双调试 UART、USB、以太网、摄像头/显示、PMU/RTC 等）；
- **Machine = `canmv-k230`**：引用 board，持有 firmware/OpenSBI、kernel、
  initrd、DTB、bootargs 与启动介质。

## 目标与非目标

目标：在 RhetSim 上启动 CanMV-K230 官方/自建双系统镜像（CPU0 Linux +
CPU1 RT-Smart/MPP），支持 KPU/AI2D 推理与确定性性能证据。

非目标：完整 RVV 1.0（先按 offload/子集推进）；K230D-Zero/DEMO BOARD 等
其它板卡（board 层可替换）；真实硬件级周期精确模型（后续性能扩展）。

## 模型范围

| 层 | 模块 | 建模方式 |
|---|---|---|
| SoC | CPU0/C908（无 V）、CPU1/C908（RVV 子集） | `rhetsim-cpu-riscv` + C908 profile |
| SoC | CLINT、PLIC（223 源/4 context） | `rhetsim-intc-clint`、`rhetsim-intc-plic` |
| SoC | KPU / AI2D | `rhetsim-accel-kpu`、`rhetsim-accel-ai2d`（功能）及 `rhetsim-perf-kpu`、`rhetsim-perf-ai2d`（性能） |
| SoC | IPCM/mailbox、共享/KPU SRAM | `rhetsim-io-mailbox`、`rhetsim-mem-sram` |
| SoC | PDMA、媒体链（CSI/ISP/VSE/DSI、I2C/SYSCTL） | 功能模型，按验收负载逐步补齐 |
| Board | DRAM、UART0/UART3、TF/SD、SPI、RNG | `rhetsim-mem-dram`、DesignWare UART、SDHCI、`rhetsim-io-rng` 等 |

详细硬件事实、寄存器表和媒体/性能模型见 K230 memory 笔记索引（见
[`../MEMORY.md`](../MEMORY.md) 的 K230 分组）。

## 阶段与收口

| 阶段 | 内容 | 记录 |
|---|---|---|
| K0 | 可行性 spike：GNNE/KPU 指令与寄存器、AI2D、启动镜像、IPCM | [[k230-kpu-spike]] |
| K1 | 双核最小平台、OpenSBI、`test k230` | [[k230-reference]]、[[em-1-k230-domains]] |
| K2 | 官方 SD 镜像、自建/官方 RT-Smart、sharefs、IPCM、双控制台 | [[k230-official-rt]]、[[k230-dual-console]]、[[k230-ipcm]]、[[k230-power]] |
| K3 | KPU/AI2D 功能模型、KPU 内部 ISA 闭环、guest 探针与 harness | [[k230-k3-kpu]]、[[k230-kpu-isa]]、[[k230-ai2d-perf]] |
| K4 | 媒体链、RVV 子集、userspace ISA 缺口、K4 门禁与收口 | [[k230-k4-closeout]]、[[k230-media]]、[[k230-media-accelerators]]、[[k230-rvv]]、[[k230-userspace-isa]] |
| K5–K8 | KPU/AI2D 性能设备、端到端流水线与多帧稳态报告 | [[k230-perf]]、[[k230-ai2d-perf]]、[[k230-pipeline-steady-state]] |

验收要点：Linux 启动到 shell/login，RT-Smart 官方/自建镜像控制台可用；
sharefs 双向通过；KPU/AI2D 输出与厂商 golden 对齐；功能/性能模型跨模型
`jobs/kpu_steps` 一致；K4 门禁与可重复 benchmark 通过。具体 commit、digest
与验收细节保留在归档原文 [`../archive/k230-modeling-plan-2026-12.md`](../archive/k230-modeling-plan-2026-12.md)
以及各阶段收口笔记中。

## 后续 backlog（有触发条件才做）

1. 共享带宽稳态模型：多核/多设备并发或带宽敏感负载需要 DDR 竞争精度时，
   把 `overlapped = max(stage)` 细化为带宽感知上下界，报告升 schema 3。
2. 性能回归门禁：模型参数/设备实现频繁变动、需要容差告警时，冻结报告基线并
   纳入 K4/CI。
3. 实测重叠流水：需要验证理想重叠界时，在 RT-Smart 侧实现异步/双线程流水并
   记录设备时间线。
4. 端到端媒体多帧性能：媒体吞吐成为目标时，扩展 camera→ISP/VICAP→VSE→KPU
   多帧性能报告。

## 相关

- [[k230-reference]] — K230 平台学习笔记
- [[k230-k4-closeout]] — K4 门禁与收口
- [[platform-support-plan]] — 平台能力矩阵（历史，已被覆盖矩阵取代）
- [[p1-dev-plan]] — NPU 锚点与 k230 参考（已完成）
