---
title: Export a plan for review
sidebar_label: Export a plan for review
doc_type: how-to
---

## Goal

You have a JSON file that shows what a run would do. You can review it, store it for an audit or compare it with another
plan.

## Before you start

- You need a workflow. This guide uses `joiner.psd1` from the
  [walkthrough](./walkthrough/01-workflow-definition.md#1-write-the-file).
- IdLE cannot execute or import an exported plan. If only a reviewed plan may run, see
  [Run only an approved plan](./how-to/run-only-an-approved-plan.md).
- Secrets are replaced with `[REDACTED]`. All other request values are in the file, also personal data.
- If `IdentityKeys`, `Intent` or `Context` of the request is larger than 64 KB, the file contains only
  `[TRUNCATED - N bytes]` instead of it.

## Instructions

1. Build a plan. `$providers` contains the [providers of your host](./providers.md).

   ```powershell
   $request = New-IdleRequest -LifecycleEvent 'Joiner' -CorrelationId 'TICKET-4711' -Actor 'HR system' -IdentityKeys @{
     UserPrincipalName = 'max.power@example.com'
   } -Intent @{
     GivenName  = 'Max'
     Surname    = 'Power'
     Department = 'IT'
   }
   $plan = New-IdlePlan -WorkflowPath './joiner.psd1' -Request $request -Providers $providers
   ```

2. Export the plan. The folder must exist.

   ```powershell
   $null = New-Item -ItemType Directory -Path './artifacts' -Force
   Export-IdlePlan -Plan $plan -Path './artifacts/plan.json'
   ```

## Result

Show the steps in the file:

```powershell
$export = Get-Content -Path './artifacts/plan.json' -Raw | ConvertFrom-Json
$export.plan.steps | Select-Object name, stepType, status
$export.plan.steps[0].inputs.attributes.DisplayName
```

```text
name            stepType                    status
----            --------                    ------
Set attributes  IdLE.Step.EnsureAttributes  Planned
Add sales group IdLE.Step.EnsureEntitlement NotApplicable
Report          IdLE.Step.EmitEvent         Planned

Max Power
```

`status` is `Planned` or `NotApplicable`. `inputs` contains the values that the step uses. Values from `State.*` are still
templates, because they are only known during the execution.

## See also

- [Run only an approved plan](./how-to/run-only-an-approved-plan.md)
- [Plan export format](../reference/plan-export-format.md): all fields of the file
