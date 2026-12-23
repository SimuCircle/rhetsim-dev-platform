---
name: scenario-sdk-publish-followup
description: "后续待实现：software-dev-platform 场景 SDK 真实 GitHub Release 发布与 v0.3.3 发布流程遗留项"
metadata:
  type: project
---

# Scenario SDK 发布后续（2026-12-23 记录，待实现）

## 确认的发布归属

- `rhetsim-dev-platform` 构建产出并发布开发资产：
  - `rhetsim-<version>-<arch>.tar.gz` → `SimuCircle/rhetsim` 的 `v<version>` Release；
  - `rhetsim-sdk-env-<version>.tar.gz` → `SimuCircle/rhetsim-dev-platform` 的
    `v<version>` Release。
- `SimuCircle/rhetsim-software-dev-platform` 负责发布场景 SDK：
  `rhetsim-<instance>-env<env-version>-sdk-<scenario>-v<sdk-version>.tar.gz`，
  tag `<instance>-sdk-<scenario>-v<sdk-version>`。

## 当前状态

- dev-platform v0.3.3 两个 Release 已发布（CLI 在 `SimuCircle/rhetsim`，env 在
  `SimuCircle/rhetsim-dev-platform`），consumer CI run `51156211410` 通过
  （`local-loop.json` result=passed，digest `fnv1a64:5f6ddd1848254428`）。
- software 仓的 consumer loop 只做到 `package` + `verify` + `publish_dry_run`
  （`scripts/publish-sdk.sh` 只打印 `gh release create`，不创建 Release）；
  `SimuCircle/rhetsim-software-dev-platform` 目前没有 GitHub Release。

## 待实现（后续）

1. **场景 SDK 真实发布**（2026-12-23 已设计，尚未开始实现）：
   - 目标：让 `rhetsim-software-dev-platform` 能把打包好的场景 SDK 发布到
     `SimuCircle/rhetsim-software-dev-platform` 的
     `<instance>-sdk-<scenario>-v<sdk-version>` Release；默认仍为 dry-run，
     实际发布必须显式 opt-in/确认。
   - `scripts/publish-sdk.sh`：默认 dry-run；新增 `--execute`（和显式
     `--dry-run`）；默认 `REPO` 改为 canonical
     `SimuCircle/rhetsim-software-dev-platform`；`--execute` 前校验
     archive/`.sha256` 存在且校验和一致、manifest 的
     `instance`/`scenario`/`sdk_version`/`env_version` 与参数一致、
     `provenance.software_platform_commit == git HEAD` 且工作区干净；需要
     `gh` + `GH_TOKEN`；无 release 时 `gh release create`，已存在时
     `gh release upload --clobber`；notes 包含组件 provenance 与 manifest
     说明。
   - `scripts/tests/local-loop.sh`：增加 `--publish`（默认关闭），开启后把
     `publish_dry_run` 步骤替换为真实 `publish_sdk`；`consumer-ci.sh` 透传。
   - `.github/workflows/consumer.yml`：`workflow_dispatch` 增加 `publish`
     boolean input（默认 false）；`permissions` 增加 `contents: write`
     （同仓发布用内置 `GITHUB_TOKEN` 即可）；publish=true 时增加
     `Install GitHub CLI` 步骤（dev 容器镜像不含 `gh`）并传 `--publish` +
     `GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}`；支持 `repository_dispatch`
     payload 的 `publish`。
   - 文档/测试：更新 software 仓 README 的发布用法/默认 dry-run/显式 opt-in；
     `bash -n`/shellcheck、已有产物 dry-run、fake `gh` shim 验证 `--execute`
     参数与失败分支；真正发布 `hello/0.0.1` 需用户再次明确确认。
2. **v0.3.3 发布流程遗留**：
   - Actions run `51151445997` 在 `Publish GitHub Releases` 因容器缺 `gh` 失败，
     之后用本地 `publish-release.sh --execute` 补发；`b676b55` 已加 `gh` 安装步骤，
     但尚未在真实 `publish=true` 路径重新验证；
   - workflow 先 `Push release tag` 再发布，失败会留下“tag 已推、Release 未发”
     状态且同版本不能在 main 新提交重跑；考虑调整顺序/可重试恢复；
   - CI 构建的 env manifest 中外部资源全为 `exists:false, size/sha256:null`
     （verifier 已放宽），需决定是否要求发布 manifest 带资源校验和或调整文档契约；
   - `RELEASE_TOKEN` / `GHCR_TOKEN` 目前是个人 OAuth token，`consumer.yml` 硬编码
     `username: Leo-Hou`；GHCR 包因组织策略不能设 public，考虑仓库授权或
     fine-grained PAT。

相关：[[sdk-release-chain]]、[[p4-closeout]]、[[dev-platform-architecture]]。
