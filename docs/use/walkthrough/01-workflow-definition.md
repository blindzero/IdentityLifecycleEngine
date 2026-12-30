---
title: Walkthrough 1 - Workflow
sidebar_label: "1. Workflow"
doc_type: tutorial
---

## Goal

In this walkthrough, you build a joiner workflow and run it for two new employees with the mock provider. Then you connect
it to Active Directory or Entra ID.

On this page, you write the workflow.

## Before you start

- You need PowerShell 7 and the module `IdLE`, see [Installation](../installation.md).
- Use one folder and one PowerShell session for all pages.

## Instructions

### 1. Write the file

Save this text as `joiner.psd1`:

```powershell title="joiner.psd1"
@{
  Name           = 'Joiner'
  LifecycleEvent = 'Joiner'

  Steps          = @(
    @{
      Name = 'Set attributes'
      Type = 'IdLE.Step.EnsureAttributes'
      With = @{
        IdentityKey = '{{Request.IdentityKeys.UserPrincipalName}}'
        Attributes  = @{
          DisplayName = '{{Request.Intent.GivenName}} {{Request.Intent.Surname}}'
          Department  = '{{Request.Intent.Department}}'
        }
      }
    }
    @{
      Name      = 'Add sales group'
      Type      = 'IdLE.Step.EnsureEntitlement'
      # Only for employees of the sales department
      Condition = @{ Equals = @{ Path = 'Request.Intent.Department'; Value = 'Sales' } }
      With      = @{
        IdentityKey = '{{Request.IdentityKeys.UserPrincipalName}}'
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

- `LifecycleEvent` says for which requests the workflow is: `Joiner`, `Mover`, `Leaver` or
  [your own name](../workflows.md#keys-of-a-workflow).
- Each step has a `Name` for you and a `Type` that says what it does. `With` contains its input.
- IdLE replaces the text between `{{` and `}}` with values of the request.
- `Condition` limits the second step to the sales department.

### 2. Check it

```powershell
Import-Module -Name IdLE
Test-IdleWorkflow -WorkflowPath './joiner.psd1'
```

```text
IsValid WorkflowName LifecycleEvent StepCount
------- ------------ -------------- ---------
   True Joiner       Joiner                 3
```

## Result

The file is a valid workflow with three steps. If you made a typing error, `Test-IdleWorkflow` stops with a message that
names the step and the key.

## Next

- [2. Request](./02-request-creation.md): create the requests for two new employees
