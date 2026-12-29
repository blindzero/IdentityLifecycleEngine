---
title: Quick start
sidebar_label: Quick Start
doc_type: tutorial
---

## Goal

You run a first workflow in five minutes. It uses the mock provider, so it changes no system.

## Steps

You need PowerShell 7 and the module `IdLE`, see [Installation](./installation.md). Run all commands in one session.

### 1. Write a workflow

A workflow is a file that contains only data. This one has two steps: write an event and set two attributes.

```powershell
Import-Module -Name IdLE

$workflowPath = Join-Path ([System.IO.Path]::GetTempPath()) 'idle-quickstart.psd1'

Set-Content -Path $workflowPath -Value @'
@{
  Name           = 'Quick start'
  LifecycleEvent = 'Joiner'

  Steps          = @(
    @{
      Name = 'Start'
      Type = 'IdLE.Step.EmitEvent'
      With = @{ Message = 'Hello {{Request.Intent.GivenName}}' }
    }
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

### 2. Create a request

The request says what happens to whom. IdLE inserts its values into the text between `{{` and `}}`.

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

### 4. Build the plan

IdLE checks the workflow and inserts the values. It does not change anything yet.

```powershell
$plan = New-IdlePlan -WorkflowPath $workflowPath -Request $request -Providers $providers
$plan.Steps | Select-Object Name, Status
```

### 5. Execute the plan

```powershell
$result = Invoke-IdlePlan -Plan $plan
```

## Result

```powershell
$result.Status
$result.Events | Select-Object StepName, Message
```

The status is `Completed`. The events contain the message `Hello Max` and the start and the end of every step.

## Next

The [walkthrough](./walkthrough/01-workflow-definition.md) builds a workflow with conditions and groups, and shows how to
connect a real system.
