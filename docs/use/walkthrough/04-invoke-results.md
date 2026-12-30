---
title: Walkthrough 4 - Execution
sidebar_label: "4. Execution"
doc_type: tutorial
---

## Goal

You execute both plans and see what IdLE did. Then you repeat a run.

## Instructions

### 1. Execute the plan for sales

```powershell
$salesResult = Invoke-IdlePlan -Plan $salesPlan
$salesResult.Status
```

```text
Completed
```

`Changed` shows which steps changed something:

```powershell
$salesResult.Steps | Select-Object Name, Status, Changed
```

```text
Name            Status    Changed
----            ------    -------
Set attributes  Completed    True
Add sales group Completed    True
Report          Completed   False
```

The account and the group membership are new. `Report` only writes an event.

### 2. Look at the events

```powershell
$salesResult.Events | Select-Object StepName, Message
```

```text
StepName        Message
--------        -------
                Plan execution started.
Set attributes  Step 'Set attributes' started.
Set attributes  Step 'Set attributes' completed.
Add sales group Step 'Add sales group' started.
Add sales group Step 'Add sales group' completed.
Report          Step 'Report' started.
Report          The account of Max is ready.
Report          Step 'Report' completed.
                Plan execution finished (status: Completed).
```

### 3. Execute the plan for IT

```powershell
$itResult = Invoke-IdlePlan -Plan $itPlan
$itResult.Steps | Select-Object Name, Status, Changed
```

```text
Name            Status        Changed
----            ------        -------
Set attributes  Completed        True
Add sales group NotApplicable
Report          Completed       False
```

IdLE did not run the step for the sales group.

### 4. Repeat the run for sales

Use the same `$providers` as before. The mock provider keeps the accounts only as long as this object exists.

```powershell
$repeatPlan = New-IdlePlan -WorkflowPath './joiner.psd1' -Request $salesRequest -Providers $providers
$repeatResult = Invoke-IdlePlan -Plan $repeatPlan
$repeatResult.Steps | Select-Object Name, Status, Changed
```

```text
Name            Status    Changed
----            ------    -------
Set attributes  Completed   False
Add sales group Completed   False
Report          Completed   False
```

## Result

Both runs are completed, and the second run for Max changed nothing. The account already had the right values and the group.
So you can repeat a run, for example after an error.

## Next

The next two pages are independent. Use the one for the system that you have:

- [5. Active Directory](./05-active-directory.md): connect the workflow to a test domain
- [6. Entra ID](./06-entra-id.md): connect the workflow to a test tenant
