---
title: Quick start
sidebar_label: Quick Start
doc_type: tutorial
---

## Goal

You run a first workflow in five minutes. On the way, you meet the parts of every run: a workflow, a request, a provider
and a plan.

The workflow uses the mock provider, so it changes no system.

## Before you start

- You need PowerShell 7 and the module `IdLE`, see [Installation](./installation.md).
- Use an empty folder and one PowerShell session for all commands.

## Instructions

### 1. Write a workflow

A workflow is a file that contains only data. This one has two steps: write an event and set two attributes.

```powershell
Import-Module -Name IdLE

Set-Content -Path './quickstart.psd1' -Value @'
@{
  Name           = 'Quick start'
  LifecycleEvent = 'Joiner'

  Steps          = @(
    # Writes a message to the result of the run
    @{
      Name = 'Start'
      Type = 'IdLE.Step.EmitEvent'
      With = @{ Message = 'Hello {{Request.Intent.GivenName}}' }
    }
    # Changes the account only if a value is different
    @{
      Name = 'Set name'
      Type = 'IdLE.Step.EnsureAttributes'
      With = @{
        IdentityKey = '{{Request.IdentityKeys.EmployeeId}}'
        Attributes  = @{
          GivenName = '{{Request.Intent.GivenName}}'
          Surname   = '{{Request.Intent.Surname}}'
        }
      }
    }
  )
}
'@
```

The text between `{{` and `}}` is a placeholder. The values come from the request, which you create next.

### 2. Create a request

The request says what happens to whom. Its values replace the placeholders in the workflow: `GivenName` in `-Intent`
replaces `{{Request.Intent.GivenName}}`.

```powershell
$request = New-IdleRequest -LifecycleEvent 'Joiner' -IdentityKeys @{
  EmployeeId = '12345'
} -Intent @{
  GivenName = 'Max'
  Surname   = 'Power'
}
```

### 3. Create a provider

A provider makes the changes in a system. The mock provider stores them only in memory.

```powershell
$providers = @{ Identity = New-IdleMockIdentityProvider }
```

`Identity` is the alias of the provider. You can choose any name, but the steps look for `Identity` if they do not name
another alias in `With.Provider`.

### 4. Build the plan

IdLE checks the workflow and inserts the values. It does not change anything yet.

```powershell
$plan = New-IdlePlan -WorkflowPath './quickstart.psd1' -Request $request -Providers $providers
$plan.Steps | Select-Object Name, Status
```

```text
Name     Status
----     ------
Start    Planned
Set name Planned
```

### 5. Execute the plan

```powershell
$result = Invoke-IdlePlan -Plan $plan
```

The command returns the result of the run. You look at it in the next section.

## Result

```powershell
$result.Status
```

```text
Completed
```

The events show what happened. The first step greets Max, so the value of the request is in the message:

```powershell
$result.Events | Select-Object StepName, Message
```

```text
StepName Message
-------- -------
         Plan execution started.
Start    Step 'Start' started.
Start    Hello Max
Start    Step 'Start' completed.
Set name Step 'Set name' started.
Set name Step 'Set name' completed.
         Plan execution finished (status: Completed).
```

## Next

- [1. Workflow](./walkthrough/01-workflow-definition.md): the walkthrough builds a workflow with a condition and a group,
  and connects it to a real system
