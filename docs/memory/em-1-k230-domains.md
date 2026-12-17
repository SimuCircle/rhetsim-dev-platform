---
name: em-1-k230-domains
description: EM-1 K230：soc/little/big 共享设备域、per-domain clock、声明式 IPCM Channel 与双 UART batch 测试（Option A，无 adapter 折叠）
metadata:
  type: project
---

# EM-1 K230 域表达（F1.13；2026-12-17 改为共享设备执行域）

EM-1 把 canmv-k230 从“单一 flat RISC-V 机器 + CLI 资产参数”提升为
Domain/ExecutionScope/Boundary/Power 契约表达。2026-12-17 第 4 步（方案 A）
移除了 `em1.rs` per-machine 折叠：K230 按声明拓扑执行，root 是共享设备域，
little/big 是带各自 CPU 与 boot 资产的 Local 执行域。

## 契约映射

```text
Domain(root)          soc / shared-device provider：DRAM/CLINT/PLIC/外设/buses
                      无 CPU、无 boot
Domain(little)        Local(Deterministic), shared_devices = { domain = "root" }
  units               rv-core0 (C908 小核)
  [domains.boot]      fw_jump.bin / Image / initramfs.cpio / k230.dtb
  clock               ratio 1/1, frequency_hz = 1600000000
Domain(big)           Local(Deterministic), shared_devices = { domain = "root" }
  units               rv-core1 (C908-V 大核)
  [domains.boot]      big-core-fw_payload.bin @ 0x200000
  clock               ratio 1/1, frequency_hz = 1600000000
Boundary(ipcm0)       Channel, declarative = true, little ↔ big
PowerGrant(ipcm0 a)   little → big, actions = ["off", "on"]（仅声明）
IrqRoute              provider CLINT/PLIC 的 HartIrqProvider 视图 + local_core_view
```

- `shared_devices = { domain = "root" }` 是通用共享设备组合：Realizer 把
  root 的 MemBus 静态映射复制到 little/big 的独立地址空间（同一 target
  句柄），暴露 provider 的 `HartIrqProvider` 视图，并按规范域顺序分配连续
  hart index / bus initiator（little=0、big=1）。共享域不能是 Passive，
  必须拥有 Local scope；provider 必须非 Passive 且声明 MemBus。
- Provider 的 `sys-bus` initiators 仍可引用 little/big 内的 CPU：验证器允许
  provider MemBus 引用 `shared_devices` 指向 provider 的域内 Unit。
- little/big 的 boot 资产在各自 `[domains.boot]`，由 Realizer 的
  `BootProtocol` 直接加载到共享 DRAM（显式地址；little 的显式 DTB CPU 数按
  共享组总 CPU 数校验）。
- `[domains.clock]` 是 per-domain clock 引用：从绑定 scope 的 ClockDomain
  派生，可带 ratio/frequency；`--list-domains` 显示 `clock=1/1@1600000000Hz`。
  Passive 域禁止声明时钟，比例/频率必须非零。
- CLI boot 对共享设备组建立一个 `FreeRunningPlatformGroup`：每个执行域有自己
  的 scope/FreeRunningScope（独立 slice，little 绑定主 UART0，big 输出由
  profile aux UART3 drain），timer/IRQ provider 与 CLINT 共享；设备 wake
  广播到组内所有活跃 scope；总指令预算由 hooks 在所有共享 scope 上累计执行。
- root 无 CPU/no boot：`--print-expanded` 保留 authored 拓扑；
  `--list-domains`/`--list-scopes` 显示 root scope 0、little scope 1、
  big scope 2（均 deterministic）。boot 日志：
  `shared-device execution domains: 2 (provider=root)`、
  `shared-device domain 'little' entry 0x08000000 ...`、
  `shared-device domain 'big' entry 0x00200000 ...`。
- IPCM 仍用声明式 Channel（`declarative = true`）：只宣称
  `sync + power_control`，不生成 side view/window；vendor IPCM 数据面与
  mailbox（PLIC 109–112）仍由设备模型承载。
- `[[power_grants]]` 表达 little 对 big 的电源授权；当前仍只声明与
  `--list-power` 可见。

## Manifest 生成

`scripts/tests/em-1.sh` 从构建出的 `bin/platform.toml` 执行
`--print-expanded`，删除 flat manifest 的顶层 `[boot]`，把 `rv-core0` /
`rv-core1` 的 unit 块分别移入 little/big，添加 `shared_devices` / `clock`、
各自 `[domains.boot]`、ipcm0 与 grant。生成的 `bin/em-1.toml` 与 boot 资产
同目录，因此 boot 路径都是 manifest 相对路径。

## 测试

`./run.sh test em-1 canmv-k230`：

1. 生成 manifest；
2. 预检：`Domains (3)`、root `parent=-`、little/big
   `execution=local(deterministic) units=1 ... shared=root
   clock=1/1@1600000000Hz`、`Execution scopes (3)` 且 little/big 独立 scope、
   ipcm0 declarative `sync,power_control`、两侧 `window=-`、
   `ipcm0 side a -> big actions=off,on`；
3. 直接调用 CLI（不经 instance-run，避免它注入 `--firmware` 等）：
   `--batch --no-init-early-stop --steps 2000000000 --uart-log
   <linux> --aux-uart-log <rt> --log-file <sim>`；
4. 门槛：UART0 `Linux version` + `RHETSIM_INIT_OK`；UART3 `msh />`；
   sim 日志有 `boot asset plan: 3 domain(s)`、`active child domains: 2`、
   `shared-device execution domains: 2 (provider=root)`、little/big
   entry 行、`boundaries: 1 (0 root side views)`、`Boot SUCCESS`。
   `Canaan K230 big core (RT-Smart)` / `RT-SMART Hello RISC-V` 只作诊断。

## 限制

- 大核电源门控/RunGate 未接；grant 只表达。IPCM 数据面仍是 vendor 设备。
- boot 路径的共享设备组要求 provider 为 `root` 且共享域是 root 的直接子域；
  Realizer/Validator 的共享设备组合本身支持任意祖先 provider，但 CLI boot
  只实现 root provider 形态。
- 共享设备 kernel 域必须提供显式 DTB（共享组生成 DTB 未实现）。
- root 承担 soc provider 角色是 v2 root id 约束下的表达。

## 提交

- rhet-sim：F1.13.1 `0bd1876`（声明式 Channel）、F1.13.2 `e2667b8`
  （EM-1 adapter/boot）；2026-12-17 第 4 步方案 A `e6ce875`（移除 adapter、
  加入 shared_devices / DomainClock / FreeRunningPlatformGroup），已推送
  `origin/dev`；dev-platform pin 更新为 `e6ce875`。
- dev-platform：`test(em-1): boot K230 through the domain contract`；第 4 步同步
  脚本断言并随 pin 批次推送。

相关：[[dc-1-x86-dpu]]、[[manifest-authoring-model]]、
[[k230-dual-console]]、[[active-child-boot]]、[[post-review-work-plan-2026-12-17]]。
