---
title: Mock provider
sidebar_label: Mock
doc_type: reference
---

## Summary

`New-IdleMockIdentityProvider` creates a provider that stores accounts only in memory. Use it to test workflows and for
demos.

:::warning

The accounts exist only as long as the provider object. Use the same object for all runs that belong together. With a new
object or in a new PowerShell session, all accounts are gone, and a repeated run reports `Changed = $true` again.

:::

## Requirements

None.

## Authentication

None. A step with `With.AuthSessionName` still needs an `AuthSessionBroker` and fails without one.

## Step types

| Step type | Effect |
| --- | --- |
| `IdLE.Step.EnsureAttributes` | Set attributes. A missing account is created. |
| `IdLE.Step.DisableIdentity` | Disable the account. A missing account is created. |
| `IdLE.Step.EnsureEntitlement` | Add or remove one entitlement of any kind |
| `IdLE.Step.PruneEntitlements`, `IdLE.Step.PruneEntitlementsEnsureKeep` | Remove entitlements except a list |

The account must exist if an entitlement is added.

Planning fails for all other step types, for example `IdLE.Step.CreateIdentity`.

## Data for context resolvers

| Capability | Values |
| --- | --- |
| `IdLE.Identity.Read` | `Enabled` and all stored `Attributes`. A missing account is created with `Enabled = $true`. |
| `IdLE.Entitlement.List` | `Kind` and `Id` as stored. The list is empty for a missing account. |

## Options

| Parameter | Default | Description |
| --- | --- | --- |
| `-InitialStore` | Empty | Hashtable with accounts. The key is the `IdentityKey`. |

## Example

```powershell
$providers = @{
  Identity = New-IdleMockIdentityProvider -InitialStore @{
    mpower = @{
      IdentityKey  = 'mpower'
      Enabled      = $true
      Attributes   = @{ DisplayName = 'Max Power' }
      Entitlements = @( @{ Kind = 'Group'; Id = 'Sales' } )
    }
  }
}
```
