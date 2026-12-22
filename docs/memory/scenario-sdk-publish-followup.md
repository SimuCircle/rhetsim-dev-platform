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

1. **场景 SDK 真实发布**：在 software 仓增加显式 opt-in 的发布流程（例如
   `consumer.yml` / 单独 workflow 的 `publish=true` input，或发布脚本 `--execute`），
   要求显式用户确认；发布到 `SimuCircle/rhetsim-software-dev-platform` 的
   `<instance>-sdk-<scenario>-v<sdk-version>` Release，默认仍保持 dry-run。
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
