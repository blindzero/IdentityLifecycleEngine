---
title: Plan Export
sidebar_label: Plan Export
---

Plan export writes a plan as JSON: a **read-only, machine-readable record** of what IdLE intends to do.
Use it for review, audit and comparison.

:::warning An exported plan cannot be executed
`Invoke-IdlePlan` needs the plan object that `New-IdlePlan` returns. IdLE cannot import a plan from JSON.
A later run always builds a new plan, which can differ from the exported one. See
[Review gate](#review-gate) for how to handle this. Importing plans is a possible later feature
([#43](https://github.com/blindzero/IdentityLifecycleEngine/issues/43)).
:::

---

## Why export a plan?

Plan export is useful to:

- review planned actions before a run (four-eyes principle)
- persist evidence for audit and incident investigations
- compare planned actions over time (for example: template/default changes)
- integrate IdLE planning into CI pipelines (validate workflows without executing them)

---

## Export a plan

```powershell
$request = New-IdleRequest -LifecycleEvent 'Joiner' -CorrelationId (New-Guid) -Actor 'HR-System' -IdentityKeys @{
    EmployeeId = '12345'
} -Intent @{
    Department        = 'IT'
    UserPrincipalName = 'max.power@contoso.com'
}

# $providers: see Use > Providers
$plan = New-IdlePlan -WorkflowPath ./workflows/joiner.psd1 -Request $request -Providers $providers

# Create the output directory if it does not already exist
New-Item -ItemType Directory -Force -Path ./artifacts | Out-Null

Export-IdlePlan -Plan $plan -Path ./artifacts/plan.json
```

## What a plan export contains

A plan export contains:

- the workflow name and the request (type, actor, correlation ID, input)
- all steps in execution order, and separately the `OnFailureSteps`
- for each step: whether it is applicable (`status`), its `Condition` and `Precondition`, and the effective inputs after
  template resolution
- provider aliases (but **not** live provider objects)
- provenance: which module (and version) provides each step handler and provider
- planning warnings

It does **not** contain:

- values that are only known when a step runs: `{{State...}}` templates and the result of a `Precondition`
- the retry settings of the host: only the name of the retry profile
- the configuration or the target of a provider (for example the tenant or domain): only alias, module and version
- secrets: they are replaced with `[REDACTED]`, and very large request fields with `[TRUNCATED - N bytes]`

---

## Example export

```json
{
    "schemaVersion": "2.0",
    "engine": {
        "name": "IdLE"
    },
    "request": {
        "type": "Joiner",
        "correlationId": "123e4567-e89b-12d3-a456-426614174000",
        "actor": "HR-System",
        "input": {
            "identityKeys": {
                "EmployeeId": "12345"
            },
            "intent": {
                "Department": "IT",
                "UserPrincipalName": "max.power@contoso.com"
            },
            "context": {}
        }
    },
    "plan": {
        "id": "123e4567-e89b-12d3-a456-426614174000",
        "workflowName": "Joiner - Mailbox",
        "steps": [
            {
                "id": "step-01",
                "name": "EnsureUserMailboxType",
                "stepType": "IdLE.Step.Mailbox.EnsureType",
                "status": "Planned",
                "provider": "ExchangeOnline",
                "condition": {
                    "type": "when",
                    "expression": {
                        "Equals": {
                            "Path": "Request.Intent.Department",
                            "Value": "IT"
                        }
                    }
                },
                "precondition": null,
                "retryProfile": null,
                "inputs": {
                    "AuthSessionName": "ExchangeOnline",
                    "IdentityKey": "max.power@contoso.com",
                    "MailboxType": "User",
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

In this example, `metadata.environment` is `null` and `metadata.labels` is an empty array because
`Export-IdlePlanObject` does not infer or populate these fields automatically. They are part of the
exported contract so that your host or automation (for example, a CI pipeline or runbook) can add
environment information and labels (such as change ticket IDs, deployment rings, or business tags)
as needed before storing the export.
See the full JSON contract in [plan-export reference](../reference/specs/plan-export.md).

---

## Review gate

An approved export is evidence of what was reviewed. It does not control the later run. To make sure that the run
does what was approved, build a new plan and compare its export with the approved one:

1. Build a plan and export it. Write the target environment (for example the tenant ID) to `metadata.environment`.
   Store the export together with the request values, the correlation ID and the version of the workflow file (for
   example the Git commit).
2. Review and approve the export and the workflow file.
3. In the run that executes the workflow, build a new plan from **the same workflow version and the same request
   values, including the correlation ID**. Supply the providers of the approved environment.
4. Check that the providers are connected to the approved environment. Then export the new plan and compare it with the
   approved export. Stop if something differs.
5. Execute the new plan object **in the same session**.

```powershell
# $request uses the approved request values and the approved correlation ID
$plan = New-IdlePlan -WorkflowPath ./workflows/joiner.psd1 -Request $request -Providers $providers

# Read this value from the connection that the providers use, not from a label or a parameter.
# Example for Entra ID: (Get-MgContext).TenantId
$targetEnvironment = '<tenant ID of the current connection>'

$approved = [System.Text.Json.Nodes.JsonNode]::Parse((Get-Content -Path ./approved/plan.json -Raw))
$current = [System.Text.Json.Nodes.JsonNode]::Parse((Export-IdlePlan -Plan $plan))

if ([string]::IsNullOrWhiteSpace($targetEnvironment) -or [string]$approved['metadata']['environment'] -ne $targetEnvironment) {
    throw 'The providers are not connected to the approved environment.'
}

# Your host may have added metadata to the approved export. It is not part of the plan, so do not compare it.
$current['metadata'] = $approved['metadata'].DeepClone()

if (-not [System.Text.Json.Nodes.JsonNode]::DeepEquals($approved, $current)) {
    throw 'The plan differs from the approved export. Review and approve it again.'
}

$result = Invoke-IdlePlan -Plan $plan -Providers $providers
```

Notes:

- Equal plans produce identical JSON, so you can also compare text or file hashes if your host does not add metadata.
  `DeepEquals` needs PowerShell 7.4 or later.
- The provider target is not part of the export. The same alias can point to another tenant or domain, and the exports
  would still be equal. This is why the environment needs its own check.
- Request values that are redacted or truncated look the same even if they differ. This is why the request values must be
  the approved ones.
- [Context resolvers](./workflows/context-resolver.md) read live data. If this data changed after the approval, the
  comparison can fail. This is intended.
- Module versions are part of the export (`source`, `providers`). A module update also needs a new approval.
