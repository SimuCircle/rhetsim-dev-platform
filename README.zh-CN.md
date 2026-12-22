# RhetSim 开发平台

[English](./README.md) | 简体中文

[RhetSim](https://github.com/SimuCircle/rhetsim) 的源码/构建域：拉取固定版本的组件源码，
构建交叉工具链、模拟器、固件、内核和 initramfs，运行相互隔离的实例，并发布
rhetsim 与 SDK env 发布资产，供 `rhetsim-software-dev-platform` 消费。

> **语言说明：** 英文版 [`README.md`](README.md) 是 GitHub 默认入口，两份 README
> 同步维护；内部计划与知识库以中文文档为准，运行状态以
> [`docs/status/status.json`](docs/status/status.json) 为准（生成状态块位于英文
> README.md 顶部）。

新用户建议先看一页总图：[`docs/project-map.md`](docs/project-map.md)。

## 目录

```text
env/        声明式环境定义（版本、配置、补丁、实例）
scripts/    可执行编排（构建、实例、发布、测试）
tools/      可选维护工具（工具链、initramfs 重建）
software/   客户机/裸机软件（端点固件、客户机驱动）
repos/      拉取的组件源码（gitignored；worktree 母体）
workspace/  实例与构建产物（gitignored）
docs/       操作/参考/状态文档以及 docs/memory/ 知识库
.claude/    项目 skill 和共享 Claude 配置
```

这里的 `tools/` 是可选的维护工具；rhetsim 仓库的 `tools/` 是模拟器调试/测试入口，
`templates/` 是作者模板。

构建输入只放在 `env/`；`scripts/` 把定义变成 `workspace/` 下的产物。`repos/` 和
`workspace/` 永远不提交。

## 快速开始

```bash
./run.sh check-host
./run.sh fetch
./run.sh verify-lock
./run.sh create riscv-virt
./run.sh build riscv-virt
./run.sh start riscv-virt
```

迁移阶段复用现有构建产物：

```bash
./run.sh create riscv-virt
./run.sh build riscv-virt --reuse-existing /path/to/rhet
./run.sh start riscv-virt --batch
```

`--reuse-existing` 会原样使用旧目录树（包括内嵌 initramfs 的旧内核）；要验证
外部 initrd 布局请用 `./run.sh build`。

`./run.sh help` 列出所有命令；`make` 只是薄别名。默认实例是 `riscv-virt`。

## 容器 / devcontainer

固定版本的 Ubuntu 22.04 镜像已提供 libslirp、dtc、RISC-V 交叉工具链和 Rust，
无需用户本地的 libslirp prefix 或 `PKG_CONFIG_PATH`：

```bash
./run.sh container build
./run.sh container                 # 挂载本仓库的 shell
./run.sh test container            # 构建 + 容器内 smoke 门禁
```

VS Code/Codespaces 可使用 `.devcontainer/devcontainer.json`。KVM、devcontainer
与 CI 细节见 [`docs/ops/container.md`](docs/ops/container.md)。

还提供一个全系统异构实例：

```bash
./run.sh create x86-kvm-dpu
./run.sh build x86-kvm-dpu
./run.sh start x86-kvm-dpu          # tmux：外层 x86 Linux | 内层 RISC-V UART
./run.sh test hetero-soc x86-kvm-dpu
```

`x86-kvm-dpu` 启动一个双控制台全系统：默认外层 x86 通过 OVMF 启动 AlmaLinux，
右侧面板是内层 RISC-V Linux UART，键盘输入转发到内层控制台；用 `C-b Left/Right`
切换面板。用 `--platform --scenario shell|virtio|inner|vdpa|sriov|baremetal`
可改为启动内置 BusyBox 场景之一。详见
[`env/instances/x86-kvm-dpu/README.md`](env/instances/x86-kvm-dpu/README.md)。

## 实例模型

每个实例都是一个可丢弃、自包含的环境：

```text
workspace/instances/<name>/
├── bin/      模拟器、固件、内核、DTB、initramfs
├── logs/     每次运行的 UART/sim/trace 日志（logs/latest 指向最近一次）
├── src/      按需为要修改的组件创建的 git worktree
├── config/   从 env/instances/<name>/ 物化而来
└── run/      持久磁盘 overlay 和每次运行的状态
```

- 实例定义版本化在 `env/instances/<name>/`。
- 同一实例默认只允许一个 active run（`run/lock`）；不同实例可以并行。
- 昂贵的构建产物放在 `workspace/shared/`，内容寻址、只读；实例 `bin/` 默认链接过去，
  `--copy` 则物化成独立副本。根文件系统是来自 `rhetsim-initramfs` 的**预构建资源**，
  平台不再构建它；OpenSBI 和 Linux 仍在本地构建，方便调试时模拟器与软件同步。
- 内核不内嵌根文件系统。rootfs 作为独立 initrd 通过模拟器的 `--initrd` 加载，
  修改 rootfs 不会触发内核重编。

## 构建与运行

- `./run.sh build <name>`：构建 `rhetsim`、OpenSBI 和 Linux，再组装预构建 rootfs；
  模拟器源码优先使用实例 worktree `workspace/instances/<name>/src/rhetsim`。
- `./run.sh start <name>`：交互式启动模拟器。
- `./run.sh start <name> --batch`：非交互运行，日志写入
  `workspace/instances/<name>/logs/<run-id>/uart.log`。
- 实例可在 `[distro]` 中声明发行版启动，并用 `[run] boot = "distro"` 或
  `--distro` 选择；`./run.sh start <name> --distro` 会启动该镜像（virtio-mmio 或
  virtio-pci）而不使用平台 initramfs，`build` 会物化匹配的
  `bin/fw_jump.distro.bin`。`--platform` 选择内置 kernel/initramfs。参见
  [`env/instances/riscv-virt/README.md`](env/instances/riscv-virt/README.md)。
- `./run.sh test boot <name>`：启动 Linux 并检查 `RHETSIM_INIT_OK` 标记；`--` 后可传
  模拟器参数，例如 `./run.sh test boot <name> -- --no-jit`。
- `./run.sh test sim`：在实例 `src/rhetsim` worktree 里跑
  `cargo test --workspace`。
- 其他测试套件包括 `x86`、`hetero-soc`、`k230`、`boot-matrix`、`isa`、
  `difftest`、`smp`、`evidence`，closeout/门禁套件（`a2-closeout` …
  `a7-guest-hotplug`、`cli-ux-closeout`、`sdk-release`）以及 benchmark
  （`bench --runs N`、`--compute`、`--compute-smp`、`--intbench`）。完整命令、
  参数、CI workflow 与诊断见 [`docs/ops/testing.md`](docs/ops/testing.md)。
- 实例级组件补丁放在 `env/instances/<name>/patches/<component>/`；构建时在临时
  worktree 中应用，并计入组件 build ID。

详见 [`docs/ops/build.md`](docs/ops/build.md)、[`docs/ops/testing.md`](docs/ops/testing.md)、
[`docs/ops/architecture.md`](docs/ops/architecture.md)。

## SDK 发布

发布链产出两个资产：

- `rhetsim-<version>-<arch>.tar.gz`（模拟器二进制 + manifest），发布到
  `SimuCircle/rhetsim` 的 GitHub Release；
- `rhetsim-sdk-env-<version>.tar.gz`（env 定义、构建脚本、每实例配置摘要与
  外部资源引用），发布到 `rhetsim-dev-platform` 的 Release。

`./run.sh test sdk-release --version <version> --instance riscv-virt --tag` 会重建并
启动实例、确定性打包两个资产、校验解包内容并创建 annotated tag。脚本不调用
`gh`；打包脚本的 `--dry-run-publish` 打印手动发布命令。

`rhetsim-software-dev-platform` 下载这两个资产，用同一套构建脚本搭出 SDK 开发
环境并发布场景 SDK。发布链与 SDK 布局契约见
[`docs/ops/release.md`](docs/ops/release.md)。

不要把大二进制提交进 git：通过 GitHub Releases 或软件平台的下载脚本分发。

## Claude 资产

- 提交规范和工作边界：[`CLAUDE.md`](CLAUDE.md)。
- 项目 skill：`.claude/skills/`（`bootstrap`、`build`、`run-debug`、`release`、
  `memory-sync`）。
- 项目知识库：[`docs/memory/MEMORY.md`](docs/memory/MEMORY.md)。

本机 Claude memory 目录软链到 `docs/memory/`，因此记忆更新会随仓库版本化。

## 许可证

Apache-2.0。Copyright 2026 OpenFunTech。RhetSim 在
[SimuCircle 社区](https://github.com/SimuCircle) 中开发；见 [NOTICE](NOTICE)。
