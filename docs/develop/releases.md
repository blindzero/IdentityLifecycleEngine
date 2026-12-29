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

## Steps

1. Create a branch, for example `release/v1.2.0`, and set the version of all modules. Do not edit the manifests by hand.

   ```powershell
   pwsh -NoProfile -File ./tools/Set-IdleModuleVersion.ps1 -TargetVersion 1.2.0
   ```

   For a pre-release, use the version without the label: `1.2.0` for `v1.2.0-rc.1`. For the next pre-release of the same
   version, this step is not necessary.

2. For a new minor or major version, create the [snapshot of the documentation](#documentation-versions). This is not
   necessary for pre-releases and patch versions.

3. Merge the changes with a pull request, and wait until CI on `main` is green.

4. Optional: [test the package](#test-the-package) without a tag.

5. Create the tag on the newest commit of `main` and push it:

   ```bash
   git checkout main
   git pull --ff-only
   git tag -a v1.2.0 -m "IdLE v1.2.0"
   git push origin v1.2.0
   ```

   The workflow **Release** checks the release, builds the package, tests the installation and creates the release on
   GitHub.

6. For a stable release, approve the job for the PowerShell Gallery in the run of the workflow.

## Result

```powershell
Find-Module -Name IdLE | Select-Object Version, PublishedDate
```

The version is in the PowerShell Gallery and on the page
[Releases](https://github.com/blindzero/IdentityLifecycleEngine/releases). A pre-release is only on GitHub.

## Checks of the release workflow

| Check | If it fails |
| --- | --- |
| The tag is on the newest commit of `main` | Create a new tag on this commit |
| `ci.yml` is green for this commit | Wait for the run, or fix the error with a pull request |
| All modules have the version of the tag | Set the version with a pull request, then create a new tag |
| The package can be published to a local repository, installed and imported | Look at the job `psgallery_local_test` |

Do not delete or reuse a tag. A published release is not changed: correct an error with a new patch version.

## Test the package

Start the workflow by hand: **Actions → Release → Run workflow**. Use the branch `main` and a tag name such as
`dryrun-20260101`. Leave `publish_release` and `publish_psgallery` on **false**. The package is in the artifacts of the run.

To see only the list of files:

```powershell
pwsh -NoProfile -File ./tools/New-IdleReleaseArtifact.ps1 -Tag v1.2.0-test -ListOnly
```

`tools/New-IdleModulePackage.ps1` builds the package for the PowerShell Gallery. It copies the modules from the list
`NestedModules` in `src/IdLE/IdLE.psd1` into one folder and changes the paths in the manifest.

## Documentation versions

The website shows the documentation of the latest release under `/docs` and the documentation of `main` under `/docs/next`.
There is one snapshot per minor version. Until the first snapshot exists, `/docs` shows `main`.

Create the snapshot in the last pull request before the tag, and create the tag immediately after the merge. The website
already shows the new version then.

```powershell
npm ci --prefix website
pwsh -NoProfile -File ./tools/New-IdleDocsVersion.ps1 -Version 1.2
```

Commit the changes in `website/`. To correct the documentation of a released version, change the page in `docs/` and in
`website/versioned_docs/version-<Version>/`. The embedded templates are in `website/versioned_examples/`.
