---
name: review-2026-12-22-b5-plan
description: 2026-12-22 评审批次 5 实施计划：manifest/ACPI/conformance 架构边界、boot 规划与 entry 收敛、Low 清理与回归补齐的 5 提交拆分与验证
status: completed
metadata:
  type: project
---

# 2026-12-22 评审批次 5 实施计划（架构与 Low 收口）

> 状态：已按本计划实施并收口（2026-12-22，rhetsim `e7e29b7a` + `81fe4b75` +
> `be7a1e5f` + `b108d16a` + `72cc7fb0`，见 [[review-2026-12-22-b5]]）。

依据 `docs/reviews/2026-12-22-simulator-review.md` 的 §3.7–§3.8 与
[[review-2026-12-22-plan]] 批次 5；基线 `rhetsim @ 66b57853`
（批次 4 已收口）。任务分支 `review-2026-12-22-b5` 从最新 `dev` 创建，
不修改 `repos/`。本计划不新增平台特性；在实施前请先确认下方“实施前需
确认的决策点”。每批验证与 pin/收口仍只在用户确认后执行。

## 建议提交拆分（5 个逻辑提交）

| # | 提交主题 | 覆盖评审项 |
|---|---|---|
| 1 | manifest：嵌套 composite 展开与模板合并顺序 | §3.7 嵌套 composite id/递归展开、templates 合并语义 |
| 2 | foundation 边界：ACPI fw_cfg loader 迁出、conformance 落盘迁出 | §3.7 `rhetsim-acpi` policy 泄漏、`kit::conformance` 环境变量写文件 |
| 3 | manifest/realizer/entry：boot 规划与 DTB 转发收敛 | §3.7 manifest 超出声明数据定位、entry 组合根过重 |
| 4 | CPU/PCI/DPU/KVM Low 正确性清理 | §3.8 CPU PC 溢出、`fp_math` 宿主常量、CF8/CFC 部分宽度、DPU/KVM 小项、`vf_net` quick 入口 |
| 5 | 资源清理、线程生命周期与插件 ABI 边界 | §3.8 qcow2 flush、slirp worker、monitor/stdin/FIFO/KVM 串口线程、插件 userdata/error 指针、IRQ_SOURCE、termios/sigaction、文档与测试补齐 |

### Commit 1 — `fix(manifest): expand nested composites and align template merge order`

- **递归 composite 展开到不动点**（`simulator/rhetsim-manifest/src/pipeline/composite.rs`）
  - 把当前“声明域快照一层展开”改为 worklist/队列：处理一个域时按声明顺序
    展开其 composite 子域，再把新生成的子域入队，直到没有复合实例；保证
    已展开输入的幂等（同父同 id 子域跳过，不再重复生成边界），并检测
    composite 模板自引用/深度或数量超限，返回明确 `InvalidConfig` 而不是
    无限展开。
  - 生成的 domain id 必须满足 `expanded::domain_plan` 的“单路径段”约束：
    root 下子域保持现有 `unit.id` 不变；嵌套子域使用单一无点片段
    （建议 `"{parent_id}-{unit_id}"`，以 `parent` 字段表达层级），与
    显式声明/其他展开结果冲突时 fail-closed 报错；composite-owned boundary
    id 继续由子域 id 与 port suffix 生成（`<child_id>.<suffix>`）。
  - 单段 id 方案不改变现有单层 composite（NPU/DPU）的 id、边界与顺序；
    `domain_plan` 对非 root 含点 id 的拒绝规则保留。
- **模板合并语义统一**（`simulator/rhetsim-manifest/src/data/layers.rs`）
  - `merge_templates_by_id` 与 `merge_units_by_id` 统一为 remove-then-push
    （同 id 后出现项覆盖先出现项并移到该层末尾），与
    `docs/architecture/manifest-composition.md` 已冻结的 units/templates
    顺序规则一致；不再让 templates 原地替换而保留旧位置。
  - 补多层（soc→board→device/inline）同 id 模板覆盖后的顺序与拓扑回归测试，
    覆盖最终 slot/template 顺序及依赖声明顺序的 PCI/GSI 分配顺序。
- 文档：更新 `docs/architecture/manifest-composition.md` 中 composite 子域 id/
  递归与 templates 覆盖顺序说明。
- 验证：`rhetsim-manifest`、`rhetsim-realizer`、manifest/composite 测试 target
  的 fmt、clippy（`-p`）与定向测试。

### Commit 2 — `refactor(foundation): move ACPI loader policy and conformance evidence writes out`

- **ACPI 只保留通用表容器**（`foundation/rhetsim-acpi/src/lib.rs`）
  - 保留 `AcpiTableSet`、`AcpiTable`、表头/校验和/`memory_layout`、
    `SystemDescSink` 实现与通用常量（`HEADER_LEN`、表签名、
    `DEFAULT_MEMORY_BASE` 等）；删除 `FirmwareAcpi`、QEMU fw_cfg loader
    命令常量与 `firmware_layout`/`loader_*` 生成逻辑，模块文档改为只描述
    通用 ACPI 容器/布局。
- **QEMU fw_cfg loader 策略迁到 x86 boot 适配层**
  （`components/cpu/rhetsim-cpu-x86/src/acpi.rs` 或新建 `acpi/firmware.rs`；
  调用方 `kvm/setup.rs`、`bzimage.rs`）
  - 把 `etc/acpi/tables` blob（XSDT 容器、FADT 相对指针、checksum 命令）与
    128 字节 `etc/table-loader` 脚本生成、`FirmwareAcpi` 类型及
    `firmware_acpi*` 工厂移到 x86 组件（fw_cfg 设备模型所在层），继续通过
    `AcpiTableSet::tables()`/公开表头/校验和 helper 生成；`kvm/setup.rs`
    使用 x86 本地结果类型。
  - loader 布局/loader 命令单测随实现迁到 `rhetsim-cpu-x86` 测试 target；
    `rhetsim-acpi` 保留通用表容器/内存布局/checksum 测试，不保留 fw_cfg
    字符串或 loader 常量。
  - 不拆 `rhetsim-acpi` 对 `rhetsim-kit` 的依赖（`RhetError` /
    `SystemDescSink` 属 foundation 组件契约；如需彻底去 façade 需移动契约，
    列为后续结构项，不在本批次顺手改）。
- **conformance 只留数据与序列化**
  （`foundation/rhetsim-kit/src/conformance.rs`、
  `simulator/rhetsim-component-conformance/src/{conformance.rs,lib.rs}`）
  - 从 kit 删除 `ConformanceReport::write` 及 `std::env`/`std::fs`/`Path`
    依赖，只保留 `CaseResult`/`ConformanceReport`、`to_json`/`to_markdown`
    与 digest。
  - 文件落盘移到 simulator 调用侧：`rhetsim-component-conformance` 提供
    显式 evidence 写入 helper（读取 `RHETSIM_CONFORMANCE_DIR`、创建目录、
    写 JSON/Markdown），`Conformance::run` 保持纯计算不自动触发 IO；组件
    conformance 测试与模板测试改走显式入口；`rhetsim-ip` 继续自行生成
    package JSON/Markdown（不改变其 digest/布局），`rhetsim conformance`
    的 env 契约不变。补 kit 纯序列化与 harness 临时目录写证据的单测。
- 文档：更新 `docs/architecture/layering.md`（ACPI 容器 vs x86 fw_cfg
  adapter；conformance 纯报告在 kit、落盘在 simulator/调用侧）与相关模块
  doc。
- 验证：`rhetsim-acpi`、`rhetsim-cpu-x86`、`rhetsim-kit`、
  `rhetsim-component-conformance`、`rhetsim-ip` 与模板的 fmt、clippy、
  定向测试。

### Commit 3 — `refactor(boot): move boot planning and DTB helpers into realizer`

- **boot 资产规划迁出 manifest**
  （`simulator/rhetsim-manifest/src/plans/boot_plan.rs` →
  `simulator/rhetsim-realizer/src/boot_plan.rs`；
  `simulator/rhetsim-manifest/src/lib.rs`）
  - 把 `plan_boot_assets`、`validate_boot_requirements`、`domain_dram`、
    `shared_device_group_cpus`、`BootAssetPlan`/`BootDomainPlan`/
    `BootDomainRole`/`BootDescSource` 与默认装载偏移常量移入 realizer，
    并由 realizer 导出；更新 control/free_running、realizer boot_prepare/
    domain、CLI inspect/subcommands/report/quick 与测试的引用。
  - `rhetsim-manifest` 只保留 schema/loader/expander/validator/view/
    diagnostics；删除 `plans` 模块与 `rhetsim-fdt` 依赖，避免 manifest
    携带执行策略和 FDT 依赖。`embedded_platforms.rs` 继续作为 loader 的
    编译期内嵌声明数据保留（见决策点 4）。
- **DTB helper 归属收敛**
  - 把 `simulator/rhetsim-manifest/src/plans/dtb.rs` 的 CPU 节点计数
    （`count_cpu_nodes`/`count_cpu_nodes_bytes`）移入 realizer 的平台 DTB
    辅助模块，更新 realizer boot_prepare、CLI quick/boot prepare 与测试
    引用；manifest 的 `dtb` 转发导出删除。通用 FDT 解析仍在
    `rhetsim-fdt`、通用 DTB 容器/overlay 仍在 `rhetsim-dtb`，平台 boot
    DTB 组装只在 `rhetsim-realizer`。
- **entry 组合根收敛边界**
  - 把 `entry/rhetsim-cli/src/boot/plan.rs` 的 `BootPlan`/`boot_plan`/
    root 校验与 active-child/child runtime 预留组装移入 realizer（catalog
    作为参数传入），CLI 只保留薄包装；减少 entry 的具体 boot 策略代码。
  - 在 `docs/architecture/layering.md` 明确 entry 的行数/职责预算：本轮先
    提取 boot plan 与 DTB helper，不重写 `quick.rs`/`replay.rs`/
    `run_document.rs`；提议给 `entry/rhetsim-cli/src` 总行数与 `src/boot/`
    行数加 ratchet 基线门禁（建议放 `scripts/check-arch-contracts.py` 的
    SIZE 规则，见决策点 4），冻结提取后的当前值，后续新逻辑应进
    control/runtime。
- 文档：同步 `docs/design/simulator-control-flow.md`、
  `docs/architecture/layering.md` 与 `rhetsim-realizer`/`rhetsim-manifest`
  模块文档；测试按归属迁移/更新 import（`tests/manifest/boot_plan.rs`、
  `tests/unit/rhetsim-manifest/plans/dtb/tests.rs` 等）。
- 验证：manifest/realizer/control/cli/tests 的 fmt、clippy、boot plan/
  realizer boot/DTB/inspect 定向测试与 `check-layer-deps.sh`。

### Commit 4 — `fix(cpu,pci,dpu): clean up low-risk state and wiring issues`

- **RISC-V PC 溢出防护**（`components/cpu/rhetsim-cpu-riscv/src/isa/{execute.rs,bitmanip.rs,fp_exec.rs,thead.rs,vector_*.rs,vector_mem.rs}`、`engine/{runner.rs,jit/frontend.rs}`）
  - 所有顺序推进 `pc += insn_size`/`pc += 4`、链接地址 `pc + insn_size`
    与 JIT frontend 的 `pc += size` 统一改为 `wrapping_add` 语义（必要时
    收口为内部 helper），避免顶端地址取指后 debug/overflow 检查 panic；
    跳转目标已有 wrapping 运算保持一致。
  - 补 PC 位于地址空间顶端（如 `u64::MAX - 3` 附近的顺序执行/链接写入）
    不 panic、值按 64 位环绕的回归测试；更新 `docs/design/cpu.md` 说明。
- **fp_math 宿主 fenv 常量按目标区分**（`components/cpu/rhetsim-cpu-riscv/src/isa/fp_math.rs`）
  - 不再把所有 Linux 宿主当 x86_64 glibc；至少按 `cfg(target_arch)` 提供
    x86_64/aarch64 glibc 的舍入模式/异常位常量，其他 Linux 目标不静默使用
    错误常量（显式禁用/告警路径），保留 RISC-V fflags 与软件舍入语义。
    补现有 FP 舍入/异常测试并更新文档说明宿主支持范围。
- **PCI legacy CF8/CFC 部分宽度**
  （`foundation/rhetsim-pci/src/host.rs` 及 `tests/unit/rhetsim-pci/tests.rs`）
  - 重写 legacy I/O 配置访问：CF8h–CFBh 地址寄存器按访问偏移/字节使能读回
    和写入（保留位掩码正确，部分宽度不覆盖无关字节），CFCh–CFFh 数据寄存器
    按端口字节偏移映射到 config register，1/2/4 字节读写与跨寄存器边界
    行为明确；避免当前 `port < 0xcfc` 读固定返回低字节及部分写移位错误。
  - 补 1/2/4 字节在 CF8/CF9/CFA/CFB、CFC/CFF 各偏移的读写、enable bit
    关闭、越界/跨边界访问回归测试。
- **DPU/KVM quick 与接线 Low 项**
  - `vf_net` quick 入口：`simulator/rhetsim-control/src/request.rs` 的
    `X86Overrides` 增加 DPU `vf_net` 字段，`entry/rhetsim-cli/options.toml`
    增加 `--riscv-soc-vf-net <backend>`（quick/x86 段），`QuickConfig`/
    `quick.rs`/`builtin_presets.rs` 将值写入 DPU 单元 config `vf_net`；
    未启用 DPU endpoint 时给出 usage/runtime 错误，非法 backend 由
    `DpuConfig` 校验；补 preset/quick 解析测试。
  - DmaPort 安全 world：`components/accel/rhetsim-dpu-sapphire/src/endpoint.rs`
    与 `components/virtio/rhetsim-virtio/src/pci.rs` 非 slot realize 分支不再
    硬编码 `SecurityWorld::Normal`，使用 `ctx.world`（与 slot 分支一致）；
    补相应 world 传递单测/realizer 回归（若现有夹具可覆盖）。
  - DPU VF virtio-net INTx：
    `components/accel/rhetsim-dpu-sapphire/src/device.rs` 创建每个 VF
    virtio-net 时设置 endpoint 的 host-assigned `interrupt_line`
    （u8 越界显式报错，与 PF virtio-blk 一致），使 MSI-X 关闭时 INTx 可
    投递；补 VF INTx fallback 回归测试。
- 文档：更新 `docs/design/cpu.md`（PC 环绕/宿主 fenv）、`docs/design/x86-kvm.md`
  与/或 `docs/design/interrupt.md`（DPU/KVM 接线边界）等受影响说明。

### Commit 5 — `fix(runtime): close resource cleanup and plugin boundary gaps`

- **qcow2 COW flush 错误不再静默**
  （`components/storage/rhetsim-disk-image/src/qcow2.rs` 及调用方）
  - `CowDisk::flush` 失败时保持 dirty 状态并允许后续显式重试；`Drop` 仍做
    最后 best-effort flush，但失败必须记录明确错误（不再 `let _ =` 吞掉），
    避免覆盖层 bitmap 未持久化却看似成功；在 virtio-blk/reset/shutdown
    可见的生命周期点调用 flush 并记录/传播失败（按现有 `BlockDevice` 错误
    通道，不改变 guest 可见状态机）。补 flush 失败后重试与 Drop 行为测试。
- **virtio-net slirp worker 清理与 join**
  （`components/net/rhetsim-virtio-net/src/user.rs`）
  - 用 RAII/guard 保证 `slirp_cleanup` 与 timer 释放即使在 worker panic
    展开时也执行；`UserBackend::Drop` 检查 worker join 结果并记录 panic
    错误，不再忽略 mismatch；补重复创建/Drop、panic 清理路径可测辅助与
    worker 队列关闭测试。
- **monitor / stdin / FIFO / KVM 串口线程可停止并 join**
  （`entry/rhetsim-cli/src/{dev_monitor.rs,qmp_monitor.rs,monitor/input.rs,monitor/runner.rs,boot/console.rs}`、`components/cpu/rhetsim-cpu-x86/src/kvm/run.rs`）
  - `DevMonitor`/`QmpMonitor` 保存 accept/reader/writer 句柄；`close()` 先
    设置 closing、关闭/唤醒各 client stream 与 listener/accept 循环，再
    join accept/reader/writer，避免关闭后线程 detached 仍访问状态。
  - `monitor/input.rs` 的 stdin reader 持有 stop 标志与 JoinHandle，轮询/
    可中断读取并在 session teardown 时停止、join；`boot/console.rs` 的
    interactive stdin 与 aux FIFO 线程同样由 `ConsoleState` 保存停止信号/
    句柄，在 Drop/结束时停止并 join（FIFO 打开/读取采用非阻塞+轮询或等价
    可取消路径，不能阻塞 join）。
  - x86 KVM `spawn_serial_input` 保存 JoinHandle 与 stop latch（或等价可
    停止读取），在 VM/CPU teardown/Drop 时停止并 join；不改变正常串口输入
    语义。补 monitor close、FIFO/stdin 可停止与 KVM 线程清理的可行单测。
- **插件 host ABI 边界**
  （`foundation/rhetsim-plugin-host/src/{host.rs,unit.rs,error.rs}`、
  `foundation/rhetsim-plugin-abi/include/rhetsim_plugin.h`、Plugin API/测试）
  - `userdata` 不再裸指针强转：宿主维护 live `HostEnv` 注册表（`Arc`/
    `Weak` + 地址查找），回调只解引用仍在注册表中的环境；伪造/已销毁
    userdata 返回 `RH_ERR_INVALID_ARG`（`now_ns` 返回 0、`trace_emit` 忽略），
    不产生 UB。`PluginUnit` Drop 注销环境；补伪造 `userdata`/销毁后回调测试。
  - `error` 指针不再对任意非空地址解引用/写入：host 回调以返回状态码为
    权威，仅在 `err` 指向宿主当前为该次插件调用拥有的 error buffer 时
    写回消息（其余指针忽略；Plugin API/插件本地 scratch 依返回码构造错误）；
    更新 ABI 注释、Plugin API `HostUnit` 错误路径与 C 插件伪造 error buffer 测试，
    v1 结构布局不变。
  - 声明 `IRQ_SOURCE` 的插件在 realize 时若声明的 port 没有对应 IRQ line，
    返回 `IrqNotFound`/`InvalidConfig` 而不是静默 `None`；`host_irq_set`
    对未连接 line 返回错误码而非 `RH_OK`。补缺连接 realize 失败与
    unconnected callback 回归。
  - 检查 `termios`（`boot/console.rs`）与 `sigaction`（`entry/.../signals.rs`、
    `components/cpu/rhetsim-cpu-x86/src/kvm/smp.rs`）返回值：termios 获取/
    设置失败不进入 raw 模式（仅恢复已成功设置的终端），信号安装失败记录
    并/或向调用方返回错误，不再静默忽略。
- **文档与回归**
  - 更新 `docs/design/runtime-safety.md` 与
    `docs/architecture/component-kit-abi.md`：明确 host 侧 `catch_unwind`
    只是对 Rust 插件 panic 的防御性兜底，非 Plugin API/`extern "C"` panic 跨 FFI
    仍是 UB；补充 userdata/error 指针契约与 `IRQ_SOURCE` 失败策略。
  - 审计评审 §3.8“测试盲区”：批次 1–4 已补 blk 畸形 descriptor、JIT 预算/
    混合 scope/PMP/FLR 等测试；本批次补 CF8/CFC 部分宽度与上述 Low 项回归，
    不重复已有覆盖。
- 验证：disk-image/virtio-net/cpu-x86/cli/plugin-host/plugin-abi/plugin 与
  根测试 target 的 fmt、clippy、定向测试（含 KVM 仅在 `/dev/kvm` 可用的
  测试路径按既有 skip 规则）。

## 不在本批次（边界）

- 不新增设备/平台/扩展，不改变 `docs/design/*` 冻结的对外契约语义（仅
  补清晰度与 Low 修正）；不拆 core/control 超大 crate。
- 不重写 entry 的 `quick.rs`/`replay.rs`/`run_document.rs`；只把 boot 规划/
  DTB helper 移入 realizer、收敛 `boot/plan.rs` 并冻结行数基线（如需继续
  迁移，后续单独批次）。
- 不要求把 `embedded_platforms.rs` 编译期 TOML 目录拆成新 crate（见决策点
  4）；不把 `rhetsim-acpi` 的 `SystemDescSink`/错误依赖从 kit 拆分（见
  决策点 3）。
- 不重做 DPU/SR-IOV、TrustZone、完整 SMMU 或 fdt/dtb 重写。

## 每批统一验证

- `cargo fmt --all -- --check`（含 `templates/timer`、
  `templates/plugin-timer-rs` 若触及模板）；
- 各提交受影响 crate `cargo clippy --all-targets --no-deps -- -D warnings`；
- `RHETSIM_SKIP_REPORT=/tmp/review-b5-skip.tsv cargo test --workspace --no-fail-fast`
  （基线 2068 passed / 0 failed / 2 ignored；skip report 仅 6 条允许项）；
- 静态门禁：`scripts/check-arch-contracts.py`、
  `scripts/check-component-deps.sh`、`scripts/check-layer-deps.sh`、
  `scripts/check-doc-crates.py`、`scripts/check-skip-report.py --self-test`；
- `./run.sh test isa riscv-virt`（171 p-tests）与
  `PATH=$HOME/.local/opt/dtc-1.6.1/usr/bin:$PATH ./run.sh test difftest riscv-virt`
  （168/171，3 项 profile 排除不变）；
- 若触及模板/插件：`templates/timer`、`templates/plugin-timer-rs` 的 fmt、
  test（及 conformance 证据入口）；有 `/dev/kvm` 时回归 x86 KVM 组件/单元
  测试；
- dev-platform invariants（`check_5a_invariants.py`、
  `check_cpu_mod_invariants.py`）、`./run.sh verify-lock`、`./run.sh status check`、
  `./run.sh test smoke` 在 pin/收口阶段执行（需用户明确 `pin`）。

## 实施前需确认的决策点

1. **提交拆分**：按上表 5 个逻辑提交实施（前 3 个架构边界清理，后 2 个
   Low 清理），是否接受？
2. **嵌套 composite 子域 id**：root 子域保持 `unit.id`，嵌套子域使用单段
   确定式 id（建议 `"{parent_id}-{unit_id}"`，`parent` 字段表达层级）并在
   冲突时报错；展开采用 worklist 至不动点并设深度/数量上限、检测自引用
   模板。是否接受该 id 规则与上限策略（初值如深度 16）？
3. **foundation 边界范围**：ACPI loader 策略与 `FirmwareAcpi` 迁到
   `rhetsim-cpu-x86`，`rhetsim-acpi` 只留通用容器/布局/校验；conformance
   kit 只留报告与序列化、`Conformance::run` 不隐式写文件而由 simulator/
   调用侧显式写证据；暂不拆 `rhetsim-acpi` 对 kit 的契约依赖。是否接受？
4. **manifest/entry 范围**：把 `plans/boot_plan.rs`、DTB CPU 节点计数 helper
   与 CLI `boot/plan.rs` 的 boot 规划逻辑迁入 realizer，manifest 删除
   `plans`/`rhetsim-fdt` 依赖；`embedded_platforms.rs` 保留为 loader 内嵌
   声明数据；本轮不重写 quick/replay/run_document，是否接受在
   `check-arch-contracts.py` 加 entry 行数 ratchet 预算基线（提取后当前值
   不增长）？
5. **templates 合并语义**：统一为 remove-then-push（同 id 覆盖后移到层末尾），
   与 units 和 `manifest-composition.md` 一致，是否接受？
6. **插件 error 指针策略**：host 回调不再写任意插件传入的 `err`，只返回
   状态码并仅对宿主当前拥有的 error buffer 写消息；`userdata` 用 live
   注册表校验而非裸解引用；v1 结构布局不变但收紧行为，是否接受？

相关：[[review-2026-12-22-plan]]、`docs/reviews/2026-12-22-simulator-review.md`、
[[review-2026-12-22-b4]]、[[review-2026-12-22-b5]]。
