---
title: Active Directory provider
sidebar_label: Active Directory
doc_type: reference
---

import CodeBlock from '@theme/CodeBlock';

import AdJoiner from '@site/../examples/workflows/templates/ad-joiner.psd1';
import AdLeaver from '@site/../examples/workflows/templates/ad-leaver.psd1';

## Summary

`New-IdleADIdentityProvider` creates a provider for user accounts and group memberships in Active Directory. Default alias
in the step types: `Identity`.

## Requirements

- Windows with the PowerShell module `ActiveDirectory` (RSAT)
- Permissions in Active Directory for the changes in the workflow

## Authentication

The auth session is a `PSCredential`. With the session type `HostProcess`, the provider uses the account of the host
process, see [Use the account of the host process](../../use/how-to/use-the-account-of-the-host-process.md).

```powershell
$providers = @{
  Identity          = New-IdleADIdentityProvider
  AuthSessionBroker = New-IdleAuthSession -DefaultAuthSession $credential -AuthSessionType 'Credential'
}
```

## Step types

| Step type | Effect |
| --- | --- |
| `IdLE.Step.CreateIdentity` | Create an account. An existing account is not changed. |
| `IdLE.Step.EnsureAttributes` | Set or clear attributes |
| `IdLE.Step.EnableIdentity`, `IdLE.Step.DisableIdentity` | Enable or disable the account |
| `IdLE.Step.MoveIdentity` | Move the account to another OU |
| `IdLE.Step.DeleteIdentity` | Delete the account. Needs `-AllowDelete`. |
| `IdLE.Step.EnsureEntitlement` | Add or remove one group |
| `IdLE.Step.PruneEntitlements` | Remove all groups except a list |
| `IdLE.Step.PruneEntitlementsEnsureKeep` | The same, and add the missing groups of the list |

- `IdentityKey` is the object GUID, the UPN or the `sAMAccountName`.
- The only entitlement kind is `Group`. A group is identified by its distinguished name, GUID or `sAMAccountName`.
- The provider reads only direct memberships, and never the primary group.

## Attributes

### CreateIdentity

| Attribute | Notes |
| --- | --- |
| `SamAccountName` | Required if `IdentityKey` is a UPN or a GUID. Otherwise the default is `IdentityKey`. |
| `UserPrincipalName` | Default: `IdentityKey` if it is a UPN |
| `Name` | Common name (CN). Default: `DisplayName`, then `GivenName` and `Surname`, then `IdentityKey` |
| `Path` | Distinguished name of the OU |
| `Enabled` | Default: `$true` |
| `GivenName`, `Surname`, `DisplayName`, `Description`, `Department`, `Title`, `EmailAddress` | |
| `Manager` | Distinguished name, UPN or `sAMAccountName` |
| `OtherAttributes` | Hashtable with other attributes. The keys are the LDAP names, for example `extensionAttribute1`. |

Attributes for the password:

| Attribute | Notes |
| --- | --- |
| `AccountPassword` | Text from `ConvertFrom-SecureString`, created by the same Windows user on the same computer |
| `AccountPasswordAsPlainText` | Password as text. It is in the plan object, but not in exports and events. |
| `ResetOnFirstLogin` | The user must change the password at the first sign-in. Default: `$true` |
| `AllowPlainTextPasswordOutput` | `$true` also returns a generated password as plain text. Default: `$false` |

If the account is enabled and has no password, the provider generates one that fulfills the policy of the domain. The
result of the run contains it, see
[Read the password of a new account](../../use/how-to/read-the-password-of-a-new-account.md).

### EnsureAttributes

- **Name:** `GivenName`, `Surname`, `DisplayName`, `Initials`, `SamAccountName`, `UserPrincipalName`
- **Organization:** `Description`, `Department`, `Title`, `Company`, `Division`, `Office`, `EmployeeID`, `EmployeeNumber`,
  `Manager`
- **Contact:** `EmailAddress`, `OfficePhone`, `MobilePhone`, `HomePhone`, `Fax`, `HomePage`
- **Address:** `StreetAddress`, `City`, `State`, `PostalCode`, `POBox`, `Country`
- **Profile:** `HomeDirectory`, `HomeDrive`, `ProfilePath`, `ScriptPath`
- **Other:** `OtherAttributes`, as for `CreateIdentity`

The value `$null` clears an attribute. `Country` is the code with two letters (`c`). The name (`co`) and the number
(`countryCode`) are separate attributes, set them with `OtherAttributes`.

Any other attribute name is an error.

## Data for context resolvers

| Capability | Values |
| --- | --- |
| `IdLE.Identity.Read` | `Enabled`, and in `Attributes`: `GivenName`, `Surname`, `DisplayName`, `Description`, `Department`, `Title`, `EmailAddress`, `UserPrincipalName`, `sAMAccountName`, `DistinguishedName`. Empty attributes are missing. |
| `IdLE.Entitlement.List` | `Kind` is `Group`, `Id` is the distinguished name |

Paths: [Context resolvers](../../use/workflows/context-resolver.md)

## Options

| Parameter | Default | Description |
| --- | --- | --- |
| `-AllowDelete` | Off | Allows `IdLE.Step.DeleteIdentity`. Without it, planning fails. |
| `-PasswordGenerationFallbackMinLength` | 24 | Minimum length of generated passwords |
| `-PasswordGenerationRequireUpper`, `...Lower`, `...Digit`, `...Special` | `$true` | Characters in generated passwords |
| `-PasswordGenerationSpecialCharSet` | `!@#$%&*+-_=?` | Special characters in generated passwords |

A stricter policy of the domain has priority over the options for passwords.

## Errors

| Message | Cause |
| --- | --- |
| `Required component 'ActiveDirectory' is not available` | The module is not installed |
| `Identity with ... not found` | The account does not exist, or the account of the provider cannot read it |
| `SamAccountName is required` | `IdentityKey` is a UPN or a GUID, and the attribute is missing |
| `required provider capabilities are missing`: `IdLE.Identity.Delete` | The provider was created without `-AllowDelete` |

## Example

<CodeBlock language="powershell" title="examples/workflows/templates/ad-joiner.psd1">{AdJoiner}</CodeBlock>

<CodeBlock language="powershell" title="examples/workflows/templates/ad-leaver.psd1">{AdLeaver}</CodeBlock>
