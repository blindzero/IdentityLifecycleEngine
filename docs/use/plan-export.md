---
title: Export a plan for review
sidebar_label: Export a plan for review
doc_type: how-to
---

## Goal

You have a JSON file that shows what a run would do. You can review it, store it for an audit or compare it with another
plan.

## Before you start

- IdLE cannot execute or import an exported plan. If only a reviewed plan may run, see
  [Run only an approved plan](./how-to/run-only-an-approved-plan.md).
- Secrets are replaced with `[REDACTED]`. All other request values are in the file, also personal data.
- If `IdentityKeys`, `Intent` or `Context` of the request is larger than 64 KB, the file contains only
  `[TRUNCATED - N bytes]` instead of it.

## Steps

1. Build a plan. `$providers` contains the [providers of your host](./providers.md).

   ```powershell
   $request = New-IdleRequest -LifecycleEvent 'Joiner' -CorrelationId 'TICKET-4711' -Actor 'HR system' -IdentityKeys @{
     EmployeeId = '12345'
   } -Intent @{
     GivenName  = 'Max'
     Surname    = 'Power'
     Department = 'IT'
   }
   $plan = New-IdlePlan -WorkflowPath './joiner.psd1' -Request $request -Providers $providers
   ```

2. Export the plan. The folder must exist. Use a full path, because a relative path can point to another folder
   ([issue 440](https://github.com/blindzero/IdentityLifecycleEngine/issues/440)).

   ```powershell
   $null = New-Item -ItemType Directory -Path './artifacts' -Force
   Export-IdlePlan -Plan $plan -Path "$PWD/artifacts/plan.json"
   ```

## Result

Show the steps in the file:

```powershell
$export = Get-Content -Path './artifacts/plan.json' -Raw | ConvertFrom-Json
$export.plan.steps | Select-Object name, stepType, status, inputs
```

`status` is `Planned` or `NotApplicable`. `inputs` contains the values that the step uses. Values from `State.*` are still
templates, because they are only known during the execution.

All fields: [Plan export specification](../reference/specs/plan-export.md)
