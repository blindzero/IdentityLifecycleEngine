# IdLE Style Guide

Rules for code in this repository. Rules for tests are in [Testing](docs/develop/testing.md), rules for documentation
pages in [Documentation](docs/develop/documentation.md).

## Principles

- Clarity over cleverness
- Fail early, with an error that says what to do
- Deterministic behavior, no hidden side effects, no global state

## PowerShell

- PowerShell 7 only
- 4 spaces, UTF-8, LF, one statement per line
- Functions: approved verb, singular noun, no abbreviations
- Comments explain why, not what
- PSScriptAnalyzer reports nothing new. The rules are in `PSScriptAnalyzerSettings.psd1`.

### Public functions

An exported function is a stable contract, see [compatibility rule](docs/develop/compatibility.md#compatibility-rule). Do not
export private functions.

The comment-based help contains `.SYNOPSIS`, `.DESCRIPTION`, `.PARAMETER`, `.EXAMPLE` and `.OUTPUTS`. The website shows
it, so run the [generator](docs/develop/documentation.md#generated-references) after a change.

### Frequent warnings of PSScriptAnalyzer

| Rule | Fix |
| --- | --- |
| `PSUseDeclaredVarsMoreThanAssignments` | Discard an output that you do not need with `$null = Verb-Noun` |
| `PSReviewUnusedParameter` | If a contract requires the parameter, write `$null = $ParameterName` at the start of the function. The attribute `SuppressMessageAttribute` does not always work in a `ScriptMethod`. |
| `PSAvoidUsingEmptyCatchBlock` | Write a message with `Write-Verbose` in the `catch` block |

If a fix would change the behavior, discuss it in the pull request before you suppress the warning.

## Architecture

- **Engine:** no user interface, no prompts, no web server
- **Configuration:** `.psd1` files with data only, no ScriptBlocks and no expressions
- **Steps:** idempotent, no authentication, write only the declared `State.*`. The engine validates `With` before it calls
  the step, so a step does not repeat this check.
- **Providers:** use the auth session from the `AuthSession` parameter, no sign-in of their own, can be mocked

Details: [steps](docs/extend/steps.md), [providers](docs/extend/providers.md), [events](docs/extend/events.md),
[security](docs/about/security.md)
