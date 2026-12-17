---
name: timing-qos
description: A3 timing/QoS 契约：foundation QosModel/DeterministicQos test double、延迟/带宽/队列/仲裁语义、ClockDomain/TimingCoordinator 关系与 FabricQosDesc 查询落点（未接自动调度）
metadata:
  type: project
---

# Timing / QoS 契约（A3 / A3-TQ1、A3-TQ2）

- Foundation：`rhetsim-core::qos` 定义
  `QosProfile { bandwidth_gbps, latency_ns, queue_depth, arbitration }`、
  `QosRequest { id, bytes, arrival_ns, priority }`、
  `QosCompletion { id, arrival_ns, start_ns, ready_ns, latency_ns,
  transfer_ns, service_ns, queue_delay_ns }`、`QosModel` trait 与
  `DeterministicQos` test double。
- 语义：单资源非抢占；`service_ns = latency_ns + ceil(bytes / bandwidth_gbps)`
  （1 GB/s = 1 byte/ns；带宽 0 不限速）；`queue_depth=0` 不限；
  `queue_depth>0` 等待超限返回 `Busy`；`fifo` 按到达/输入顺序，
  `strict_priority` 高 `priority` 优先；输出按完成顺序；纯整数纳秒。
- 时钟关系：`QosModel` 不持有/推进时钟；调用方以同一 `ClockDomain` 本地
  `arrival_ns` 调用并得到同轴 `ready_ns`；`SyncBus`/`TimingCoordinator`/
  `Scheduler` 仍是唯一时间主控；未来通过 timed adapter 将 `ready_ns` 暴露为
  `next_event_ns`。
- `FabricQosDesc` 落点：manifest 字段 `bandwidth_gbps/latency_ns/class/
  queue_depth/arbitration`（validator 拒绝显式 0 带宽/队列深度与空 class），
  `qos_profile()` 转为 `QosProfile`；realizer `FabricPortBoundary` 用
  `with_qos(profile)` 挂载 `DeterministicQos`，经 `Boundary::qos_profile`/
  `qos_plan`（以及 `qos_model`/`plan_qos`）提供查询接口 + 确定性 test
  double，**未接自动调度**（v1 FabricPort 无事务数据路径；timed adapter
  接线见 [[post-review-work-plan-2026-12-18]] 第 8 步）；chiplet QoS 仍留
  声明直到数据面接入。

**Why:** 性能模型的延迟/带宽/队列/仲裁必须有统一 foundation 契约和可复现
test double，同时不能变成第二个时钟或破坏 `ClockDomain`/`TimingCoordinator`
的唯一时间推进职责。

**How to apply:** 新边界或 timed 组件复用 `QosProfile`/`QosModel`，不要在
组件里自定义浮点/随机延迟；跨域先在各自 `DomainClock` 换算再调用；fidelity
默认参数和落点见 `rhetsim:docs/design/timing-qos.md`。相关：[[ip-model]]、
[[model-cross-validation]]、[[architecture-plan-review]]。
