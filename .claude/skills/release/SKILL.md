---
name: release
description: Package and publish the RhetSim rhetsim-cli and SDK env release assets. Use when producing a release for rhet-sim-dev-platform or handing assets to rhet-sim-software-dev-platform.
---

# Release

The dev-platform publishes two assets; `rhetsim-software-dev-platform` builds
and publishes SDKs from them.

1. Require a clean tree and verify the lock:
   ```bash
   ./run.sh verify-lock
   ```

2. Run the release gate (rebuilds and boots the instance, packages both
   assets twice, verifies the extracted archives and tags the commit). The
   release version is `[sdk] version` in `env/sdk.toml`; scripts read it by
   default, and an explicit `--version <version>` must match it:
   ```bash
   ./run.sh test sdk-release --instance riscv-virt --tag
   ```
   Outputs:
   - `workspace/dist/releases/rhetsim-cli-<version>-x86_64.tar.gz`
   - `workspace/dist/releases/rhetsim-sdk-env-<version>.tar.gz`
   - `workspace/instances/<name>/logs/sdk-release/sdk-release.{json,md}`

   To re-validate the pipeline on a newer commit after `v<version>` already
   exists, add `--allow-existing-tag` (no `--tag`): the tag must still be
   annotated, the publication dry-run is skipped and the report marks the run
   `validation_only`. Those assets are evidence only, never published to that
   tag; they go to `workspace/dist/releases/validation-<commit>/`, leaving the
   official release directory untouched.

3. Inspect the evidence and dry-run publication:
   ```bash
   ./scripts/package-rhetsim-release.sh --dry-run-publish
   ./scripts/package-sdk-env.sh --dry-run-publish
   ```

4. Publish manually after `gh auth login` (use `<version>` from
   `env/sdk.toml`):
   ```bash
   gh release create v<version> <archive> <archive.sha256> \
       --repo SimuCircle/rhetsim --target <rhetsim commit>
   gh release create v<version> <archive> <archive.sha256> \
       --repo SimuCircle/rhetsim-dev-platform --target <dev-platform commit>
   ```
   Never run `--execute` or publish without an explicit user request.

5. The software platform downloads both assets, verifies them, builds the SDK
   development environment, and its consumer gate must download, compile and
   boot before announcing an SDK release.

Rules:
- Never commit large binaries or `workspace/` to git.
- Keep `manifest.json` (components, checksums, host requirements, licenses,
  per-instance digests and resource references) with every asset; it is the
  release contract.
- Include GPL source-availability information for Linux/BusyBox/OpenSBI.
- Tag the dev-platform commit that produced the assets; do not move release
  tags.
- Images and firmware are referenced with SHA-256, never bundled.
