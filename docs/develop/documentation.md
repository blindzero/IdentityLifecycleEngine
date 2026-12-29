---
title: Writing documentation
sidebar_label: Documentation
---

## Summary

Rules for the Markdown files in `docs/`, `README.md` and `examples/README.md`. Rules for comment-based help and inline
comments are in the [style guide](../../STYLEGUIDE.md).

## Principles

1. **One fact, one place.** Other pages link to it.
2. **One page, one purpose.** Each page has one of the [page types](#page-types).
3. **Write what the reader needs to act.** Delete text that repeats the heading, gives general advice or announces what
   follows.
4. **Reference pages are complete, all other pages are short.** Generate reference content from the code where possible.
5. **Every example runs.** A test plans it.
6. **Short sentences, active voice, one term per thing.** A sentence has 25 words or less.

## Page types

The types follow [Diátaxis](https://diataxis.fr/). The front matter field `doc_type` names the type.

| `doc_type` | Reader's question | Fixed sections | Not allowed |
| --- | --- | --- | --- |
| `tutorial` | "Show me how it works" | Goal, Steps, Result, Next | Options, alternatives |
| `how-to` | "How do I do X?" | Goal, Before you start (optional), Steps, Result (with a check) | Background, complete lists of options |
| `reference` | "What exactly is Y?" | Summary, table or schema, example | Advice, reasons |
| `explanation` | "Why is it like this?", "How does it fit together?" | Free, one topic | Steps, option tables |
| `navigation` | "Where do I go?" | List of links with one line each | Own content |

- The title of a how-to names a task: "Skip a step for protected accounts", not "Conditions".
- A new how-to for users is in `docs/use/how-to/`. In the sidebar, how-tos are in the group "How-to guides".
- Split, move or delete a page that fits no type. Explanation is not the place for everything else.
- A page without `doc_type` is not converted yet. Exceptions: the generated pages of the commands, and this page.

## Templates

### How-to

````markdown
---
title: Skip a step for protected accounts
doc_type: how-to
---

## Goal

One or two sentences: the result, not the way.

## Before you start

- What must exist. Leave the section out if there is nothing.

## Steps

1. Do this.

   ```powershell
   # Complete example
   ```

2. Do that.

## Result

How to check that it worked, with the command and the expected output.
````

A tutorial has the sections `Goal`, `Steps`, `Result` and `Next`. `Next` is a list of links.

### Reference

````markdown
---
title: Conditions
doc_type: reference
---

## Summary

One to three sentences: what it is and where it is used.

## Operators

| Key | Type | Required | Default | Description |
| --- | --- | --- | --- | --- |

## Example

```powershell
# Complete example
```
````

The sections between `Summary` and `Example` depend on the subject. Provider pages use their
[own template](../reference/providers/_provider-name_template.md).

## Terms

<!-- vale IdLE.Terms = NO -->
<!-- vale IdLE.Names = NO -->

| Use | For | Do not use |
| --- | --- | --- |
| planning, during planning | The phase in which `New-IdlePlan` builds the plan | plan time, planning time, plan build |
| execution, during execution | The phase in which `Invoke-IdlePlan` runs the steps | run time, runtime, execution time, invoke time |
| request, lifecycle request | The object from `New-IdleRequest` | LifecycleRequest |
| step type | The value of `Type`, for example `IdLE.Step.EmitEvent` | StepType |
| provider alias | The key of a provider in the map for `-Providers` | provider name |
| target system | The system that a provider changes | endpoint, external system |
| context resolver, condition, precondition, template | The concepts, in lower case. For the key, write `Condition`. | template substitution |
| quick start | The first tutorial | quickstart, QuickStart |
| PowerShell 7 | The required version, with a minor version only if it matters | PowerShell Core, PowerShell 7.x |

<!-- vale IdLE.Terms = YES -->
<!-- vale IdLE.Names = YES -->

The last column applies only to the meaning in the column "For". Some of its words are correct in another meaning. A host
has a runtime, an API has an endpoint, and an HR system is an external system.

Names of commands, parameters, files and URLs stay as they are.

Names in examples:

| Target system | Provider alias | Auth session name |
| --- | --- | --- |
| Active Directory | `Identity` | `AD` |
| Entra ID | `Identity` | `MicrosoftGraph` |
| Exchange Online | `ExchangeOnline` | `ExchangeOnline` |
| Entra Connect | `DirectorySync` | `DirectorySync` |

If one workflow uses Active Directory and Entra ID, the aliases are `AD` and `Entra`.

## Format

- The title is in the front matter. Do not repeat it as a heading.
- Notes use the Docusaurus syntax (`:::note`, `:::warning`).
- No emoji, no `---` between sections.
- Workflow examples are indented with 2 spaces. Paths use `/`.
- If the address of a page changes, add a redirect in `website/docusaurus.config.js`.

## Vale

[Vale](https://vale.sh/) checks how a page is written. It does not check if the content is correct, complete or
duplicated. The rules are in `tools/vale/styles/IdLE/`.

| Rule | Finds |
| --- | --- |
| `Terms` | Words from the column "Do not use" that are wrong in every context |
| `Names` | Names from the code that are not marked as code, for example `StepType`, and wrong spelling of IdLE |
| `Filler` | Filler words and announcements |
| `SentenceLength` | Sentences with more than 25 words |
| `Sections` | An unknown `doc_type`, missing fixed sections or a wrong order |

All findings are warnings. CI shows them as annotations, but only for the lines in `docs/` that a pull request changes.
Findings of the rule `Sections` are always shown for a changed page.

To check complete pages locally, [install Vale](https://vale.sh/docs/install) and run:

```powershell
vale docs README.md examples/README.md
```

If a finding is wrong, change the rule.

## Examples

`tests/Examples/DocumentationPages.Tests.ps1` reads all code blocks with the language `powershell`, also on generated pages:

| Example | Check |
| --- | --- |
| Workflow, step or list of steps | IdLE plans it. The request gets a value for every key that the example uses. |
| Other PowerShell code | The syntax is valid. |

It also checks:

- Every `IdLE.Step.*` name in the text is a step type, or an event type from the tables in `docs/extend/events.md`.
- Every provider page has the sections of the template and lists all step types that the provider supports.

For a page with expected results, add a test to `tests/Examples/DocumentationExamples.Tests.ps1`. To check all pages:

```powershell
pwsh -NoProfile -File ./tools/Invoke-IdlePesterTests.ps1 -TestPath tests/Examples/DocumentationPages.Tests.ps1
```

## Generated references

Do not edit these files. Change the comment-based help, run the generator and commit the result in the same pull request.

| Files | Source | Generator | Run it after a change to |
| --- | --- | --- | --- |
| `docs/reference/cmdlets.md`, `docs/reference/cmdlets/` | Help of the exported commands | `tools/Generate-IdleCmdletReference.ps1` | Exported commands, their parameters or help |
| `docs/reference/steps.md`, `docs/reference/steps/` | Help and metadata of the step types | `tools/Generate-IdleStepReference.ps1` | Step types, their `With` keys, metadata or help |

```powershell
pwsh -NoProfile -File ./tools/Generate-IdleCmdletReference.ps1
pwsh -NoProfile -File ./tools/Generate-IdleStepReference.ps1
```

The pages of the commands have the usual structure of PowerShell help. The pages of the step types follow the type
`reference`. Their generator reads these parts of the help and fails if one is missing:

| Part of the help | Used for |
| --- | --- |
| `.SYNOPSIS` | One sentence for the reader of a workflow, also in the list of all step types |
| `.DESCRIPTION` | What else the reader needs. No internals: the provider contract is a comment in the code. |
| `.PARAMETER With` | One line `- <Key>: <description>` for each key, also for nested keys such as `Config.Mode`. Type, default and allowed values come from the `StepMetadataCatalog.psd1`. |
| `.EXAMPLE` | A step without empty lines. With more than one example, the first line is the title: `# <title>` |
| `.OUTPUTS` | One line `- Data.<Key>: <description>` or `- State.<Key>: <description>` for each value in the result |

CI also runs the generators. The jobs "Verify cmdlet reference is up to date" and "Verify step reference is up to date"
fail if a file changes.

The cmdlet reference needs the module `platyPS`. The generator installs it with `-InstallPlatyPS`. CI uses the version
that is pinned in `.github/workflows/ci.yml`, because another version can format the pages differently. To upgrade it,
change the pin and commit the regenerated pages in the same pull request.

A new page also needs an entry in `website/sidebars.js`.

## Documentation versions

The website shows the documentation of the latest release under `/docs` and the documentation of `main` under `/docs/next`.
There is one snapshot per minor version. Until the first snapshot exists, `/docs` shows `main`.

- `tools/New-IdleDocsVersion.ps1` creates the snapshot during a [release](./releases.md).
- Pre-releases and patch versions have no snapshot of their own.
- To correct the documentation of a released version, change the page in `docs/` and in
  `website/versioned_docs/version-<Version>/`. The embedded templates are in `website/versioned_examples/`.

## Docs audit

```powershell
pwsh -NoProfile -File ./tools/Test-DocsConsistency.ps1 -DocsPath ./docs -WebsitePath ./website
```

| Check | Finds | Result in CI |
| --- | --- | --- |
| Orphan docs | Pages that are not in `website/sidebars.js` | Error |
| Internal links | Relative links and `/docs/...` links without a target file, on all pages. Anchors are not checked. | Error |
| MDX risks | Text that MDX reads as code, for example `<name>` or braces outside of code | Error |
| Long pages | Pages with 350 lines or more | Warning |

For pages that `website/docusaurus.config.js` excludes from the website, only the links are checked. The report is written to
`artifacts/docs-audit.json`.
