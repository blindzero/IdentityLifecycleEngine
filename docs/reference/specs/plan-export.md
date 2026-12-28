# IdLE Plan Export Specification

Schema-Version: 2.0  

## Overview

This document specifies the canonical, machine-readable representation of an IdLE plan export.
It defines structure, required fields, and normative rules for producers and consumers.

The exported plan is a **read-only artifact** with a stable format, not an internal object dump.
It documents a plan for review, audit and comparison. IdLE cannot import or execute it.

## Scope

This specification focuses on format and semantics.
Operational guidance is documented separately in the User Guide.

## Format

The export is a JSON document encoded in UTF-8.

---

## Design Goals

- Deterministic and reproducible
- Host-agnostic
- Human-readable (pretty-printed JSON)
- Versioned and forward-compatible
- Suitable for:
  - reviews and approvals
  - auditing
  - CI pipelines
  - comparison of plans

---

## Non-Goals

The plan export MUST NOT contain:

- credentials or secrets
- provider sessions or runtime handles
- script blocks or executable code
- host-specific metadata
- transient runtime state

---

## Top-Level Structure

```json
{
  "schemaVersion": "2.0",
  "engine": {
    "name": "IdLE"
  },
  "request": { },
  "plan": { },
  "metadata": { }
}
```

### schemaVersion

Version of this JSON schema (this contract).  
Independent from the IdLE engine version.

### engine

Identifies the engine that produced the exported plan.
The engine object is informational only and MUST NOT be used for contract compatibility decisions.

- engine.name is required and identifies the producing engine (e.g. IdLE).
- engine.version is intentionally omitted in this specification.

The engine version is not part of the contract to ensure stable, deterministic exports across engine version bumps.
Contract compatibility and evolution are tracked exclusively via schemaVersion.

Hosts that require engine build or release information SHOULD attach it as external metadata outside of the exported plan artifact.

---

## Request Object

Represents the **business intent** that produced the plan.

The request object captures *why* a plan was created, independent of *how* it will be executed.

```json
"request": {
  "type": "Joiner",
  "correlationId": "123e4567-e89b-12d3-a456-426614174000",
  "actor": "HR-System",
  "input": {
    "identityKeys": {
      "userId": "jdoe"
    },
    "intent": {
      "department": "IT"
    },
    "context": {
      "Identity": {
        "ObjectId": "abc-123"
      }
    }
  }
}
```

### Fields

| Field | Description |
| ------ | ------------- |
| type | Logical lifecycle request type (e.g. Joiner, Mover, Leaver) |
| correlationId | Stable identifier correlating request, plan, and execution |
| actor | Originator of the request (system or human), if available |
| input | Business intent payload (data-only) |

### input sub-fields (IdLE-native requests)

| Field | Description |
| ------ | ------------- |
| identityKeys | System-neutral identity lookup keys (e.g. EmployeeId, UPN) |
| intent | Caller-provided action inputs (attributes, entitlements, operator flags) |
| context | Read-only associated context provided by the host or resolvers (e.g. identity snapshots, device hints) |

### Rules

- The `request` object represents **business intent**, not execution details.
- `input` is treated as **opaque by the engine**:
  - the engine MUST NOT rely on input semantics
  - no validation logic is implied by the export
- `input` MUST contain **data-only content**:
  - no script blocks
  - no executable expressions
  - no runtime handles
- For **IdLE-native lifecycle requests**, `input` SHOULD contain:
  - `identityKeys` – system-neutral identity lookup keys
  - `intent` – caller-provided action inputs
  - `context` – read-only associated context
  - The standard `New-IdleRequest` / `New-IdleRequestObject` factory guarantees all three fields
    are present (normalised to empty objects when not provided by the caller).
- Hosts MAY include additional fields in `input`.
- The request payload is exported for **audit, approval, and traceability purposes** and MUST remain stable once the plan is created.

### Safety rules

The export pipeline enforces the following safety rules before writing `input` to the artifact:

**Secret prevention (redaction)**  
Fields with names that match known secret keys (e.g. `password`, `token`, `secret`, `apiKey`,
`clientSecret`, `accessToken`, `refreshToken`, `privateKey`, `credential`) are replaced with
`[REDACTED]` before the artifact is written.  
This applies at all nesting depths.  
`PSCredential` and `SecureString` values are redacted regardless of key name.

**Executable / unsafe type prevention**  
`ScriptBlock` objects are replaced with `[REDACTED]` at the export boundary.  
Non-serializable objects are converted to their string representation.

**Size limits**  
Each of `identityKeys`, `intent`, and `context` is individually bounded to **64 KB** of
serialized UTF-8 JSON. Fields exceeding this limit are replaced with the deterministic marker
`[TRUNCATED - N bytes]`, where N is the pre-truncation byte count.  
This bound prevents unbounded snapshot artifacts while keeping the marker auditable.

## Plan Object

```json
"plan": {
  "id": "plan-001",
  "workflowName": "Leaver - Standard",
  "steps": [],
  "onFailureSteps": [],
  "providers": [
    {
      "alias": "Identity",
      "module": "IdLE.Provider.AD",
      "version": "1.0.0"
    }
  ],
  "warnings": []
}
```

### Fields

| Field | Description |
| ------ | ------------ |
| id | Identifier of the plan (the correlation ID of the request) |
| workflowName | `Name` of the workflow definition |
| steps | Ordered list of step objects |
| onFailureSteps | Ordered list of step objects that run only if the plan fails (`OnFailureSteps` of the workflow) |
| providers | Provenance of each provider used for planning, ordered by alias. Only provider objects are listed; provider configuration is never exported. |
| warnings | Planning warnings (`code`, `type`, `step`, `source`, `paths`, `message`) |

### providers entries

| Field | Description |
| ------ | ------------ |
| alias | Provider alias in the host's `Providers` map |
| module | Module that defines the provider, or `null` if unknown (e.g. a provider created in a host script) |
| version | Version of that module, or `null` |

---

## Step Object

Each step is an **atomic, independent unit**. `steps` and `onFailureSteps` use the same shape.

```json
{
  "id": "step-01",
  "name": "Ensure mailbox type",
  "stepType": "IdLE.Step.Mailbox.EnsureType",
  "status": "Planned",
  "provider": "ExchangeOnline",
  "condition": {
    "type": "when",
    "expression": {
      "Equals": {
        "Path": "Request.Intent.ConvertMailbox",
        "Value": true
      }
    }
  },
  "precondition": {
    "expression": {
      "Exists": "State.GetMailbox.Mailbox"
    },
    "onFalse": "Continue",
    "event": null
  },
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
```

### Fields

| Field | Description |
| ------ | ------------ |
| id | Position in the list: `step-01`, `onfailure-01` |
| name | Step name from the workflow |
| stepType | Logical step type identifier, not a module path |
| status | Planning result: `Planned` or `NotApplicable` (the condition is not met, so the step will not run) |
| provider | Resolved provider alias, or `null` if the step uses no provider |
| condition | Rule that was evaluated at planning time, see [Conditions](#conditions) |
| precondition | Rule that is evaluated right before the step runs, or `null` |
| retryProfile | Name of the retry profile, or `null`. The profile itself is an execution option of the host. |
| inputs | Effective `With` of the step: templates resolved, defaults applied |
| source | Module that provides the step handler at planning time (`module`, `version`) |
| warnings | Planning warnings of this step |

### Rules

- One step equals one object
- Steps are ordered and deterministic
- `source.module` and `source.version` are `null` if the handler has no module or is only registered at execution time.
  `source` is informational for audits and MUST NOT be used to select the handler at execution time.
- Steps with the status `NotApplicable` export `inputs` as written in the workflow: templates are not resolved, defaults
  are not applied, and `provider` is `null` unless the workflow sets it.
- Inputs that read `State.*` are resolved when the step runs. They are exported as templates.

---

## Conditions

Conditions and preconditions are exported **as declared in the workflow**.

| `condition.type` | `condition.expression` |
| ------ | ------------ |
| `always` | `null`: the step has no condition |
| `when` | Condition object, see [Conditions](../../use/workflows/conditions.md) |

| `precondition` field | Description |
| ------ | ------------ |
| expression | Condition object. It can also read `State.*` of earlier steps. |
| onFalse | `Blocked`, `Fail` or `Continue` (default: `Blocked`) |
| event | `PreconditionEvent` of the workflow, or `null` |

---

## Metadata Object

Optional, non-semantic context information.

```json
"metadata": {
  "generatedBy": "Export-IdlePlanObject",
  "environment": "CI",
  "labels": ["preview", "dry-run"]
}
```

The engine MUST NOT rely on metadata semantics.

---

## Versioning & Compatibility

### Schema Versioning

- MAJOR: breaking changes
- MINOR: additive changes
- PATCH: clarifications only

| Version | Changes |
| ------ | ------------ |
| 2.0 | Added `workflowName`, `onFailureSteps`, `status`, `precondition`, `retryProfile`. `condition.expression` is an object. `provider` contains the resolved alias. Removed `mode` and `expectedState`, which were always `null`. Arrays with no or one element stay arrays. Data keys are sorted. |
| 1.1 | Added `providers` and `source` (IdLE 0.9.x) |

### Consumer Behavior

- Consumers MUST read older schema versions
- Consumers MUST reject unknown future MAJOR versions

---

## Formatting Rules

- UTF-8
- LF line endings
- Pretty-printed JSON
- Properties appear in the order of this specification. Keys inside data objects (`identityKeys`, `intent`, `context`,
  `inputs`, condition objects, `event.Data`) are sorted by their ordinal value.
- Equal plans produce identical JSON, independent of process, culture and operating system.
- The export contains no timestamps.

---

## Summary

The IdLE Plan Export is a **stable, auditable record** of a plan for hosts, reviewers and auditors.
It is not an input for plan execution.
