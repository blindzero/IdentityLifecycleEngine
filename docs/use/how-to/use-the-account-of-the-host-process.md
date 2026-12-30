---
title: Use the account of the host process
sidebar_label: Use the account of the host process
doc_type: how-to
---

## Goal

IdLE changes Active Directory with the account that runs your script or service. You do not need a stored password.

## Before you start

- The account needs the permissions in Active Directory for all steps of the workflow.
- You need a workflow for Active Directory and a request in `$request`. This guide uses `leaver.psd1` from
  [Skip a step for protected accounts](./skip-step-for-protected-accounts.md). Every other workflow for Active Directory works
  too.
- This is not possible for Entra ID and Entra Connect, see [Types of auth sessions](../providers.md#types-of-auth-sessions).

## Instructions

1. Create a broker that selects the host process for every step:

   ```powershell
   $broker = New-IdleAuthSession -AuthSessionType 'HostProcess'
   ```

   If other steps need a credential or a token, use `@{ AuthSessionType = 'HostProcess' }` as a value in the
   [session map](../providers.md#broker).

2. Add the broker to the provider map:

   ```powershell
   $providers = @{
     Identity          = New-IdleADIdentityProvider
     AuthSessionBroker = $broker
   }
   ```

   The same broker works for Exchange Online. Call `Connect-ExchangeOnline` first, and add
   `ExchangeOnline = New-IdleExchangeOnlineProvider` to the map.

3. Run the workflow with the account:

   ```powershell
   $plan = New-IdlePlan -WorkflowPath './leaver.psd1' -Request $request -Providers $providers
   $result = Invoke-IdlePlan -Plan $plan
   ```

## Result

```powershell
$result.Steps | Select-Object Name, Status, Error
```

All steps are `Completed`. If a step is `Failed` and `Error` reports missing access, check the permissions of the account.
