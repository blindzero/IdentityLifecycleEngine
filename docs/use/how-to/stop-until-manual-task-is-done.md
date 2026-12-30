---
title: Stop a run until a manual task is done
sidebar_label: Stop until a manual task is done
doc_type: how-to
---

## Goal

A leaver workflow does not disable the account until somebody confirms that the company data on private devices is wiped.
The run stops with an event that names the task.

## Before you start

IdLE reads the confirmation from the request. Your host must know it, for example from a ticket.

## Instructions

1. Save the workflow as `leaver.psd1`. If the value from the host is not `true`, the run stops. This is the default of
   [`OnPreconditionFalse`](../workflows/preconditions.md#results).

   ```powershell title="leaver.psd1"
   @{
     Name           = 'Leaver'
     LifecycleEvent = 'Leaver'

     Steps          = @(
       @{
         Name              = 'Disable account'
         Type              = 'IdLE.Step.DisableIdentity'
         Precondition      = @{
           Equals = @{ Path = 'Request.Context.Byod.WipeConfirmed'; Value = 'true' }
         }
         PreconditionEvent = @{
           Type    = 'Contoso.ManualActionRequired'
           Level   = 'Warning'
           Message = 'Wipe the company data on the private devices.'
         }
         With              = @{ IdentityKey = '{{Request.IdentityKeys.SamAccountName}}' }
       }
     )
   }
   ```

2. Run the workflow without the confirmation. `$providers` contains the [providers of your host](../providers.md).

   ```powershell
   $keys = @{ SamAccountName = 'mpower' }
   $request = New-IdleRequest -LifecycleEvent 'Leaver' -IdentityKeys $keys -Context @{ Byod = @{ WipeConfirmed = $false } }
   $plan = New-IdlePlan -WorkflowPath './leaver.psd1' -Request $request -Providers $providers
   $result = Invoke-IdlePlan -Plan $plan
   ```

3. Read the task from the events:

   ```powershell
   $result.Events | Where-Object Type -eq 'Contoso.ManualActionRequired' | Select-Object StepName, Message
   ```

   ```text
   StepName        Message
   --------        -------
   Disable account Wipe the company data on the private devices.
   ```

4. When the task is done, create a new request and a new plan. The old plan keeps the old value.

   ```powershell
   $request = New-IdleRequest -LifecycleEvent 'Leaver' -IdentityKeys $keys -Context @{ Byod = @{ WipeConfirmed = $true } }
   $plan = New-IdlePlan -WorkflowPath './leaver.psd1' -Request $request -Providers $providers
   $confirmedResult = Invoke-IdlePlan -Plan $plan
   ```

## Result

```powershell
$result.Status, $confirmedResult.Status
```

```text
Blocked
Completed
```

The first run has the status `Blocked`, and no later step ran. The second run has the status `Completed`.
