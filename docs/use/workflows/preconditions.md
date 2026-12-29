---
title: Preconditions
sidebar_label: Preconditions
doc_type: reference
---

## Summary

`Precondition` is an optional key of a step. IdLE evaluates it during execution, right before the step runs. If it is
false, the step does not run, and `OnPreconditionFalse` decides what happens next. For the difference to `Condition`, see
[Concepts](../../about/concepts.md#context-resolvers-templates-conditions-and-preconditions).

## Keys

| Key | Type | Default | Description |
| --- | --- | --- | --- |
| `Precondition` | Hashtable | – | Condition node, see [Conditions](./conditions.md) for operators, groups and paths |
| `OnPreconditionFalse` | String | `Blocked` | `Blocked`, `Fail` or `Continue`, see [Results](#results) |
| `PreconditionEvent` | Hashtable | – | Additional event if the precondition is false |

Keys of `PreconditionEvent`:

| Key | Type | Required | Description |
| --- | --- | --- | --- |
| `Type` | String | Yes | Event type, for example `Contoso.ManualActionRequired`. The prefix `IdLE.` is reserved. `Information`, `Warning`, `Error` and `Custom` are not allowed. |
| `Message` | String | Yes | Text of the event. Templates are not resolved. |
| `Level` | String | No | `Information` (default), `Warning` or `Error` |
| `Data` | Hashtable | No | Details. The event sink of the host receives them, so they must not contain secrets. |

## Results

| `OnPreconditionFalse` | Status of the step | Status of the run | Later steps | `OnFailureSteps` |
| --- | --- | --- | --- | --- |
| `Blocked` | `Blocked` | `Blocked` | Do not run | Do not run |
| `Fail` | `Failed` | `Failed` | Do not run | Run |
| `Continue` | `PreconditionSkipped` | Not changed | Run | Not changed |

In `OnFailureSteps`, `Blocked` and `Fail` do not stop the other steps of this list. Each of them still has its own
`Condition` and `Precondition`.

IdLE writes these events in this order:

1. `IdLE.Step.PreconditionFailed`
2. The event from `PreconditionEvent`
3. `IdLE.Step.Blocked` or `IdLE.Step.Failed`, not for `Continue`

`IdLE.Step.PreconditionFailed` contains `OnPreconditionFalse`, and `Reason` if the precondition caused an error.

## Source of the values

| Path | Value from |
| --- | --- |
| `State.<StepName>.<Key>` | Execution: the result of an earlier step |
| `Request.*`, `Plan.*` | Planning. IdLE does not read the values again. |
| `Request.Context.Current.<Key>` | Planning: the context of the provider and the auth session of this step, see [Context resolvers](./context-resolver.md) |

### State of earlier steps

`State.<StepName>.<Key>` is a value that an earlier step publishes. The page of a step type in the
[step reference](../../reference/steps.md) lists its values in the table "Values for later steps".

- The earlier step must be in the workflow, and its `Name` must be an identifier: `GetMailbox`, not `Get mailbox`.
  Otherwise planning fails.
- If the earlier step did not run, the value is `$null`. `NotEquals`, `NotContains` and `NotLike` are then true.
  `@{ Exists = 'State.GetMailbox.Mailbox' }` is true only if the step ran.

## Preconditions that cannot be evaluated

A precondition that causes an error during execution counts as false. Planning already checks if the paths exist:

| Missing path | Planning | Execution |
| --- | --- | --- |
| `Request.Context.<Key>` | Warning | `Exists` is false. All other operators cause an error, so the precondition is false. |
| All other paths, also with `Exists` | Error | – |

## Example

The second step runs only if the mailbox is a user mailbox at this moment. For a shared mailbox it is skipped.

```powershell
@{
  Name           = 'Leaver mailbox'
  LifecycleEvent = 'Leaver'

  Steps          = @(
    @{
      Name = 'GetMailbox'
      Type = 'IdLE.Step.Mailbox.GetInfo'
      With = @{ IdentityKey = '{{Request.Intent.UserPrincipalName}}' }
    }
    @{
      Name                = 'Convert to shared mailbox'
      Type                = 'IdLE.Step.Mailbox.EnsureType'
      Precondition        = @{ Equals = @{ Path = 'State.GetMailbox.Mailbox.Type'; Value = 'User' } }
      OnPreconditionFalse = 'Continue'
      With                = @{
        IdentityKey = '{{Request.Intent.UserPrincipalName}}'
        MailboxType = 'Shared'
      }
    }
  )
}
```

How-to: [Stop a run until a manual task is done](../how-to/stop-until-manual-task-is-done.md)
