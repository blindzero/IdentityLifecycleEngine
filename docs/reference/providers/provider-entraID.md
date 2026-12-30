---
title: Entra ID provider
sidebar_label: Entra ID
doc_type: reference
---

import CodeBlock from '@theme/CodeBlock';

import EntraJoiner from '@site/../examples/workflows/templates/entraid-joiner.psd1';
import EntraLeaver from '@site/../examples/workflows/templates/entraid-leaver.psd1';

## Summary

`New-IdleEntraIDIdentityProvider` creates a provider for user accounts, groups and administrative units in Entra ID. It uses Microsoft Graph v1.0. Default alias in the step types: `Identity`.

## Requirements

- Access to `https://graph.microsoft.com`
- An access token with these permissions:

| Task | Permission |
| --- | --- |
| Read accounts | `User.Read.All` |
| Create accounts | `User.Create` and `User.Read.All` |
| Change attributes | `User.ReadWrite.All` |
| Enable or disable accounts | `User.EnableDisableAccount.All` and `User.Read.All` |
| Delete accounts | `User.DeleteRestore.All` |
| Revoke sessions | `User.RevokeSessions.All` |
| Read group memberships | `Group.Read.All` |
| Change group memberships | `GroupMember.ReadWrite.All` |
| Read administrative units | `AdministrativeUnit.Read.All` |
| Change administrative units | `AdministrativeUnit.ReadWrite.All` |

The names are the same for application and delegated permissions. With delegated permissions, the signed-in user also needs
an Entra role, for example *User Administrator*. Accounts with an administrator role can need more, see
[Who can perform sensitive actions](https://learn.microsoft.com/graph/api/resources/users#who-can-perform-sensitive-actions).

## Authentication

The auth session is an access token for Microsoft Graph in one of these forms:

- Text
- Object with the property `AccessToken` or the method `GetAccessToken()`
- `PSCredential` with the token as password

To get a token, see [Get an access token for Entra ID](../../use/how-to/get-an-access-token-for-entra-id.md).

The provider cannot use the account of the host process.

```powershell
$broker = New-IdleAuthSession -DefaultAuthSession $accessToken -AuthSessionType 'OAuth'

$providers = @{
  Identity          = New-IdleEntraIDIdentityProvider
  AuthSessionBroker = $broker
}
```

## Step types

| Step type | Effect |
| --- | --- |
| `IdLE.Step.CreateIdentity` | Create an account. An existing account is not changed. |
| `IdLE.Step.EnsureAttributes` | Set or clear attributes |
| `IdLE.Step.EnableIdentity`, `IdLE.Step.DisableIdentity` | Enable or disable the account |
| `IdLE.Step.RevokeIdentitySessions` | Revoke the sign-in sessions. This can take some minutes. |
| `IdLE.Step.DeleteIdentity` | Delete the account. Needs `-AllowDelete`. |
| `IdLE.Step.EnsureEntitlement` | Add or remove one group or administrative unit |
| `IdLE.Step.PruneEntitlements` | Remove all entitlements of one kind except a list |
| `IdLE.Step.PruneEntitlementsEnsureKeep` | The same, and add the missing entitlements of the list |

- `IdentityKey` is the object ID, the UPN or the mail address.
- The entitlement kinds are `Group` and `AdministrativeUnit`. `Id` is the object ID or the display name. If more than one
  object has this name, the step fails.
- `IdLE.Step.EnsureEntitlement` fails if the group or the administrative unit does not exist, also with `State = 'Absent'`.
- The provider reads only direct memberships.

## Attributes

### CreateIdentity

| Attribute | Notes |
| --- | --- |
| `UserPrincipalName` | Default: `IdentityKey` |
| `DisplayName` | Default: `IdentityKey` |
| `MailNickname` | Default: the part of the UPN before `@` |
| `Enabled` | Default: `$true` |
| `GivenName`, `Surname`, `Mail`, `Department`, `JobTitle`, `OfficeLocation`, `CompanyName` | |
| `PasswordProfile` | Hashtable for Microsoft Graph with `password` and `forceChangePasswordNextSignIn` |
| `ForceChangePasswordNextSignIn` | Only without `PasswordProfile`. Default: `$true` |
| `AllowPlainTextPasswordOutput` | `$true` also returns a generated password as plain text. Default: `$false` |

The provider ignores other attributes. Set them with `IdLE.Step.EnsureAttributes` after the account is created.

Without `PasswordProfile`, the provider generates a password. The result of the run contains it, see
[Read the password of a new account](../../use/how-to/read-the-password-of-a-new-account.md).

### EnsureAttributes

The names in the first table, and every property that Microsoft Graph can change for a
[user](https://learn.microsoft.com/graph/api/user-update), for example `EmployeeId`. The value `$null` clears an attribute.

## Data for context resolvers

| Capability | Values |
| --- | --- |
| `IdLE.Identity.Read` | `Enabled`, and in `Attributes`: `GivenName`, `Surname`, `DisplayName`, `UserPrincipalName`, `Mail`, `Department`, `JobTitle`, `OfficeLocation`, `CompanyName`. Empty attributes are missing. |
| `IdLE.Entitlement.List` | `Kind` is `Group` or `AdministrativeUnit`, `Id` is the object ID. Groups also have `Mail`. |

Without `Kind = 'Group'` in the context resolver, the provider also reads administrative units and needs the permission for
it. Paths: [Context resolvers](../../use/workflows/context-resolver.md)

## Options

| Parameter | Default | Description |
| --- | --- | --- |
| `-AllowDelete` | Off | Allows `IdLE.Step.DeleteIdentity`. Without it, planning fails. |

## Errors

| Error | Cause |
| --- | --- |
| HTTP status 401 | The token is missing or expired |
| HTTP status 403 | The token does not have the permission |
| `Identity with ... not found` | The account does not exist |
| `Multiple users found with mail` | Several accounts have this mail address. Use the object ID or the UPN. |
| `is not in a recognized format` | `IdentityKey` is not an object ID, a UPN or a mail address |
| `required provider capabilities are missing`: `IdLE.Identity.Delete` | The provider was created without `-AllowDelete` |

## Example

<CodeBlock language="powershell" title="examples/workflows/templates/entraid-joiner.psd1">{EntraJoiner}</CodeBlock>

<CodeBlock language="powershell" title="examples/workflows/templates/entraid-leaver.psd1">{EntraLeaver}</CodeBlock>
