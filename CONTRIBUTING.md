# Contributing to IdLE

Thank you for your help. Be respectful and constructive.

## Issues

Report a vulnerability as described in [SECURITY.md](SECURITY.md), not in an issue.

- **Bug:** steps to reproduce, expected and actual behavior, version of PowerShell and operating system
- **Enhancement:** the problem that it solves, why it fits the [concepts](docs/about/concepts.md), effects on existing
  workflows and hosts

## Setup

You need Git and PowerShell 7. The scripts install Pester and PSScriptAnalyzer in the versions that CI uses.

```powershell
git clone https://github.com/blindzero/IdentityLifecycleEngine.git
cd IdentityLifecycleEngine
pwsh -NoProfile -File ./tools/Invoke-IdlePesterTests.ps1
pwsh -NoProfile -File ./tools/Invoke-IdleScriptAnalyzer.ps1
```

`artifacts/` contains generated files. Do not commit it.

## Branches

Create a branch from `main` with the name `<prefix>/<issueNumber>-<short-description>`, for example
`feature/292-step-handler-registration-via-catalog`. Without an issue, omit the number.

| Prefix | Use for |
| --- | --- |
| `feature/` | New functions |
| `fix/`, `hotfix/` | Bug fixes, urgent fixes for a released version |
| `ci/` | CI workflows and build tools |
| `docs/` | Documentation only |
| `chore/` | Maintenance, for example dependencies |
| `release/` | Release preparation, for example `release/v1.2.0` |

## Commits

One logical change per commit, in English: `<area>: <short description>`, for example
`core: add strict workflow validation`.

## Pull requests

Open the pull request against `main` as a draft, and mark it as ready when it is complete and CI is green. External
contributors use a fork. Keep it small: one issue or one topic. Describe the change and name the issue.

### Definition of Done

- All tests pass. New behavior has tests, and a bug fix has a test that failed before.
- PSScriptAnalyzer reports nothing new.
- The code follows [STYLEGUIDE.md](STYLEGUIDE.md).
- The [concepts](docs/about/concepts.md) and the [security rules](docs/about/security.md) are still true.
- Exported functions have comment-based help.
- The documentation is up to date, see [Documentation](docs/develop/documentation.md).
- The required checks pass, see [CI workflows](docs/develop/ci.md).
