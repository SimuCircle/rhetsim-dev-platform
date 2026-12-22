---
name: p4-closeout
description: "P4 收口：发布自动化（release.yml + publish-release.sh + validation-only dispatch）与运行隔离（端口分配、cgroup 限制、bwrap/OCI sandbox、isolation gate）"
metadata:
  type: project
---

# P4 收口：发布自动化与运行隔离（2026-12-23）

## 结论

P4 完成，覆盖发布自动化和运行隔离两块：

- **P4a 发布自动化**：`.github/workflows/release.yml` 在 dev 容器中执行完整
  release gate，按 `RELEASE_TOKEN` 发布 `SimuCircle/rhetsim` 与
  `SimuCircle/rhetsim-dev-platform` 的 GitHub Release；本地保留
  `scripts/publish-release.sh`（默认 dry-run，`--execute` 执行）。
  `b5c73ff` 增加 validation-only dispatch：当 `v<version>` 已指向旧 commit
  而 workflow_dispatch 的 `publish=false` 时，自动传
  `--allow-existing-tag` 并把资产写到
  `workspace/dist/releases/validation-<commit>/`；`publish=true` 则提前失败，
  要求先 bump `env/sdk.toml` 或从 tag commit 运行。
- **P4b 运行隔离**：`4904d9d` 在 `scripts/instance-run.sh` 接入端口分配、
  cgroup 资源限制和可选 sandbox，并新增 `./run.sh test isolation`。

## 使用要点

- **端口分配**：配置/参数中使用 `{port:NAME}`（例如
  `socket-listen:127.0.0.1:{port:net}`）。全局锁在
  `workspace/locks/ports.lock`，租约记录于 `workspace/locks/ports.json`；
  `start` 展开占位符并导出 `RHETSIM_PORT_<NAME>` 与
  `RHETSIM_PORTS_FILE`。每个 run 的映射写入
  `run/sessions/<run-id>/ports.json`；死 PID 租约自动回收，退出/clean/destroy
  释放。
- **cgroup 限制**：`[limits]`（`cpus`/`memory`/`pids`/`io_weight`）或
  `--cpus`/`--mem-limit`/`--pids`/`--io-weight`；`--no-limits` 关闭，
  `--cgroup-mode auto|direct|systemd` 选择后端。可写 cgroup v2 时直接写入
  文件；rootless 时走 `systemd-run --user --scope`，scope 内校验 controller
  确实生效，未委派时 fail closed（rootless 桌面通常只委派 memory/pids，
  CPU/IO 需要委派或设置 `RHETSIM_CGROUP_BASE`）。
- **sandbox**：`--sandbox=bwrap|oci|auto` 或 `[run] sandbox`。`bwrap` 使用
  只读根文件系统、可写 `workspace/` 和 `rhetsim-runs/`、隔离
  user/pid/ipc/uts/cgroup 命名空间、保留 host 网络并透传 `/dev/kvm`；
  `oci` 复用容器镜像/运行时（`RHETSIM_SANDBOX_IMAGE`，默认
  `RHETSIM_CONTAINER_IMAGE`/`rhetsim-dev-platform:local`），同路径挂载仓库、
  host 网络、`/dev/kvm`、`RHETSIM_SANDBOX_MOUNTS`。OCI 下限制交给容器运行时；
  宿主新 glibc 构建的二进制需用 bwrap 或在镜像内构建。
- **metadata**：session 目录持久保存 `ports.json`、`pid`，运行时可写入
  `limits.json`、`sandbox.json`；`run.json` 记录 argv、ports、limits 与 sandbox。

## 验证与 CI

- `./run.sh test isolation` 覆盖并发端口分配/失效回收、`instance-run`
  占位符端到端、配置 sandbox、非法 limit/backend 拒绝、cgroup 限制探测
  （无权限时自动 skip）、bwrap 与 fake OCI（含 limit 参数）。
- `.github/workflows/build.yml` 的 `smoke` job 安装 bubblewrap 后运行该门禁。
- 本地已通过 `./run.sh test isolation`、`./run.sh test smoke`、
  `./run.sh status check`；P4a workflow shell/YAML 片段已做静态检查，并用当前
  `v0.3.2 -> b7a038e` 验证了 validation-only 分支。

## 限制/后续

- 真实 GitHub Release（`v0.3.2`）与 software-platform consumer CI 仍需用户
  配置 `RELEASE_TOKEN` 或登录 `gh` 后触发；P3 因此保持 In progress。
- P4a workflow 尚未在 GitHub Actions 实跑；可在 UI 以 `publish=false`
  触发 validation-only dispatch 验证完整流水线。

相关：[[dev-container-image]]、[[sdk-release-chain]]、[[dev-platform-layout]]。
