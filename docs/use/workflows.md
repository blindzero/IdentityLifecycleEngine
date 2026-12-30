---
title: Workflows
sidebar_label: Workflow file
doc_type: reference
---

## Summary

A workflow is a `.psd1` file that lists the steps for one lifecycle event. It contains only data: IdLE rejects
ScriptBlocks and PowerShell expressions. To learn how a workflow is planned and executed, start with the
[quick start](./quickstart.md).

## Keys of a workflow

| Key | Type | Required | Description |
| --- | --- | --- | --- |
| `Name` | String | Yes | Name of the workflow |
| `LifecycleEvent` | String | Yes | `Joiner`, `Mover`, `Leaver` or your own name. The request must have the same value. |
| `Description` | String | No | Text for the reader. IdLE does not use it. |
| `ContextResolvers` | List | No | Read data during planning, see [Context resolvers](./workflows/context-resolver.md) |
| `Steps` | List of steps | Yes | IdLE runs them in this order. If a step fails, the later steps do not run. |
| `OnFailureSteps` | List of steps | No | Run after a step in `Steps` fails, see [Steps after a failure](#steps-after-a-failure) |

IdLE does not depend on the order of the keys. A list needs no commas if each entry starts on a new line.

## Keys of a step

`Steps` and `OnFailureSteps` are lists. Each entry is a hashtable with these keys:

| Key | Type | Required | Description |
| --- | --- | --- | --- |
| `Name` | String | Yes | Must be unique in its list. If a later step reads values of this step, only letters, digits and `_` are allowed. |
| `Type` | String | Yes | Step type, see the [step reference](../reference/steps.md) |
| `With` | Hashtable | Depends on the step type | Input of the step. Values can contain [templates](./workflows/templates.md). |
| `Condition` | Hashtable | No | The step runs only if this is true during planning, see [Conditions](./workflows/conditions.md) |
| `Precondition` | Hashtable | No | The step runs only if this is true during execution, see [Preconditions](./workflows/preconditions.md) |
| `OnPreconditionFalse` | String | No | What happens if the precondition is false: `Blocked` (default), `Fail` or `Continue`, see [Results](./workflows/preconditions.md#results) |
| `PreconditionEvent` | Hashtable | No | Additional event if the precondition is false, see [Keys](./workflows/preconditions.md#keys) |
| `RetryProfile` | String | No | Name of a retry profile that the host defines, see [Retry](./workflows/retry.md) |
| `Description` | String | No | Text for the reader. IdLE does not use it. |

Most step types have these keys in `With`:

| Key | Description |
| --- | --- |
| `Provider` | Alias of the provider. The default depends on the step type, for example `Identity` or `ExchangeOnline`. |
| `AuthSessionName`, `AuthSessionOptions` | Select the auth session, see [Providers](./providers.md) |

## Steps after a failure

- `OnFailureSteps` run after a step in `Steps` has the status `Failed`. They do not run if a precondition blocks the run.
- If one of them fails, the others still run.
- The status of the run stays `Failed`. `$result.OnFailure.Status` is `Completed` or `PartiallyFailed`.
- A `Condition` of these steps is evaluated during planning, before any step fails.

## Validation

`Test-IdleWorkflow` checks the structure of the file and the keys in `With`. It needs no request and no providers. It does
not check values and templates, `New-IdlePlan` does this.

| Message | Cause |
| --- | --- |
| `Unknown root key`, `Unknown key` | Typing error, or a key on the wrong level |
| `Duplicate step name` | Two steps in the same list have the same name |
| `WithKeyMissing`, `WithKeyUnknown` | A key in `With` is missing, or the step type does not support it |
| `has no loaded metadata` (warning) | Typing error in `Type`, or the module of the step type is not imported. `New-IdlePlan` stops with an error. |
| `does not match request LifecycleEvent` | The workflow and the request have different values |

## Example

```powershell
@{
  Name           = 'Leaver'
  LifecycleEvent = 'Leaver'
  Description    = 'Disables the account and removes it from the sales group.'

  Steps          = @(
    @{
      Name = 'Disable account'
      Type = 'IdLE.Step.DisableIdentity'
      With = @{ IdentityKey = '{{Request.IdentityKeys.SamAccountName}}' }
    }
    @{
      Name      = 'Remove from sales'
      Type      = 'IdLE.Step.EnsureEntitlement'
      Condition = @{ Equals = @{ Path = 'Request.Intent.Department'; Value = 'Sales' } }
      With      = @{
        IdentityKey = '{{Request.IdentityKeys.SamAccountName}}'
        Entitlement = @{ Kind = 'Group'; Id = 'CN=Sales,OU=Groups,DC=example,DC=com' }
        State       = 'Absent'
      }
    }
  )

  OnFailureSteps = @(
    @{
      Name = 'Report failure'
      Type = 'IdLE.Step.EmitEvent'
      With = @{ Message = 'Check the account {{Request.IdentityKeys.SamAccountName}}.' }
    }
  )
}
```

## See also

- [Walkthrough](./walkthrough/01-workflow-definition.md): build a workflow and run it
- [Concepts](../about/concepts.md#workflows): how the parts of a workflow work together
- [Export a plan for review](./plan-export.md)
