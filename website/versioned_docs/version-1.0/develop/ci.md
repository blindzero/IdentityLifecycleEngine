---
title: CI workflows
doc_type: reference
---

## Summary

Two checks of a pull request are required for a merge: **CI Gate** and **Claude review**. The branch must also be up to date
with `main`, and all review threads must be resolved. The rules of the branch also block errors from GitHub Code Quality.

## CI Gate

The workflow `.github/workflows/ci.yml` starts for every pull request. Its first job maps the changed files to areas. Only
the jobs of these areas run.

| Area | Files | Jobs |
| --- | --- | --- |
| `code` | All files except `docs/**`, `website/**` and `*.md`, and documentation files that a test reads | Pester, PSScriptAnalyzer |
| `reference` | `src/**`, `tools/**`, `docs/reference/**` | Checks of the generated references |
| `site` | `docs/**`, `website/**`, `examples/workflows/templates/**`, `tools/**` | Docs audit with a test of the examples, Vale (warnings only), website build |

- Unknown files count as `code`. Changes to `.github/workflows/**` and pushes to `main` run everything.
- **CI Gate** is the last job. It fails if a job failed, or if a job was skipped although its area is affected.
- The mapping is in `tools/Get-IdleCiScope.ps1`. If a test starts to read a documentation file, add the file to the list in
  this script. Exception: `tests/Examples/DocumentationPages.Tests.ps1` runs in the docs audit job.
- A new job must be in the `needs` list and in the checks of the job **CI Gate**.

The pull request shows the results of the tests and the coverage. The findings of PSScriptAnalyzer are in the log of its job,
and for `main` also in the code scanning of GitHub. The files are in the artifacts of the run:

| File in `artifacts/` | Content |
| --- | --- |
| `test-results.xml` | Test results (JUnit) |
| `coverage.xml` | Code coverage (JaCoCo) |
| `pssa-results.json`, `pssa-results.sarif` | Findings of PSScriptAnalyzer |

## Claude review

The workflow `.github/workflows/claude-review.yml` reviews every pull request that is not a draft and whose branch is in
this repository. It starts when the pull request becomes ready, and again after every push. So open pull requests as drafts,
and mark them as ready when no further push is planned.

- Findings are `CRITICAL`, `MAJOR`, `MINOR` or `NIT`. Only `CRITICAL` fails the check.
- If both attempts fail, for example because of a timeout, the check passes with a warning in the summary of the job.
- The review uses the Claude plan of the maintainer (secret `CLAUDE_CODE_OAUTH_TOKEN`). If the secret does not exist or
  this review gives no verdict, for example at a usage limit, a second step repeats it with API credits and the run shows a
  warning.
- Drafts, pull requests of Dependabot and from forks are skipped. A maintainer reviews forks.
- The criteria are in `.claude/skills/idle-pr-review/SKILL.md`. The review uses the version of the base branch, so a change
  of the criteria works only after the merge.

To get the same review for your local changes, use the skill in [Claude Code](https://code.claude.com/):

```text
/idle-pr-review
```

## Mentions of Claude

The workflow `.github/workflows/claude.yml` answers if you write `@claude` in one of these places:

- Title, description or comment of an issue
- Comment or review of a pull request, but not its title or description

In a pull request it can also commit changes to the branch. This works only for people with write access.

It uses the Claude plan too if the secret exists, otherwise API credits. It does not change to API credits at a usage limit,
because a second run could repeat changes.

## Release workflow

The workflow `.github/workflows/release.yml` starts for tags that begin with `v`, or by hand. For a tag, it first checks:

| Check | Correction |
| --- | --- |
| The tag is on the newest commit of `main` | New tag on this commit |
| `ci.yml` is green for this commit | Pull request |
| All modules have the version of the tag | Pull request with `tools/Set-IdleModuleVersion.ps1` |

Then the jobs run in this order:

1. `release` builds the ZIP file.
2. `psgallery_local_test` builds the package for the PowerShell Gallery, publishes it to a local repository, installs it and
   imports it.
3. `github_release` creates the release on GitHub with the ZIP file. In a run by hand, only with `publish_release`.
4. `psgallery` publishes a stable version in the PowerShell Gallery.

If a job fails, the jobs after it do not run. Nothing is published before the test passes.

- `tools/New-IdleReleaseArtifact.ps1` builds the ZIP file for GitHub. With `-ListOnly` it shows only the list of files.
- `tools/New-IdleModulePackage.ps1` builds the package for the PowerShell Gallery. It copies the modules from the list
  `NestedModules` in `src/IdLE/IdLE.psd1` into one folder and changes the paths in the manifest.
- Only a stable tag starts the job for the PowerShell Gallery, or a run by hand with a stable tag name and
  `publish_psgallery`. The job waits for the approval of the environment `psgallery-prod`.

## Example

A pull request changes only `docs/about/concepts.md`. The area is `site`, so the docs audit, Vale and the website build run.
Pester and PSScriptAnalyzer are skipped, and **CI Gate** passes.

If it also changes `docs/use/providers.md`, Pester and PSScriptAnalyzer run too, because a test reads this page.
