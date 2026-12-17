---
name: dma-port
description: Boundary-owned DMA ports: core DmaPortGuestMem/lookup contract, component client, realizer MemBus/HostMemory target binding and NPU routing
metadata:
  type: project
---

# Boundary-owned DMA ports（A5）

- **契约分层**：`rhetsim-core::dma_port` 定义 `DmaPortLookup`（按 port id
  读/写/reset/set_stream）、`DmaFault` 与 `DmaPortGuestMem`（实现
  `GuestMem`，设备边界统一走 DMA port）；`RealizeCtx.dma_ports:
  Option<Arc<dyn DmaPortLookup>>` 让组件不依赖 component crate。
- **实现**：realizer 的 `DmaPort`（identity 或 `Arc<TranslationState>`
  翻译；requester side/domain/unit/有效 stream；目标 `MemBus` 或
  `HostMemory`）、`DmaPortRegistry`（实现 core trait），
  `DmaPortClient`（组件侧句柄，`guest_mem()` 返回 `DmaPortGuestMem`）。
  MemBus 访问使用有效 stream 做 `visible_to` 过滤并执行
  `MemBus::check_security`；HostMemory 目标做 base/size 边界检查。
- **绑定**：`BoundarySet` 在第二轮 pass 构建 port（可用任意 Translation
  Domain state），域 realize 后 `bind_dma_buses` 注入目标域 `MemBus`，
  无 mem bus 时绑定唯一 host memory（KVM guest RAM 经
  `Unit::host_memory` 收集）；未 realize 的目标域保持 NotReady 并告警。
- **step 7 变化**：`TranslationState`/core `Iommu` 归 TranslationDomain
  boundary（`IommuProgram` 编程 API）；expanded manifest 显式含
  TranslationDomain+DmaPort（author `iommu` 糖合成），允许
  requester/target 同域 root/root；KVM 按 VIOT endpoint 重绑 stream。详见
  [[dma-iommu-security]]。
- **NPU**：`NpuConfig.dma_port`；`NpuDma::{Local, Port}`；realize 时优先
  port，回退本地 bus。`rhetsim-accel-npu/tests/dma_port.rs` 证明 GEMM 的
  队列/输入/输出全部经翻译 port。
- **限制**：同步完成；无 CMDQ/ATS/PRI；reset 只失效该 stream 并禁用 port
  （`enable` 恢复）。异步完成留 A6。详见 [[a5-closeout]]。
