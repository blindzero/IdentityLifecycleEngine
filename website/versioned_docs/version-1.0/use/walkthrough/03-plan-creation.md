---
title: Walkthrough 3 - Plan
sidebar_label: "3. Plan"
doc_type: tutorial
---

## Goal

You build one plan for each employee and see what IdLE would do, before it changes anything. You also see that IdLE finds
errors at this point and not in the middle of a run.

## Instructions

### 1. Create the provider

The mock provider stores the accounts in memory. `Identity` is its alias. The steps use this alias by default.

```powershell
$providers = @{ Identity = New-IdleMockIdentityProvider }
```

Planning already needs the provider, because IdLE checks if it supports all steps. See
[Capabilities](../../about/concepts.md#capabilities).

### 2. Build the plan for sales

```powershell
$salesPlan = New-IdlePlan -WorkflowPath './joiner.psd1' -Request $salesRequest -Providers $providers
$salesPlan.Steps | Select-Object Name, Status
```

```text
Name            Status
----            ------
Set attributes  Planned
Add sales group Planned
Report          Planned
```

The plan already contains the values of the request:

```powershell
$salesPlan.Steps[0].With.Attributes.DisplayName
```

```text
Max Power
```

### 3. Build the plan for IT

```powershell
$itPlan = New-IdlePlan -WorkflowPath './joiner.psd1' -Request $itRequest -Providers $providers
$itPlan.Steps | Select-Object Name, Status
```

```text
Name            Status
----            ------
Set attributes  Planned
Add sales group NotApplicable
Report          Planned
```

Anna does not work in sales. The condition is false, so the step is not a part of this run.

### 4. Make a mistake

This request has no department:

```powershell
$badRequest = New-IdleRequest -LifecycleEvent 'Joiner' -IdentityKeys @{
  UserPrincipalName = 'tom.lake@example.com'
} -Intent @{
  GivenName = 'Tom'
  Surname   = 'Lake'
}
New-IdlePlan -WorkflowPath './joiner.psd1' -Request $badRequest -Providers $providers
```

IdLE stops with an error. It names the step and the missing value:

```text
Template resolution error in step 'Set attributes': Path 'Request.Intent.Department' resolved to null or does not exist. Ensure the request contains all required values. (Parameter 'Workflow')
```

There is no plan, so IdLE cannot change anything.

## Result

You have two plans: `$salesPlan` with three steps for Max, and `$itPlan` with two steps for Anna. No account has changed
yet.

## Next

- [4. Execution](./04-invoke-results.md): execute both plans and look at the results
