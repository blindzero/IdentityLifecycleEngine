# Contributing to IdentityLifecycleEngine (IdLE)

Thank you for your interest in contributing to **IdentityLifecycleEngine (IdLE)**! 🎉  
We welcome contributions that improve quality, stability, and maintainability.

This document follows common **GitHub open-source conventions** and explains **how to contribute**.
For detailed coding rules, see **STYLEGUIDE.md**.

---

## Code of Conduct

This project expects respectful and constructive collaboration.
(If a CODE_OF_CONDUCT.md is added, it applies to all contributors.)

---

## How Can I Contribute?

You can contribute by:

- Reporting bugs
- Suggesting enhancements
- Improving documentation
- Submitting pull requests

---

## Reporting Bugs

Please open a GitHub Issue and include:

- a clear and descriptive title
- steps to reproduce
- expected vs. actual behavior
- environment details (PowerShell version, OS)

---

## Suggesting Enhancements

Enhancement proposals should:

- explain the problem being solved
- explain why it fits IdLE’s architecture
- consider backward compatibility

---

## Development Setup

### Prerequisites

- PowerShell Core 7+
- Git
- Visual Studio Code (recommended)

### Recommended IDE & extensions (optional)

- Visual Studio Code
- Extensions:
  - PowerShell
  - EditorConfig
  - Markdown All in One

### Clone the Repository

```bash
git clone https://github.com/blindzero/IdentityLifecycleEngine.git
```

---

## Development Workflow

### Branching Model

- `main` → stable
- work branches: `<prefix>/<issueNumber>-<short-description>` (omit `<issueNumber>-` if there is no issue)

| Prefix | Use for |
| --- | --- |
| `feature/` | new functionality |
| `fix/` or `hotfix/` | bug fixes or urgent fixes for a released version |
| `ci/` | CI/CD workflows and build tooling |
| `docs/` | documentation only |
| `chore/` | maintenance (dependencies, cleanup, repo housekeeping) |

Example: `feature/292-step-handler-registration-via-catalog`

---

### Commit Messages

- Use clear, concise English
- One logical change per commit

Recommended format:

```shell
<area>: <short description>
```

Example:

```shell
core: add strict workflow validation
```

---

### Pull Requests

1. Fork the repository (if external contributor)
2. Create a feature branch
3. Make your changes
4. Add or update tests
5. Update documentation if needed
6. Open a Pull Request against `main`

Pull Requests must:

- have a clear description of changes
- reference related issues (if applicable)
- pass all tests
- follow STYLEGUIDE.md
- pass the two required status checks: **"CI Gate"** and **"Claude review"** (see below)

---

### CI gate

The workflow `.github/workflows/ci.yml` starts for every pull request. Its first job maps the changed files to areas,
and only the jobs of the affected areas run:

| Area | Files | Jobs |
| --- | --- | --- |
| `code` | every file except `docs/**`, `website/**` and `*.md`, plus documentation files that tests read | Pester, PSScriptAnalyzer |
| `reference` | `src/**`, `tools/**`, `docs/reference/**` | cmdlet and step reference checks |
| `site` | `docs/**`, `website/**`, `examples/workflows/templates/**`, `tools/**` | docs audit, website build |

- Unknown files count as `code`. Changes to `.github/workflows/**` and pushes to `main` run everything.
- The final job **"CI Gate"** is the only required check of this workflow. It fails if a job failed, or if a job was
  skipped although its area is affected.
- The mapping lives in `tools/Get-IdleCiScope.ps1`. If a test starts to read a documentation file, add that file to the
  list in this script. A new CI job must be added to the `needs` list and to the checks of the `CI Gate` job.

---

### AI review gate (Claude)

Every non-draft pull request from a branch in this repository is reviewed automatically by Claude
(workflow `.github/workflows/claude-review.yml`, required status check **"Claude review"**).

- Findings are posted as inline comments plus one summary comment by `claude[bot]`.
- Findings are classified as `CRITICAL`, `MAJOR`, `MINOR` or `NIT`. The verdict is `BLOCK` only if there is at least
  one `CRITICAL` finding (critical bug or security issue). `BLOCK` fails the check; everything else passes.
- If the review itself fails (authentication, turn limit, timeout), the check **passes** with a warning in the job
  summary ("Claude review did not complete"). A technical outage never blocks a merge.
- Draft PRs, Dependabot PRs and PRs from forks are skipped. Fork PRs are reviewed manually by a maintainer.
- The review criteria live in `.claude/skills/idle-pr-review/SKILL.md`. On pull requests, CI uses the version from
  the **base branch**, so changes to the skill only take effect after they are merged.

#### Running the review locally

With [Claude Code](https://code.claude.com/) (CLI or VS Code extension), open the repository root and ask for a review,
or invoke the skill directly:

```text
/idle-pr-review
```

Claude loads `CLAUDE.md` (which imports `AGENTS.md`) and applies the same criteria as CI to your local changes.

### Using `@claude`

Maintainers and collaborators can mention `@claude` in issue comments, PR comments, PR review comments, and issue
titles/bodies (workflow `.github/workflows/claude.yml`). Claude can answer questions and, on pull requests, commit
requested changes to the PR branch. Those commits trigger the review gate again.

Mentions by users without write access (author association other than `OWNER`, `MEMBER` or `COLLABORATOR`) do not
run Claude.

---

## Definition of Done

A contribution is complete when:

- all tests pass (`pwsh -NoProfile -File ./tools/Invoke-IdlePesterTests.ps1`)
- static analysis passes (`pwsh -NoProfile -File ./tools/Invoke-IdleScriptAnalyzer.ps1`)
- no concept rules are violated (see `docs/about/concepts.md`)
- no security or trust boundaries are violated (see `docs/about/security.md`)
- public APIs are documented (comment-based help for exported functions)
- documentation is updated where required:
  - README.md (only high-level overview + pointers)
  - docs/ (usage/concepts/examples)
  - provider/step module READMEs if behavior/auth changes

## Local quality checks

IdLE provides canonical scripts under `tools/` so you can reproduce the same checks locally that CI runs.

### Run tests (Pester)

Run the test suite:

- `pwsh -NoProfile -File ./tools/Invoke-IdlePesterTests.ps1`

To generate CI-like artifacts (test results + coverage) under `artifacts/`:

- `pwsh -NoProfile -File ./tools/Invoke-IdlePesterTests.ps1 -CI`

Outputs:

- `artifacts/test-results.xml` (JUnitXml)
- `artifacts/coverage.xml` (coverage report)

> **Note:** In CI, these artifacts are automatically published in GitHub's UI as checks and PR comments, so reviewers don't need to download artifacts to see test results or coverage.

### Run static analysis (PSScriptAnalyzer)

Run PSScriptAnalyzer using the repository settings:

- `pwsh -NoProfile -File ./tools/Invoke-IdleScriptAnalyzer.ps1`

To generate CI-like artifacts under `artifacts/` (including SARIF for GitHub Code Scanning):

- `pwsh -NoProfile -File ./tools/Invoke-IdleScriptAnalyzer.ps1 -CI`

Outputs:

- `artifacts/pssa-results.json` (summary)
- `artifacts/pssa-results.sarif` (SARIF)

The rule set is defined in `PSScriptAnalyzerSettings.psd1` at the repository root.
The runner pins tool versions for deterministic CI results; update pins intentionally and document the change in the PR.

> Note: `artifacts/` is a build output folder and should not be committed.

### PSSA guidance: avoiding common warnings

PRs must not introduce new PSSA warnings. Common patterns and how to handle them:

| Rule | Recommended fix |
|---|---|
| `PSUseDeclaredVarsMoreThanAssignments` | Replace `$result = Verb-Noun ...` with `$null = Verb-Noun ...` when the return value is intentionally discarded. |
| `PSReviewUnusedParameter` | For **intentionally unused** contract/interface parameters, add `$null = $ParamName` at the top of the function body. You may also apply `[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ParamName', Justification = '...')]` on the parameter declaration, but note that PSSA may not honor this attribute inside `ScriptMethod` scriptblocks — use `$null = $ParamName` as the reliable fix. |
| `PSAvoidUsingEmptyCatchBlock` | Add at a minimum a `Write-Verbose` or `Write-Debug` statement inside the `catch` block. |

If you encounter a warning that cannot be fixed without changing observable behavior, raise it in the PR for discussion before suppressing.

---

## Generated cmdlet reference (platyPS)

IdLE maintains a generated cmdlet reference under:

- `docs/reference/cmdlets.md` (index page)
- `docs/reference/cmdlets/*.md` (one file per cmdlet)

These files are generated from comment-based help in the PowerShell source. **Do not edit the generated files by hand.**
Instead, update the comment-based help of the relevant public function/cmdlet and regenerate the reference.

### platyPS version pinning

The cmdlet reference is generated using **platyPS**.

To ensure deterministic output across platforms and CI environments, the CI pipeline
**pins a specific platyPS version**.

Do not upgrade platyPS casually.

If you intentionally want to upgrade platyPS:

1. Update the pinned version in the CI workflow.
2. Regenerate the cmdlet reference locally using the same version.
3. Commit the regenerated files under `docs/reference/cmdlets/`.
4. Verify that CI passes without diffs.

This avoids documentation drift caused by formatting or template changes between platyPS versions.

### When to regenerate

Regenerate the cmdlet reference when you change any of the following for exported/public commands:

- Add/remove/rename a public cmdlet/function
- Add/remove/rename parameters (including parameter sets)
- Change comment-based help: synopsis/description/parameters/examples

### How to regenerate locally

From the repository root:

```powershell
pwsh ./tools/Generate-IdleCmdletReference.ps1
```

If `platyPS` is not installed yet, you can install it automatically (requires internet access):

```powershell
pwsh ./tools/Generate-IdleCmdletReference.ps1 -InstallPlatyPS
```

Commit the changed files under `docs/reference/` as part of the same PR that introduced the cmdlet/help changes.

### CI enforcement

The CI pipeline verifies that the generated cmdlet reference is up to date. If you change public cmdlets or their
comment-based help and forget to regenerate the docs, the job **"Verify cmdlet reference is up to date"** will fail.

To fix a failing PR:

1. Run the generator locally from the repo root:

   ```powershell
   pwsh ./tools/Generate-IdleCmdletReference.ps1
   ```

   If needed (first time only):

   ```powershell
   pwsh ./tools/Generate-IdleCmdletReference.ps1 -InstallPlatyPS
   ```

2. Commit the updated files under `docs/reference/` and push to your branch.

The check is part of the required [CI gate](#ci-gate). This ensures generated docs cannot drift from the exported cmdlets.

## Generated step reference

IdLE maintains a generated step reference under:

- `docs/reference/steps.md`

The file is generated from step implementations in `IdLE.Steps.*` and their comment-based help.
**Do not edit the generated file by hand.** Update the step help/source and regenerate the reference.

### When to regenerate

Regenerate the step reference when you change any of the following:

- Add/remove/rename a step implementation (`Invoke-IdleStep*`)
- Change step behavior that affects documented inputs (With.* keys), contracts, idempotency, or emitted events
- Update comment-based help of step implementations

### How to regenerate locally

From the repository root:

```powershell
pwsh ./tools/Generate-IdleStepReference.ps1
```

Commit the updated `docs/reference/steps.md` as part of the same PR that introduced the step changes.

### CI enforcement

The CI pipeline verifies that the generated step reference is up to date. If you change steps and forget to regenerate the docs,
the job **"Verify step reference is up to date"** will fail.

To fix a failing PR:

1. Run the generator locally:

   ```powershell
   pwsh ./tools/Generate-IdleStepReference.ps1
   ```

2. Commit the updated `docs/reference/steps.md` and push to your branch.

The check is part of the required [CI gate](#ci-gate).

## Documentation

Keep docs short and linkable:

- README.md: landing page (what/why + 30s quickstart + links)
- docs/: concepts, usage, examples (small focused pages)
- examples/: runnable scripts and workflow samples

Key links:

- Concepts: `docs/about/concepts.md`
- Security: `docs/about/security.md`
- Extensibility: `docs/extend/extensibility.md`
- Examples: `examples/README.md`
- Coding & in-code documentation rules: `STYLEGUIDE.md`

---

Thank you for contributing 🚀  
— *IdLE Maintainers*
