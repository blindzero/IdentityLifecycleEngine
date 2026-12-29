---
title: Conditions
sidebar_label: Conditions
doc_type: reference
---

## Summary

`Condition` is an optional key of a step. IdLE evaluates it during planning. If it is false, the step gets the status
`NotApplicable` and does not run. `Precondition` uses the same operators, groups and paths during execution, see
[Preconditions](./preconditions.md).

The value of both keys is a **condition node**: a hashtable with exactly one operator or one group.

## Operators

| Operator | Example | True if the value |
| --- | --- | --- |
| `Equals` | `@{ Equals = @{ Path = 'Request.LifecycleEvent'; Value = 'Joiner' } }` | is equal to `Value` |
| `NotEquals` | `@{ NotEquals = @{ Path = 'Request.Intent.Region'; Value = 'US' } }` | is not equal to `Value` |
| `In` | `@{ In = @{ Path = 'Request.Intent.Region'; Values = @('EU', 'US') } }` | is equal to one of the `Values` |
| `Exists` | `@{ Exists = 'Request.Intent.Manager' }` | exists and is neither `$null` nor an empty list |
| `Contains` | `@{ Contains = @{ Path = 'Request.Intent.Roles'; Value = 'Sales' } }` | is a list with an entry equal to `Value` |
| `NotContains` | `@{ NotContains = @{ Path = 'Request.Intent.Roles'; Value = 'Sales' } }` | is a list without an entry equal to `Value` |
| `Like` | `@{ Like = @{ Path = 'Request.Intent.Title'; Pattern = '*Manager' } }` | matches `Pattern`, or is a list with an entry that matches |
| `NotLike` | `@{ NotLike = @{ Path = 'Request.Intent.Title'; Pattern = '*Manager' } }` | does not match `Pattern`, or is a list without an entry that matches |

- All keys in the examples are required. `Exists` also accepts the form `@{ Exists = @{ Path = '...' } }`.
- Values are compared as text and without case. The Boolean `$true` is equal to `'True'` and `'true'`.
- `Pattern` uses the wildcards of the PowerShell operator `-like`: `*`, `?` and `[...]`.

## Groups

| Group | Example | True if |
| --- | --- | --- |
| `All` | `@{ All = @( @{ Exists = 'Request.Intent.Manager' }, @{ Exists = 'Request.Intent.Region' } ) }` | all nodes are true |
| `Any` | `@{ Any = @( @{ Exists = 'Request.Intent.Manager' }, @{ Exists = 'Request.Intent.Region' } ) }` | at least one node is true |
| `None` | `@{ None = @( @{ Exists = 'Request.Intent.Manager' } ) }` | no node is true |

A group contains at least one node. The nodes can be groups. They are evaluated in order, until the result is clear.

## Paths

| Path | Value |
| --- | --- |
| `Request.LifecycleEvent`, `Request.Actor`, `Request.CorrelationId` | Properties of the request |
| `Request.IdentityKeys.<Key>`, `Request.Intent.<Key>` | Values that the host sets in the request |
| `Request.Context.<Key>` | Values from the host and from [context resolvers](./context-resolver.md) |
| `Plan.WorkflowName`, `Plan.LifecycleEvent` | `Name` and `LifecycleEvent` of the workflow |
| `State.<StepName>.<Key>` | [Values of earlier steps](./preconditions.md#state-of-earlier-steps), only in `Precondition` |
| `Request.Context.Current.<Key>` | Context of the provider of the step, only in `Precondition` |

Paths are not case-sensitive.

### Member-access enumeration

A key after a list reads this key from every entry. `Request.Context.Views.Identity.Entitlements` is a list of
entitlements, `Request.Context.Views.Identity.Entitlements.Id` is the list of their IDs. The
path does not exist if no entry has the key. For an empty list, the result is an empty list.

## Values

| Value | `Exists` | `Equals`, `NotEquals`, `In` | `Contains`, `NotContains` | `Like`, `NotLike` |
| --- | --- | --- | --- | --- |
| Text, number, Boolean | `true` | Compared | Error | Compared |
| List with entries | `true` | Compared as one text, not useful | Compared | Compared |
| Hashtable | `true` | Compared as one text, not useful | Error | Error |
| Empty list | `false` | Compared as empty text | `Contains` is `false`, `NotContains` is `true` | `Like` is `false`, `NotLike` is `true` |
| `$null` | `false` | Compared as empty text | `Contains` is `false`, `NotContains` is `true` | `Like` is `false`, `NotLike` is `true` |
| Path does not exist | `false` | Error | Error | Error |

An error in a `Condition` stops the planning. For a `Precondition`, see
[Preconditions that cannot be evaluated](./preconditions.md#preconditions-that-cannot-be-evaluated).

A path that does not exist causes no error if an `Exists` for this path comes first in the same `All` group. The group
stops at the first false node. The [example](#example) shows this.

## Steps that are not applicable

A workflow needs the same providers for every request, and an error in it stops the planning of every request:

| Part of the step | If the condition is false |
| --- | --- |
| Step type, provider and its capabilities | Checked |
| `Precondition` | Checked. All paths outside of `Request.Context` and `State` must exist. |
| `With` | Not checked, except for `Provider`. Templates can refer to values that do not exist. |

`Test-IdleWorkflow` checks the keys in `With` of all steps, see [Validation](../workflows.md#validation).

## Errors

| Message | Cause |
| --- | --- |
| `Unknown key '...' in condition node` | A node has a key that is not an operator or a group |
| `Condition node must specify exactly one group/operator key` | A node has more than one operator or group |
| `Missing or empty Path` | `Path` is missing |
| `has unresolved condition path(s)`, `Condition path '...' does not exist` | Typing error, missing context resolver, or an optional value without `Exists` before it |
| `Contains operator requires Path to resolve to a list` | The value is a text or a hashtable |
| `StateReferenceNotAllowed` | `Condition` refers to `State.*` |

## Example

The second step runs only for requests with a manager, and not if the manager is an external person.

```powershell
@{
  Name           = 'Joiner'
  LifecycleEvent = 'Joiner'

  Steps          = @(
    @{
      Name = 'Start'
      Type = 'IdLE.Step.EmitEvent'
      With = @{ Message = 'Joiner started' }
    }
    @{
      Name      = 'Notify manager'
      Type      = 'IdLE.Step.EmitEvent'
      Condition = @{
        All = @(
          @{ Exists = 'Request.Intent.Manager' }
          @{ None = @( @{ Like = @{ Path = 'Request.Intent.Manager'; Pattern = 'ext-*' } } ) }
        )
      }
      With      = @{ Message = 'New employee for {{Request.Intent.Manager}}' }
    }
  )
}
```

How-to: [Skip a step for protected accounts](../how-to/skip-step-for-protected-accounts.md)
