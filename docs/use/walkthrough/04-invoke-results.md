---
title: Walkthrough 4 - Execution
sidebar_label: "4. Execution"
doc_type: tutorial
---

## Goal

You execute the plan and see what IdLE did.

## Steps

### 1. Execute the plan

```powershell
$result = Invoke-IdlePlan -Plan $plan
$result.Status
```

The status is `Completed`.

### 2. Look at the steps

```powershell
$result.Steps | Select-Object Name, Status, Changed
```

The first two steps have `Changed = True`: the account and the group are new.

### 3. Look at the events

```powershell
$result.Events | Select-Object TimestampUtc, StepName, Message
```

IdLE wrote an event for the start and the end of each step, and the message of the step `Report`.

### 4. Run it again

```powershell
$secondPlan = New-IdlePlan -WorkflowPath './joiner.psd1' -Request $request -Providers $providers
$secondResult = Invoke-IdlePlan -Plan $secondPlan
$secondResult.Steps | Select-Object Name, Status, Changed
```

## Result

All steps have `Changed = False`. The account already had the right values, so there was nothing to do. You can repeat a
run without risk, for example after an error.

## Next

[Walkthrough 5: connect a real system](./05-providers-authentication.md)
