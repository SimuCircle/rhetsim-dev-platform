---
name: scenario-sdk-publish-followup
description: "发布后续状态：场景 SDK v0.0.1（env 0.0.7）与 v0.0.2（env 0.0.8）均已发布，v0.0.8 与 release.yml publish=true 复验完成；待凭据收尾"
metadata:
  type: project
---

# Scenario SDK 发布后续（2026-12-23 记录，2026-12-24 更新：v0.0.1/v0.0.2 与 v0.0.8 发布完成）

## 确认的发布归属

- `rhetsim-dev-platform` 构建产出并发布开发资产：
  - `rhetsim-<version>-<arch>.tar.gz` → `SimuCircle/rhetsim` 的 `v<version>` Release；
  - `rhetsim-sdk-env-<version>.tar.gz` → `SimuCircle/rhetsim-dev-platform` 的
    `v<version>` Release。
- `SimuCircle/rhetsim-software-dev-platform` 负责发布场景 SDK：
  `rhetsim-<instance>-env<env-version>-sdk-<scenario>-v<sdk-version>.tar.gz`，
  tag `<instance>-sdk-<scenario>-v<sdk-version>`。

## 当前状态（2026-12-24）

- dev-platform v0.0.7 两个 Release 已发布（CLI 在 `SimuCircle/rhetsim`，env 在
  `SimuCircle/rhetsim-dev-platform`），consumer CI run `51156211410` 通过
  （`local-loop.json` result=passed，digest `fnv1a64:5f6ddd1848254428`）。
- **场景 SDK 真实发布已完成（2026-12-24）**：
  - software 仓 consumer workflow dispatch `version=0.0.7`、`publish=true`；
    首次 run `51475588697` 因容器默认 shell 为 `sh`、不支持发布步骤中的 bash
    数组而失败；修复 `c036b9f`（该 step 增加 `shell: bash`）后 run
    `51475954789` 成功（4m1s，`publish_sdk` passed，local-loop digest
    `fnv1a64:da19bba5eacc8644`），容器内 `Install GitHub CLI` 步骤通过；
  - 已创建 Release：`SimuCircle/rhetsim-software-dev-platform`
    tag `riscv-virt-sdk-hello-v0.0.1`（target `c036b9f`），资产
    `rhetsim-riscv-virt-env0.0.7-sdk-hello-v0.0.1.tar.gz`（8,235,073 bytes）
    与 `.sha256`，notes 记录 provenance（software `c036b9f`、dev-platform
    `b56ace0`、rhetsim `b42d33e`，build `bebfcbcf…`）。
- **v0.0.8 发布与 `release.yml` `publish=true` 复验完成（2026-12-24）**：
  - `env/sdk.toml` 升到 `0.0.8`（`78bcc31`，已 push）；dispatch
    `release.yml`（ref `main`，`version=0.0.8`，`publish=true`）run
    `51476961806` 成功（2026-12-24T00:51:47Z–01:05:40Z，约 13m53s）：
    Release gate、容器内 `Install GitHub CLI`、`Push release tag`
    （annotated `v0.0.8` → `78bcc31`）、`Publish GitHub Releases` 全部通过；
    v0.0.7 资产未改动；
  - 发布 `SimuCircle/rhetsim` Release `v0.0.8`：CLI
    `rhetsim-0.0.8-x86_64.tar.gz`（6,921,010 bytes）+ `.sha256`，target
    `192fc3b1`（rhetsim pin），tag message sha256 `36df5cb67f4d…`；
  - 发布 `SimuCircle/rhetsim-dev-platform` Release `v0.0.8`：env
    `rhetsim-sdk-env-0.0.8.tar.gz`（204,669 bytes）+ `.sha256`，target
    `78bcc31`，tag message sha256 `3284815ef252…`；
  - run artifact `rhetsim-release-v0.0.8`（29,003,248 bytes）；
  - software 仓默认 env 版本同步 `0.0.8`：`scripts/fetch-release.sh`、
    `.github/workflows/consumer.yml`（默认 `version` 与示例）、`README.md`、
    `run.sh` 示例；首个已发布 SDK 仍为 env `0.0.7` / SDK `0.0.1`
    （`riscv-virt-sdk-hello-v0.0.1`）。
- **场景 SDK v0.0.2（env 0.0.8）发布完成（2026-12-24）**：
  - software 仓默认 SDK 版本升至 `0.0.2`（`aebe10e`，local-loop 包名按
    `RHETSIM_SDK_PACKAGE_VERSION` 推导）；`scripts/tests/publish-sdk.sh`
    参数化（`902fafd`，fixture 参数集中定义并派生包名/tag 断言）；
  - 首次 dispatch run `51604673647`（`version=0.0.8`, `publish=true`）在
    `build_env` 失败：CI 恢复了 0.0.7 的 `work/sources` 缓存，其中
    `rhetsim` 缺少新 pin `192fc3b1`，`git worktree add` 报
    `invalid reference`；修复 `a1b4c6c`：consumer workflow 移除跨版本
    `restore-keys`（只按精确 key 复用），`build-env.sh` 对隐式 source cache
    校验 lock 不匹配时自动 fetch 补齐 pinned refs；
  - 重新 dispatch run `51605192149`（`version=0.0.8`, `publish=true`）成功
    （5m10s，`publish_sdk` passed，local-loop digest
    `fnv1a64:2ed12a5611655062`）；容器内 `Install GitHub CLI` 通过；
  - 已创建 Release：`SimuCircle/rhetsim-software-dev-platform`
    tag `riscv-virt-sdk-hello-v0.0.2`（target `a1b4c6c`），资产
    `rhetsim-riscv-virt-env0.0.8-sdk-hello-v0.0.2.tar.gz`（8,238,040 bytes）
    与 `.sha256`，provenance：software `a1b4c6c`、dev-platform `78bcc31`、
    rhetsim `192fc3b1`（build `d72e1f39…`）；`v0.0.1` 资产保持不变。
- **场景 SDK 真实发布实现**（software 仓 `d3bb527` + `c036b9f` 修复）：
  - `scripts/publish-sdk.sh` 默认 dry-run，新增 `--execute`（和显式
    `--dry-run`）；默认 `REPO` 改为 canonical
    `SimuCircle/rhetsim-software-dev-platform`；dry-run 与 `--execute` 都校验
    archive/`.sha256` 校验和一致及 manifest 的
    `instance`/`scenario`/`sdk_version`/`env_version`；`--execute` 额外要求
    工作区干净、`provenance.software_platform_commit == git HEAD`、`gh` 与
    `GH_TOKEN`；release 不存在时 `gh release create`，已存在时
    `upload --clobber`，notes 含组件 provenance 与 manifest 说明；
  - `scripts/tests/local-loop.sh` 新增 `--publish`（默认关闭），开启后把
    `publish_dry_run` 替换为真实 `publish_sdk`；`consumer-ci.sh` 透传参数；
  - `.github/workflows/consumer.yml`：`workflow_dispatch` 新增 `publish`
    boolean（默认 false）、`permissions.contents: write`、publish=true 时安装
    `gh` 并传 `--publish` + `GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}`，支持
    `repository_dispatch` payload 的 `publish`；
  - `scripts/tests/publish-sdk.sh`（fake `gh` fixture）覆盖 dry-run、create、
    upload `--clobber` 与失败分支；README 更新；本地验证通过（未真实发布）。
- **dev-platform 发布遗留项已实现**（本仓 `6c5f127`）：
  - tag/publish 顺序与恢复：`Install GitHub CLI` 移到 `Push release tag` 前；
    元数据解析抽为 `scripts/release-meta.sh`；`publish=true` 且 `v<version>`
    已指向旧 commit 时自动 checkout tag commit 后再 gate/publish（不移动
    tag），`version` 输入也可指向已存在的 annotated tag；`publish=false` 的
    validation-only 行为不变；
  - manifest 外部资源契约（方案 A）：资源条目 `exists:false` 时 `size`/
    `sha256` MUST 为 `null`（verifier 强制并有负向测试），文档与打包脚本
    说明同步；
  - token/GHCR 文档：推荐 `RELEASE_TOKEN` 使用 fine-grained PAT（两仓
    `Contents: Read and write`）或 GitHub App token；私有 GHCR 包通过
    package settings 授权消费仓库或使用带 `read:packages` 的 fine-grained
    PAT，凭据用服务账号/`${{ github.actor }}`，不硬编码个人用户名；
  - `scripts/tests/release-publish.sh` 接入 smoke，覆盖 release-meta、
    fake `gh` create/upload/provenance 失败分支与 manifest 可空资源 verifier。

## 剩余待办（需用户确认/操作）

- **GitHub 凭据**：将 `RELEASE_TOKEN`/`GHCR_TOKEN` 从个人 OAuth token 换成
  fine-grained PAT 或 GitHub App；更新 repo secrets；处理 GHCR 私有包授权/
  visibility（组织策略不允许 public 时在 package settings 授予消费仓库读权限）。
- **软件仓 `consumer.yml`**：已将硬编码用户名改为
  `username: ${{ github.actor }}`（software `26748db`，2026-12-25 推送）；
  待凭据方案确定后复验 consumer workflow。
- 后续场景 SDK 重发沿用同一显式 opt-in（`publish=true` / `--execute`，已存在
  release 时 `upload --clobber`）；新场景 SDK 应 bump SDK 版本，避免覆盖已有
  `riscv-virt-sdk-hello-v0.0.1`/`v0.0.2` 资产。

相关：[[sdk-release-chain]]、[[p4-closeout]]、[[dev-platform-architecture]]。
