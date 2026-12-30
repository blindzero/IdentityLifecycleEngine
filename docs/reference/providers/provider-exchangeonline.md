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

- The module `ExchangeOnlineManagement` 3.2.0 or later
- The Exchange role *Mail Recipients* for mailbox settings, and *Recipient Management* for permissions

## Authentication

The auth session is an object with these properties:

| Property | Notes |
| --- | --- |
| `AccessToken` | Token for `https://outlook.office365.com/.default`. It contains `Exchange.Manage` in `scp` (delegated), or `Exchange.ManageAsApp` in `roles` (application). The method `GetAccessToken()` is also possible. |
| `Organization` | For an application, for example `example.onmicrosoft.com` |
| `UserPrincipalName` | For a user, for example `admin@example.com` |

`AccessToken` and one of the other two are required.

```powershell
$session = [pscustomobject]@{ AccessToken = $token; Organization = 'example.onmicrosoft.com' }

$broker = New-IdleAuthSession -DefaultAuthSession $session -AuthSessionType 'OAuth'

$providers = @{
  ExchangeOnline    = New-IdleExchangeOnlineProvider
  AuthSessionBroker = $broker
}
```

- The provider opens its own connection for each session. Every step has only the permissions of its session.
- Later steps with the same session use the same connection. It stays open until PowerShell ends. When the provider opens
  another connection, it closes its connections with an expired token.
- A token is valid for a limited time. For long runs, the broker must return a new one when the old one expires.

With the session type `HostProcess`, the provider uses the connection that the host opened with `Connect-ExchangeOnline`:

| Case | Command |
| --- | --- |
| Interactive, with a browser | `Connect-ExchangeOnline -UserPrincipalName admin@example.com` |
| Interactive, without a browser on this computer | `Connect-ExchangeOnline -Device` |
| Unattended, certificate in the certificate store (only on Windows) | `Connect-ExchangeOnline -CertificateThumbprint '<thumbprint>' -AppId '<app-id>' -Organization '<tenant>.onmicrosoft.com'` |
| Unattended, certificate file | `Connect-ExchangeOnline -CertificateFilePath '<file>.pfx' -CertificatePassword $password -AppId '<app-id>' -Organization '<tenant>.onmicrosoft.com'` |

See [Use the account of the host process](../../use/how-to/use-the-account-of-the-host-process.md) and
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
| `No active Exchange Online session detected` | Session type `HostProcess`, but the host did not call `Connect-ExchangeOnline` |
| `the auth session has no access token`, `no Organization or UserPrincipalName` | The broker returned a session of another form |
| `The command is not available for this auth session` | The Exchange roles of the account do not allow this command |
| `Mailbox ... not found` | The mailbox does not exist |
| `couldn't be found`, but the mailbox exists | A user (not an application) can read the mailbox, but has no permission to change it. Exchange Online then reports it as not found. |
| HTTP status 401 | The token is not for Exchange Online, or it has expired |
| `Connect-ExchangeOnline` fails after Microsoft Graph or Az modules were loaded | The modules use other versions of the same libraries. Use an access token, or connect to Exchange Online first. |

## Example

```powershell
@{
  Name = 'Set permissions of the shared mailbox'
  Type = 'IdLE.Step.Mailbox.EnsurePermissions'
  With = @{
    IdentityKey = 'shared@example.com'
    Permissions = @(
      @{ AssignedUser = 'user1@example.com'; Right = 'FullAccess'; Ensure = 'Present' }
      @{ AssignedUser = 'leaver@example.com'; Right = 'FullAccess'; Ensure = 'Absent' }
    )
  }
}
```

<CodeBlock language="powershell" title="examples/workflows/templates/exo-joiner.psd1">{ExoJoinerMailboxBaseline}</CodeBlock>

<CodeBlock language="powershell" title="examples/workflows/templates/exo-leaver.psd1">{ExoLeaverMailboxOffboarding}</CodeBlock>
