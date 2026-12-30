---
title: Release IdLE
sidebar_label: Releases
doc_type: how-to
---

## Goal

A new version is on GitHub, and a stable version is also in the PowerShell Gallery. For the meaning of version numbers and
tags, see [Versions and compatibility](./compatibility.md).

## Before you start

- You need the right to push tags and to approve the environment `psgallery-prod`. This environment contains the secret
  `PSGALLERY_API_KEY`.
- For a stable release, the workflow **Integration tests** must be green on `main`. The release workflow does not check it.

## Instructions

1. Create a branch, for example `release/v1.2.0`, and set the version of all modules. Do not edit the manifests by hand.

   ```powershell
   pwsh -NoProfile -File ./tools/Set-IdleModuleVersion.ps1 -TargetVersion 1.2.0
   ```

   For a pre-release, use the version without the label: `1.2.0` for `v1.2.0-rc.1`. For the next pre-release of the same
   version, this instruction is not necessary.

2. Only for a new minor or major version, not for a pre-release: create the
   [snapshot of the documentation](./documentation.md#documentation-versions).

   ```powershell
   npm ci --prefix website
   pwsh -NoProfile -File ./tools/New-IdleDocsVersion.ps1 -Version 1.2
   ```

3. Merge the changes with a pull request, and wait until CI on `main` is green. If the pull request contains a snapshot,
   continue immediately: the website already shows the new version.

4. Optional: test the package without a tag. Start **Actions → Release → Run workflow** for `main`. As the tag name, use
   the new version with a label, for example `v1.2.0-dryrun`. Leave `publish_release` and `publish_psgallery` on
   **false**. The files of the release are in the artifacts of the run.

5. Create the tag on the newest commit of `main` and push it:

   ```bash
   git checkout main
   git pull --ff-only
   git tag -a v1.2.0 -m "IdLE v1.2.0"
   git push origin v1.2.0
   ```

   The [release workflow](./ci.md#release-workflow) checks the version, builds the ZIP file and creates the release on
   GitHub. Then it builds the package for the PowerShell Gallery and tests the installation.

6. For a stable release, approve the job for the PowerShell Gallery in the run of the workflow.

## Result

```powershell
Find-Module -Name IdLE | Select-Object Version, PublishedDate
```

The version is in the PowerShell Gallery and on the page
[Releases](https://github.com/blindzero/IdentityLifecycleEngine/releases). A pre-release is only on GitHub.

If the workflow fails, do not delete or reuse the tag. Correct the error on `main` and create a new tag, for example
`v1.2.1`.
