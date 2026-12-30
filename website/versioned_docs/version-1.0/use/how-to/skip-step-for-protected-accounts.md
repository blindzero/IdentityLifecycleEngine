---
title: Skip a step for protected accounts
sidebar_label: Skip a step for protected accounts
doc_type: how-to
---

## Goal

A leaver workflow does not disable accounts that are members of a protected group.

## Before you start

- The provider must support the capability `IdLE.Entitlement.List`, see the
  [provider reference](../../reference/providers.md).
- The providers for Active Directory and Entra ID return only direct memberships. The condition does not find
  accounts that are members through a nested group.
- IdLE reads the groups only during planning. If time passes before the execution, for example for an approval, build a
  new plan and check it again.

## Instructions

1. Save the workflow as `leaver.psd1`. The context resolver reads the groups of the account during planning. The
   condition skips the step if the protected group is one of them.

   ```powershell title="leaver.psd1"
   @{
     Name             = 'Leaver'
     LifecycleEvent   = 'Leaver'

     ContextResolvers = @(
       @{
         Capability = 'IdLE.Entitlement.List'
         With       = @{
           IdentityKey = '{{Request.IdentityKeys.SamAccountName}}'
           Provider    = 'Identity'
         }
       }
     )

     Steps            = @(
       @{
         Name      = 'Disable account'
         Type      = 'IdLE.Step.DisableIdentity'
         Condition = @{
           NotContains = @{
             Path  = 'Request.Context.Views.Identity.Entitlements.Id'
             Value = 'CN=Protected-Accounts,OU=Groups,DC=example,DC=com'
           }
         }
         With      = @{ IdentityKey = '{{Request.IdentityKeys.SamAccountName}}' }
       }
     )
   }
   ```

2. Replace `Value` with the ID of your group. Active Directory uses the distinguished name, Entra ID the object ID.

3. Build a plan for a member of the group. `$providers` contains the [providers of your host](../providers.md).

   ```powershell
   $request = New-IdleRequest -LifecycleEvent 'Leaver' -IdentityKeys @{ SamAccountName = 'breakglass' }
   $plan = New-IdlePlan -WorkflowPath './leaver.psd1' -Request $request -Providers $providers
   ```

## Result

```powershell
$plan.Steps | Select-Object Name, Status
```

```text
Name            Status
----            ------
Disable account NotApplicable
```

IdLE skips the step for this account. For all other accounts it is `Planned`.

If the status is wrong, compare `Value` with the IDs that the context resolver found:

```powershell
$plan.Request.Context.Views.Identity.Entitlements.Id
```
