---
title: Testing
doc_type: reference
---

## Summary

IdLE uses [Pester](https://pester.dev/) for tests and PSScriptAnalyzer for static analysis. The normal tests need no other
systems and run on Windows and Linux.

## Commands

| Task | Command |
| --- | --- |
| All tests | `pwsh -NoProfile -File ./tools/Invoke-IdlePesterTests.ps1` |
| One folder or file | `pwsh -NoProfile -File ./tools/Invoke-IdlePesterTests.ps1 -TestPath tests/Steps` |
| Tests with coverage | `pwsh -NoProfile -File ./tools/Invoke-IdlePesterTests.ps1 -EnableCoverage` |
| Static analysis | `pwsh -NoProfile -File ./tools/Invoke-IdleScriptAnalyzer.ps1` |

The scripts install the pinned versions of the tools. If you change a version, say so in the pull request. With `-CI` they
write the same files as in CI, see [CI workflows](./ci.md).

## Folders

| Folder in `tests/` | Content |
| --- | --- |
| `Core/` | Engine: planning, execution, conditions, templates, redaction |
| `Steps/` | Step types |
| `Providers/` | Providers and their adapters |
| `ProviderContracts/` | Tests that every provider of a kind must pass |
| `Packaging/` | Manifests, exported commands, release files, CI scripts |
| `Examples/` | Workflows in `examples/` and examples in the documentation |
| `Integration/` | Active Directory provider with AD LDS, see [Integration tests](#integration-tests) |
| `fixtures/` | Files for tests |

Every test file starts with `tests/_testHelpers.ps1`, except for `Integration/`. It loads the other helpers.

## What to test where

Every fact has one place where it is tested. More tests of the same fact make changes harder without finding more bugs.

| Subject | Where | Not again in |
| --- | --- | --- |
| Validation of `With`, provider resolution, authentication, handler results | `Core/StepContract.Tests.ps1` | step tests |
| Required keys and default alias of built-in steps | table in `Core/StepContract.Tests.ps1` | step tests |
| Behavior of a step (what it calls, `Changed`, events) and rules that only this step has | `Steps/` | provider tests |
| Common provider behavior | `ProviderContracts/` | provider tests |
| Provider-specific behavior (identity lookup, attributes, permissions) | `Providers/` | step tests |
| Requests of an adapter and its handling of errors | `Providers/`, real adapter with a stub for the external command | provider tests with a mock adapter |
| Manifests, exported commands, bundle content | `Packaging/` | all other tests |
| Behavior of the real `ActiveDirectory` cmdlets | `Integration/` | provider tests with stubs |

- Use `-ForEach` tables for variants of the same rule.
- Test error messages by their code or key words, not by the full text.
- Do not wait in real time. Mock `Start-Sleep`.
- Start a new process (`Invoke-IdleIsolatedPwsh`) only if the test needs a clean session.

**Coverage** shows where tests are missing. It is not a target. The provider adapters (`New-Idle*Adapter.ps1`) call real
systems. Tests can replace the external command, but they do not show how the real system behaves. For Active Directory,
the integration tests cover this in part. For Entra ID and Exchange Online, only the calls and the handling of errors are
tested, with stubs. Test changes to these adapters by hand against a test environment. The live validation for 1.0 is tracked in
[#374](https://github.com/blindzero/IdentityLifecycleEngine/issues/374).

## Tests against real systems

Choose the first option that is possible:

1. The real system, if it costs nothing and nobody has to maintain a server. For Entra ID, see
   [#420](https://github.com/blindzero/IdentityLifecycleEngine/issues/420).
2. An official tool or component of the vendor, for example AD LDS.
3. Stubs of the external commands. Declare only parameters and values that the vendor documents.

Do not write own servers that simulate a system. They need maintenance and do not show how the real system behaves.
Error handling (outages, throttling, "already a member") always needs stubs, because real systems do not reliably produce
these errors on demand.

## Integration tests

`tests/Integration` runs the Active Directory provider with the real `ActiveDirectory` module against AD LDS, a
lightweight directory service of Windows Server. The workflow `integration.yml` sets it up on a GitHub-hosted runner, on
every push to `main` and on demand. It is not a check of pull requests, so look at the result after you merge a change to
the provider.

The normal test run does not include these tests. To run them locally, you need a Windows Server that you can throw away:

```powershell
$env:IDLE_TEST_AD_SERVER = ./tests/Integration/Start-IdleAdLds.ps1
./tools/Invoke-IdlePesterTests.ps1 -Integration
```

AD LDS is not a domain controller. Not covered: lookup by `sAMAccountName`, "change password at next logon", password
policies of the domain and primary groups.

## Provider contract tests

A provider contract test checks the inputs, the results, the errors and the capabilities that the engine and the steps
expect. The mock provider and the providers for Active Directory, Entra ID and Entra Connect run them without a real system.
Use them for your own provider too.

## Example

A test for a step type. `Invoke-IdleTestStepHandler` calls the step as the engine does.

```powershell
BeforeAll {
    . (Join-Path $PSScriptRoot '../_testHelpers.ps1')
    Import-IdleTestModule
}

Describe 'IdLE.Step.DisableIdentity' {
    It 'disables the account' {
        $context = [pscustomobject]@{ Providers = @{ Identity = New-IdleMockIdentityProvider } }
        $step = @{ Name = 'Disable'; Type = 'IdLE.Step.DisableIdentity'; With = @{ IdentityKey = 'mpower' } }

        $result = Invoke-IdleTestStepHandler -Context $context -Step $step

        $result.Changed | Should -BeTrue
    }
}
```
