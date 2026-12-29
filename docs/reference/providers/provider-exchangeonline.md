---
title: Exchange Online provider
sidebar_label: Exchange Online
doc_type: reference
---

import CodeBlock from '@theme/CodeBlock';

import ExoJoinerMailboxBaseline from '@site/../examples/workflows/templates/exo-joiner.psd1';
import ExoLeaverMailboxOffboarding from '@site/../examples/workflows/templates/exo-leaver.psd1';

## Summary

`New-IdleExchangeOnlineProvider` creates a provider for mailboxes in Exchange Online. Default alias in the step types:
`ExchangeOnline`.

## Requirements

- The module `ExchangeOnlineManagement` 3.1.0 or later
- A connection that is open before IdLE runs, see [Authentication](#authentication)
- The Exchange role *Mail Recipients* for mailbox settings, and *Recipient Management* for permissions

## Authentication

The provider uses the connection that the host opened with `Connect-ExchangeOnline`. It ignores the auth session of the
broker ([issue 429](https://github.com/blindzero/IdentityLifecycleEngine/issues/429)), so all steps have the same
permissions. A broker is still required. It can return `$null`, see
[Use the account of the host process](../../use/how-to/use-the-account-of-the-host-process.md).

```powershell
Connect-ExchangeOnline -UserPrincipalName admin@contoso.com

$broker = [pscustomobject]@{}
$broker | Add-Member -MemberType ScriptMethod -Name AcquireAuthSession -Value { param($Name, $Options) $null }

$providers = @{
  ExchangeOnline    = New-IdleExchangeOnlineProvider
  AuthSessionBroker = $broker
}
```

| Case | Command |
| --- | --- |
| Interactive, with a browser | `Connect-ExchangeOnline -UserPrincipalName admin@contoso.com` |
| Interactive, without a browser on this computer | `Connect-ExchangeOnline -Device` |
| Unattended, certificate in the certificate store (only on Windows) | `Connect-ExchangeOnline -CertificateThumbprint '<thumbprint>' -AppId '<app-id>' -Organization '<tenant>.onmicrosoft.com'` |
| Unattended, certificate file | `Connect-ExchangeOnline -CertificateFilePath '<file>.pfx' -CertificatePassword $password -AppId '<app-id>' -Organization '<tenant>.onmicrosoft.com'` |
| With a token that the host already has | `Connect-ExchangeOnline -AccessToken '<token>' -UserPrincipalName admin@contoso.com` |

A token must be for `https://outlook.office365.com/.default`. It contains `Exchange.Manage` in `scp` (delegated), or
`Exchange.ManageAsApp` in `roles` (application). More information:
[Connect to Exchange Online PowerShell](https://learn.microsoft.com/powershell/exchange/connect-to-exchange-online-powershell)

## Step types

| Step type | Effect |
| --- | --- |
| `IdLE.Step.Mailbox.GetInfo` | Read the mailbox for later steps |
| `IdLE.Step.Mailbox.EnsureType` | Convert the mailbox: user, shared, room or equipment |
| `IdLE.Step.Mailbox.EnsureOutOfOffice` | Set or remove the automatic reply |
| `IdLE.Step.Mailbox.EnsurePermissions` | Add or remove `FullAccess`, `SendAs` and `SendOnBehalf` |

- `IdentityKey` is the UPN, the primary SMTP address or the GUID of the mailbox.
- Exchange Online can return a delegate as a name or a GUID. The provider then looks for the recipient. If it does not find
  one, it writes the event `IdLE.Provider.ExchangeOnline.DelegateNotResolved`, and you must check this delegate by hand.
- The provider does not change *Deny* entries, and it does not count them as granted.
- A change of permissions can take some minutes until it is visible.

## Data for context resolvers

None.

## Options

None.

## Errors

| Message | Cause |
| --- | --- |
| `'ExchangeOnlineManagement' is not available` | The module is not installed |
| `'Get-EXOMailbox' is not available` | The module is not imported: `Import-Module ExchangeOnlineManagement` |
| `No active Exchange Online session detected` | `Connect-ExchangeOnline` was not called |
| `Mailbox ... not found` | The mailbox does not exist |
| HTTP status 401 with `-AccessToken` | The token is not for Exchange Online |
| `Connect-ExchangeOnline` fails after Microsoft Graph or Az modules were loaded | The modules use other versions of the same libraries. Connect to Exchange Online first, or use `-AccessToken`. |

## Example

```powershell
@{
  Name = 'Set permissions of the shared mailbox'
  Type = 'IdLE.Step.Mailbox.EnsurePermissions'
  With = @{
    IdentityKey = 'shared@contoso.com'
    Permissions = @(
      @{ AssignedUser = 'user1@contoso.com'; Right = 'FullAccess'; Ensure = 'Present' }
      @{ AssignedUser = 'leaver@contoso.com'; Right = 'FullAccess'; Ensure = 'Absent' }
    )
  }
}
```

<CodeBlock language="powershell" title="examples/workflows/templates/exo-joiner.psd1">{ExoJoinerMailboxBaseline}</CodeBlock>

<CodeBlock language="powershell" title="examples/workflows/templates/exo-leaver.psd1">{ExoLeaverMailboxOffboarding}</CodeBlock>
