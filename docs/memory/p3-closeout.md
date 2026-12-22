---
name: p3-closeout
description: "P3 收口：SDK 发布资产（CLI/env）与 software-platform consumer CI（v0.3.3 发布、GitHub Actions 验证与 consumer 闭环）"
metadata:
  type: project
---

# P3 收口：SDK 发布资产与 consumer CI（2026-12-23）

## 结论

P3 完成：dev-platform 发布 `rhetsim-0.3.3-x86_64.tar.gz` 到
`SimuCircle/rhetsim` Release、`rhetsim-sdk-env-0.3.3.tar.gz` 到
`SimuCircle/rhetsim-dev-platform` Release（版本与资产归属见
[[sdk-release-chain]]）；software-platform consumer CI 下载两个已发布资产，
构建 env、编译并启动 `hello`、打包验证场景 SDK，全部通过。

## 发布资产（v0.3.3）

- CLI `rhetsim-0.3.3-x86_64.tar.gz`（6,919,693 bytes，sha256
  `98ffff456a05b3db49c00ceb3b59c4bf52c203f47db7ba27000e8cbda7c2fb46`）
  → `SimuCircle/rhetsim` Release `v0.3.3`（target `b42d33e8affc`）。
- env `rhetsim-sdk-env-0.3.3.tar.gz`（203,344 bytes，sha256
  `d055b922f4943fea321f198fde5bb2090dbcf281cfd4d46de78b3d27617414dc`）
  → `SimuCircle/rhetsim-dev-platform` Release `v0.3.3`（produced at
  dev-platform `b56ace0`，annotated tag `v0.3.3`）。
- `env/sdk.toml` 版本 `0.3.3`（`b56ace0`）；software 仓默认版本同步
  `0.3.3`（`400eecd`）。

## 验证与 CI

- release validation-only run `51148360444`（v0.3.2，`bb7d5f7`）通过：
  result passed，digest `fnv1a64:9ce7e3a38fdcc9ef`。
- release validation-only run `51150416708`（v0.3.3，`b56ace0`，
  `publish=false`）通过；artifact `rhetsim-release-v0.3.3`。
- publish run `51151445997` 在 `Publish GitHub Releases` 因容器缺 `gh` 失败
  （tag `v0.3.3` 已推送）；用本地 `./scripts/publish-release.sh --version
  0.3.3 --execute` 基于同一 run artifact 发布并校验 provenance（tag
  `v0.3.3` → `b56ace0`、CLI manifest → `b42d33e`）。
- 修复：`f283732` safe.directory、`6f6ee17` gate `shell: bash`、`bb7d5f7`
  env verifier 允许缺失 host-local 资源（software 同步 `5efae07`）、
  `2267ea6` 发布 provenance 校验、`b676b55` workflow 安装 `gh`、
  `bae8306` consumer 使用 `GHCR_TOKEN` 拉取私有镜像。
- consumer CI run `51156211410`（`version=0.3.3`，software `bae8306`）成功
  （5m26s）；artifact `consumer-ci-evidence`，`local-loop.json`
  `result: passed`，digest `fnv1a64:5f6ddd1848254428`；产出
  `rhetsim-riscv-virt-env0.3.3-sdk-hello-v0.0.1.tar.gz`。
- 本地 `scripts/tests/smoke.sh` / status check 通过。

## 限制/后续

- software 仓场景 SDK 真实 GitHub Release 发布尚未实现（`publish-sdk.sh`
  仅 dry-run，consumer CI 只做 `publish_dry_run`），见
  [[scenario-sdk-publish-followup]]。
- `v0.3.3` 的 publish Actions run 仍为 failure（手工补发）；`b676b55` 的
  `gh` 安装步骤尚未在真实 `publish=true` 路径验证。发布流程的 tag/publish
  顺序、CI 环境外部资源 checksum（均为 `exists:false`/null）与个人
  token 凭据（`RELEASE_TOKEN`/`GHCR_TOKEN`、GHCR 私有包）留待后续收尾。
- `SimuCircle/rhetsim-software-dev-platform` 是 software 仓 canonical 路径
  （本地 remote `hetworld/rhetsim-software-dev-platform` 重定向至它）。

相关：[[sdk-release-chain]]、[[p4-closeout]]、[[scenario-sdk-publish-followup]]。
