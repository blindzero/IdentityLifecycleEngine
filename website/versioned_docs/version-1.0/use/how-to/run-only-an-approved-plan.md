---
title: Run only an approved plan
sidebar_label: Run only an approved plan
doc_type: how-to
---

## Goal

A run starts only if its plan is equal to a plan that somebody has approved.

## Before you start

- This guide continues [Export a plan for review](../plan-export.md). It uses the same workflow `joiner.psd1`, the same
  `$request` and the same `$providers`.
- IdLE cannot execute an exported plan. So the run builds a new plan and compares its export with the approved one.
- The export contains the alias of a provider, but not its tenant or domain. So the run also compares the environment.
- `DeepEquals` in instruction 4 needs PowerShell 7.4 or later.

## Instructions

1. [Export the plan](../plan-export.md), and add the environment, for example the tenant ID:

   ```powershell
   $export = [System.Text.Json.Nodes.JsonNode]::Parse((Get-Content -Path './artifacts/plan.json' -Raw))
   $export['metadata']['environment'] = $environment
   $export.ToJsonString() | Set-Content -Path './artifacts/plan.json'
   ```

2. Let somebody approve the file. Store it as `./approved/plan.json`, together with the request values, the correlation ID
   and the version of the workflow, for example the Git commit.

3. In the run, build a new plan with the stored values. The correlation ID must be the same too.

   ```powershell
   $plan = New-IdlePlan -WorkflowPath './joiner.psd1' -Request $request -Providers $providers
   ```

4. Compare the environment and the plan. Read `$environment` from the connection that the providers use, for example
   `(Get-MgContext).TenantId`, not from a parameter.

   ```powershell
   $approved = [System.Text.Json.Nodes.JsonNode]::Parse((Get-Content -Path './approved/plan.json' -Raw))
   $current = [System.Text.Json.Nodes.JsonNode]::Parse((Export-IdlePlan -Plan $plan))

   if ([string]::IsNullOrWhiteSpace($environment) -or [string]$approved['metadata']['environment'] -ne $environment) {
     throw 'The providers are not connected to the approved environment.'
   }

   # The environment in the metadata was added after the export, so do not compare the metadata.
   $current['metadata'] = $approved['metadata'].DeepClone()
   if (-not [System.Text.Json.Nodes.JsonNode]::DeepEquals($approved, $current)) {
     throw 'The plan differs from the approved plan. Approve it again.'
   }
   ```

5. Run the new plan in the same session:

   ```powershell
   $result = Invoke-IdlePlan -Plan $plan
   ```

## Result

Change a request value and repeat instructions 3 and 4. The run stops with `The plan differs from the approved plan.`

It also stops in these cases, and the plan needs a new approval:

- A [context resolver](../workflows/context-resolver.md) reads other data than before.
- The version of a module has changed.

Values that are `[REDACTED]` or `[TRUNCATED]` in the export are always equal. So use the stored request values, not new ones.
