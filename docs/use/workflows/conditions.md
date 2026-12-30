---
title: Conditions
sidebar_label: Conditions
doc_type: reference
---

## Summary

`Condition` is an optional key of a step. IdLE evaluates it during planning. If it is false, the step does not belong to
this run: it gets the status `NotApplicable` and does not run.

A [precondition](./preconditions.md) uses the same operators, condition groups and paths. IdLE evaluates it later, right
before the step runs. For an example of the difference, see
[Concepts](../../about/concepts.md#condition-or-precondition).

The value of both keys is a **condition node**: a hashtable with exactly one operator or one condition group.

## Operators

| Operator | Keys | True if the value of `Path` |
| --- | --- | --- |
| `Equals` | `Path`, `Value` | is equal to `Value` |
| `NotEquals` | `Path`, `Value` | is not equal to `Value` |
| `In` | `Path`, `Values` | is equal to one entry of the list `Values` |
| `Exists` | `Path` | exists and is neither `$null` nor an empty list |
| `Contains` | `Path`, `Value` | is a list with an entry equal to `Value` |
| `NotContains` | `Path`, `Value` | is a list without an entry equal to `Value` |
| `Like` | `Path`, `Pattern` | matches `Pattern`, or is a list with an entry that matches |
| `NotLike` | `Path`, `Pattern` | does not match `Pattern`, or is a list without an entry that matches |

- All keys are required. `Exists` has a short form without the key `Path`: `@{ Exists = '<Path>' }`.
- Values are compared as text and without case. The Boolean `$true` is equal to `'True'` and `'true'`.

The results in these examples are for a request with this `Intent`:

```powershell
@{
  Region = 'EU'
  Title  = 'Sales Manager'
  Roles  = @('Sales', 'Support')
}
```

```powershell
# True: the region is EU
@{ Equals = @{ Path = 'Request.Intent.Region'; Value = 'EU' } }

# True: the region is not US
@{ NotEquals = @{ Path = 'Request.Intent.Region'; Value = 'US' } }

# True: EU is in the list
@{ In = @{ Path = 'Request.Intent.Region'; Values = @('EU', 'US') } }

# False: the request has no value Manager
@{ Exists = 'Request.Intent.Manager' }

# True: one of the roles is Sales
@{ Contains = @{ Path = 'Request.Intent.Roles'; Value = 'Sales' } }

# False: one of the roles is Sales
@{ NotContains = @{ Path = 'Request.Intent.Roles'; Value = 'Sales' } }

# True: the title ends with Manager
@{ Like = @{ Path = 'Request.Intent.Title'; Pattern = '*Manager' } }

# False: the title ends with Manager
@{ NotLike = @{ Path = 'Request.Intent.Title'; Pattern = '*Manager' } }
```

### Patterns

`Pattern` uses the wildcards of the PowerShell operator `-like`:

| Wildcard | Stands for | Example | Matches | Does not match |
| --- | --- | --- | --- | --- |
| `*` | Any text, also none | `Sales*` | `Sales Manager` | `Head of Sales` |
| `?` | Exactly one character | `Level ?` | `Level 3` | `Level 12` |
| `[...]` | One of the characters in the brackets | `Level [123]` | `Level 3` | `Level 4` |
| `[.-.]` | One character of a range | `Level [1-3]` | `Level 2` | `Level 4` |

## Condition groups

A condition group combines several condition nodes. It has nothing to do with groups of users.

| Condition group | True if |
| --- | --- |
| `All` | all nodes are true |
| `Any` | at least one node is true |
| `None` | no node is true |

A condition group contains at least one node. The nodes can be condition groups. They are evaluated in order, until the
result is clear.

These examples use the same `Intent` as the operators:

```powershell
# True: both nodes are true
@{
  All = @(
    @{ Equals = @{ Path = 'Request.Intent.Region'; Value = 'EU' } }
    @{ Contains = @{ Path = 'Request.Intent.Roles'; Value = 'Sales' } }
  )
}

# True: the second node is true
@{
  Any = @(
    @{ Equals = @{ Path = 'Request.Intent.Region'; Value = 'US' } }
    @{ Contains = @{ Path = 'Request.Intent.Roles'; Value = 'Sales' } }
  )
}

# False: the second node is true
@{
  None = @(
    @{ Equals = @{ Path = 'Request.Intent.Region'; Value = 'US' } }
    @{ Contains = @{ Path = 'Request.Intent.Roles'; Value = 'Sales' } }
  )
}
```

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
entitlements, `Request.Context.Views.Identity.Entitlements.Id` is the list of their IDs.

The path does not exist if no entry has the key. For an empty list, the result is an empty list.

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

A path that does not exist causes no error if an `Exists` for this path comes first in the same condition group
`All`. The group stops at the first false node. The [example](#example) shows this.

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
| `Unknown key '...' in condition node` | A node has a key that is not an operator or a condition group |
| `Condition node must specify exactly one group/operator key` | A node has more than one operator or condition group |
| `Missing or empty Path` | `Path` is missing |
| `has unresolved condition path(s)`, `Condition path '...' does not exist` | Typing error, missing context resolver, or an optional value without `Exists` before it |
| `Contains operator requires Path to resolve to a list` | The value is a text or a hashtable |
| `StateReferenceNotAllowed` | `Condition` refers to `State.*` |

## Example

The second step runs only if the request has a manager and the manager is not external. If `Exists` is false, IdLE does not
evaluate `NotLike`, so the missing path causes no error.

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
          @{ NotLike = @{ Path = 'Request.Intent.Manager'; Pattern = 'ext-*' } }
        )
      }
      With      = @{ Message = 'New employee for {{Request.Intent.Manager}}' }
    }
  )
}
```

## See also

- [Skip a step for protected accounts](../how-to/skip-step-for-protected-accounts.md)
- [Find the path of a context resolver value](../how-to/find-the-path-of-a-value.md)
- [Preconditions](./preconditions.md): evaluate a condition right before the step
