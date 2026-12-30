---
title: Templates
sidebar_label: Templates
doc_type: reference
---

## Summary

A template inserts a value of the request, or of an earlier step, into `With`. Its form is `{{<Path>}}`. For the
difference to conditions and context resolvers, see
[Concepts](../../about/concepts.md#workflows).

## Where templates are allowed

| Place | Allowed paths |
| --- | --- |
| `With` of a step, also in nested hashtables and lists | `Request.*` and `State.*` |
| `Provider`, `AuthSessionName` and `AuthSessionOptions` in `With` of a step | `Request.*` |
| `With` of a [context resolver](./context-resolver.md) | `Request.*` |

IdLE does not resolve templates in other keys or in the names of keys.

## Paths

| Path | Value |
| --- | --- |
| `Request.LifecycleEvent`, `Request.Actor`, `Request.CorrelationId` | Properties of the request |
| `Request.IdentityKeys.<Key>`, `Request.Intent.<Key>` | Values that the host sets in the request |
| `Request.Context.<Key>` | Values from the host and from [context resolvers](./context-resolver.md) |
| `State.<StepName>.<Key>` | [Values of earlier steps](./preconditions.md#state-of-earlier-steps) |

- `Request`, `Intent`, `Context`, `IdentityKeys` and `State` must have exactly this case.
- A path contains only letters, digits, underscores and dots.

IdLE resolves `Request.*` during planning. A text with a `State.*` template is resolved right before the step runs,
including its `Request.*` templates. The plan and its export contain this text without changes.

## Values

| Template | Result |
| --- | --- |
| The template is the complete text: `'{{Request.Intent.Enabled}}'` | The value with its type, for example the Boolean `$true` |
| The template is a part of the text: `'Enabled: {{Request.Intent.Enabled}}'` | Text: `Enabled: True` |
| The value is an empty text | An empty text |
| The value is `$null` or does not exist | Error |
| The value is a list, a hashtable or another object | Error |

## Backslash and braces

A backslash is a normal character. Only before `{{` without a valid template, it has a special meaning: `\{{` is the text
`{{`. The text `}}` is only possible as the end of a template.

| Text | Result |
| --- | --- |
| `CONTOSO\{{Request.IdentityKeys.SamAccountName}}` | `CONTOSO\mpower` |
| `Literal \{{ text` | `Literal {{ text` |

## Errors

| Message | Cause |
| --- | --- |
| `Template resolution error` | The value is `$null` or does not exist |
| `Template security error` | The path does not start with an allowed path, or the value is a credential or a ScriptBlock |
| `Template path error` | The path contains a character that is not allowed |
| `Template type error` | The value is a list, a hashtable or another object |
| `Template syntax error` | `{{` or `}}` is missing |
| `StateReferenceInvalid` | The step name is missing, or it is not an identifier such as `GetMailbox` |
| `StateReferenceAmbiguous` | In `OnFailureSteps`: a step with this name is in `Steps` and in `OnFailureSteps` |
| `StateReferenceUnknownStep`, `StateReferenceNotDeclared` | No earlier step has this name, or it does not publish this key |
| `StateReferenceNotAllowed` | `State.*` in `Provider`, `AuthSessionName` or `AuthSessionOptions` |
| `StateReferenceUnresolved` | The earlier step did not run or did not return the value. Use a [precondition](./preconditions.md) with `Exists`. |

These errors stop the planning. Exception: in a text with a `State.*` template, a wrong type or a wrong value of `State.*`
causes the error during execution, and the step fails.

## Example

```powershell
@{
  Name           = 'Leaver mailbox'
  LifecycleEvent = 'Leaver'

  Steps          = @(
    @{
      Name = 'Mark account'
      Type = 'IdLE.Step.EnsureAttributes'
      With = @{
        IdentityKey = '{{Request.IdentityKeys.SamAccountName}}'
        Attributes  = @{ Description = 'Leaver, requested by {{Request.Actor}}' }
      }
    }
    @{
      Name = 'GetMailbox'
      Type = 'IdLE.Step.Mailbox.GetInfo'
      With = @{ IdentityKey = '{{Request.Intent.UserPrincipalName}}' }
    }
    @{
      Name = 'Report mailbox'
      Type = 'IdLE.Step.EmitEvent'
      With = @{ Message = 'Mailbox type: {{State.GetMailbox.Mailbox.Type}}' }
    }
  )
}
```

## See also

- [Find the path of a context resolver value](../how-to/find-the-path-of-a-value.md)
