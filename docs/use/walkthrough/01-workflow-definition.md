---
title: Walkthrough 1 - Workflow
sidebar_label: "1. Workflow"
doc_type: tutorial
---

## Goal

In this walkthrough, you build a joiner workflow, run it with the mock provider and prepare it for Active Directory. On
this page, you write the workflow.

## Steps

You need PowerShell 7 and the module `IdLE`, see [Installation](../installation.md). Use one folder and one PowerShell
session for all pages.

### 1. Write the file

Save this text as `joiner.psd1`:

```powershell
@{
  Name           = 'Joiner'
  LifecycleEvent = 'Joiner'

  Steps          = @(
    @{
      Name = 'Set attributes'
      Type = 'IdLE.Step.EnsureAttributes'
      With = @{
        IdentityKey = '{{Request.IdentityKeys.EmployeeId}}'
        Attributes  = @{
          DisplayName = '{{Request.Intent.GivenName}} {{Request.Intent.Surname}}'
          Department  = '{{Request.Intent.Department}}'
        }
      }
    }
    @{
      Name      = 'Add sales group'
      Type      = 'IdLE.Step.EnsureEntitlement'
      Condition = @{ Equals = @{ Path = 'Request.Intent.Department'; Value = 'Sales' } }
      With      = @{
        IdentityKey = '{{Request.IdentityKeys.EmployeeId}}'
        Entitlement = @{ Kind = 'Group'; Id = 'Sales' }
        State       = 'Present'
      }
    }
    @{
      Name = 'Report'
      Type = 'IdLE.Step.EmitEvent'
      With = @{ Message = 'The account of {{Request.Intent.GivenName}} is ready.' }
    }
  )
}
```

### 2. Read it

- `LifecycleEvent` says for which requests the workflow is.
- Each step has a `Name` for you and a `Type` that says what it does. `With` contains its input.
- IdLE replaces the text between `{{` and `}}` with values of the request.
- `Condition` limits the second step to the sales department.

### 3. Check it

```powershell
Import-Module -Name IdLE
Test-IdleWorkflow -WorkflowPath './joiner.psd1'
```

## Result

`IsValid` is `True`, and `StepCount` is 3. If you made a typing error, the message names the step and the key.

## Next

[Walkthrough 2: create a request](./02-request-creation.md)
