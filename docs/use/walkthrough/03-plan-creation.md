---
title: Walkthrough 3 - Plan
sidebar_label: "3. Plan"
doc_type: tutorial
---

## Goal

You see what IdLE would do before it changes anything.

## Steps

### 1. Create the provider

The mock provider stores the accounts in memory. `Identity` is its alias. The steps use this alias by default.

```powershell
$providers = @{ Identity = New-IdleMockIdentityProvider }
```

### 2. Build the plan

```powershell
$plan = New-IdlePlan -WorkflowPath './joiner.psd1' -Request $request -Providers $providers
$plan.Steps | Select-Object Name, Status
```

All three steps have the status `Planned`.

### 3. Look at the values

```powershell
$plan.Steps[0].With.Attributes
```

`DisplayName` is `Max Power`. IdLE inserted the values of the request.

### 4. Build a plan for the other department

```powershell
$itPlan = New-IdlePlan -WorkflowPath './joiner.psd1' -Request $itRequest -Providers $providers
$itPlan.Steps | Select-Object Name, Status
```

Now `Add sales group` has the status `NotApplicable`, because its condition is false.

### 5. Make a mistake

This request has no department:

```powershell
$badRequest = New-IdleRequest -LifecycleEvent 'Joiner' -IdentityKeys @{ EmployeeId = '1' } -Intent @{
  GivenName = 'Tom'
  Surname   = 'Lake'
}
New-IdlePlan -WorkflowPath './joiner.psd1' -Request $badRequest -Providers $providers
```

IdLE stops with an error that names the step and `Request.Intent.Department`. No account was changed.

## Result

You have a plan for Max in `$plan`, and nothing has happened yet.

## Next

[Walkthrough 4: execute the plan](./04-invoke-results.md)
