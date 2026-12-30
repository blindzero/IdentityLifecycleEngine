---
title: Plan export specification
sidebar_label: Plan export
doc_type: reference
---

## Summary

`Export-IdlePlan` writes a plan as JSON. This page is the contract for programs that read the file. The current schema
version is **2.0**. IdLE cannot import or execute an export.

MUST and SHOULD have the meaning of [RFC 2119](https://www.rfc-editor.org/rfc/rfc2119).

## File

| Field | Content |
| --- | --- |
| `schemaVersion` | Version of this contract. It is independent of the version of IdLE. |
| `engine.name` | Always `IdLE`. The version of the engine is not in the file. |
| `request` | [Request](#request) |
| `plan` | [Plan](#plan) |
| `metadata` | [Metadata](#metadata) |

- UTF-8 without BOM, LF line endings, formatted for people
- The fields have the order of this page. The keys of data objects (`identityKeys`, `intent`, `context`, `inputs`,
  conditions, `event.Data`) are sorted by their ordinal value.
- Equal plans give identical files, independent of the process, the culture and the operating system. The file contains no
  time.

## Request

| Field | Content |
| --- | --- |
| `type` | Lifecycle event, for example `Joiner` |
| `correlationId` | Correlation ID of the request, the plan and the events |
| `actor` | Who or what started the request, or `null` |
| `input.identityKeys` | `IdentityKeys` of the request |
| `input.intent` | `Intent` of the request |
| `input.context` | `Context` of the request with the results of the context resolvers |

For a request from `New-IdleRequest`, the three fields of `input` always exist, and they can be empty objects. For a
request object that the host created in another way, `input` or its fields can be `null`. A host MAY add more fields.

- **Secrets:** at every level, IdLE replaces the values of known key names, `PSCredential`, `SecureString` and ScriptBlocks
  with `[REDACTED]`. It does not find a secret in another key or in a text. The list of names is in
  [Security](../../about/security.md#secrets-in-outputs).
- **Size:** if one of the three fields has more than 64 KB, it is replaced with `[TRUNCATED - N bytes]`. N is the size
  before.
- Objects that JSON cannot contain are converted to text.

## Plan

| Field | Content |
| --- | --- |
| `id` | Identifier of the plan. It is the correlation ID. |
| `workflowName` | `Name` of the workflow |
| `steps` | List of [steps](#step) in the order of the execution |
| `onFailureSteps` | List of steps that run after a failure |
| `providers` | List of the providers that were used for planning, sorted by alias |
| `warnings` | Warnings of the planning: `code`, `type`, `step`, `source`, `paths`, `message` |

Entries of `providers`:

| Field | Content |
| --- | --- |
| `alias` | Provider alias |
| `module`, `version` | Module of the provider, or `null` if it is not known |

The export does not contain the configuration of a provider, and not its tenant or domain.

## Step

| Field | Content |
| --- | --- |
| `id` | Position in the list: `step-01`, `onfailure-01` |
| `name`, `stepType` | `Name` and `Type` of the step |
| `status` | `Planned` or `NotApplicable` |
| `provider` | Provider alias, or `null` |
| `condition` | `type` is `always` (no condition, `expression` is `null`) or `when` (`expression` contains the [condition](../../use/workflows/conditions.md)) |
| `precondition` | `null`, or an object with `expression`, `onFalse` (`Blocked`, `Fail` or `Continue`, default: `Blocked`) and `event` (`PreconditionEvent` or `null`) |
| `retryProfile` | Name of the retry profile, or `null`. The profile itself is not in the export. |
| `inputs` | `With` of the step with resolved templates and default values. Texts with `State.*` contain the template. |
| `source` | `module` and `version` of the step type, or `null`. Only for information: a program MUST NOT use it to select the code of a step. |
| `warnings` | Warnings of this step |

For a step with the status `NotApplicable`, `inputs` is the text of the workflow, and `provider` is `null` if the workflow
does not set it.

## Metadata

| Field | Content |
| --- | --- |
| `generatedBy` | `Export-IdlePlanObject` |
| `environment` | `null`. A host MAY set it. |
| `labels` | Empty list. A host MAY set it. |

IdLE does not use the metadata.

## Versions

| Change of the version | Meaning |
| --- | --- |
| Major | A program for the old version can fail |
| Minor | New fields |
| Patch | Only this page is clearer |

A program MUST read older versions, and MUST reject a major version that it does not know.

| Version | Changes |
| --- | --- |
| 2.0 | New: `workflowName`, `onFailureSteps`, `status`, `precondition`, `retryProfile`. `condition.expression` is an object. `provider` contains the resolved alias. Removed: `mode` and `expectedState`, which were always `null`. Lists with no or one entry stay lists. Keys are sorted. |
| 1.1 | New: `providers` and `source` (IdLE 0.9) |

## Example

```json
{
  "schemaVersion": "2.0",
  "engine": {
    "name": "IdLE"
  },
  "request": {
    "type": "Leaver",
    "correlationId": "123e4567-e89b-12d3-a456-426614174000",
    "actor": "HR system",
    "input": {
      "identityKeys": {
        "SamAccountName": "mpower"
      },
      "intent": {
        "UserPrincipalName": "max.power@contoso.com"
      },
      "context": {}
    }
  },
  "plan": {
    "id": "123e4567-e89b-12d3-a456-426614174000",
    "workflowName": "Leaver",
    "steps": [
      {
        "id": "step-01",
        "name": "Convert to shared mailbox",
        "stepType": "IdLE.Step.Mailbox.EnsureType",
        "status": "Planned",
        "provider": "ExchangeOnline",
        "condition": {
          "type": "always",
          "expression": null
        },
        "precondition": null,
        "retryProfile": null,
        "inputs": {
          "AuthSessionName": "ExchangeOnline",
          "IdentityKey": "max.power@contoso.com",
          "MailboxType": "Shared",
          "Provider": "ExchangeOnline"
        },
        "source": {
          "module": "IdLE.Steps.Mailbox",
          "version": "1.0.0"
        },
        "warnings": []
      }
    ],
    "onFailureSteps": [],
    "providers": [
      {
        "alias": "ExchangeOnline",
        "module": "IdLE.Provider.ExchangeOnline",
        "version": "1.0.0"
      }
    ],
    "warnings": []
  },
  "metadata": {
    "generatedBy": "Export-IdlePlanObject",
    "environment": null,
    "labels": []
  }
}
```

## See also

- [Export a plan for review](../../use/plan-export.md)
- [Run only an approved plan](../../use/how-to/run-only-an-approved-plan.md)
