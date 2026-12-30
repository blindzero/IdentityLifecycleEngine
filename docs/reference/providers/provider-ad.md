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
$broker = New-IdleAuthSession -DefaultAuthSession $credential -AuthSessionType 'Credential'

$providers = @{
  Identity          = New-IdleADIdentityProvider
  AuthSessionBroker = $broker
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
- `IdLE.Step.EnsureEntitlement` fails if the group does not exist, also with `State = 'Absent'`.
- `TargetContainer` of `IdLE.Step.MoveIdentity` is the distinguished name of the OU.
- The provider reads only direct memberships, and never the primary group. So the steps never remove the primary group.

:::warning

The provider supports the groups of one domain. In a forest with several domains, it can miss memberships in groups of other
domains. The prune steps then do not remove these groups, and do not report them. Check them by hand.

:::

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

- **Attribute in the workflow:** the only valid name in `Attributes`.
- **LDAP name in Active Directory:** the field that the provider changes. You see this name for example in the attribute
  editor of Active Directory. It is not valid in the workflow.

| Attribute in the workflow | LDAP name in Active Directory | Notes |
| --- | --- | --- |
| `GivenName` | `givenName` | |
| `Surname` | `sn` | |
| `DisplayName` | `displayName` | |
| `Initials` | `initials` | |
| `SamAccountName` | `sAMAccountName` | |
| `UserPrincipalName` | `userPrincipalName` | |
| `Description` | `description` | |
| `Department` | `department` | |
| `Title` | `title` | |
| `Company` | `company` | Name of the company |
| `Division` | `division` | |
| `Office` | `physicalDeliveryOfficeName` | |
| `EmployeeID` | `employeeID` | |
| `EmployeeNumber` | `employeeNumber` | |
| `Manager` | `manager` | Distinguished name, UPN or `sAMAccountName` |
| `EmailAddress` | `mail` | |
| `OfficePhone` | `telephoneNumber` | |
| `MobilePhone` | `mobile` | |
| `HomePhone` | `homePhone` | |
| `Fax` | `facsimileTelephoneNumber` | |
| `HomePage` | `wWWHomePage` | |
| `StreetAddress` | `streetAddress` | |
| `City` | `l` | |
| `State` | `st` | |
| `PostalCode` | `postalCode` | |
| `POBox` | `postOfficeBox` | |
| `Country` | `c` | Two-letter code of the country, for example `DE`. See [Country](#country). |
| `HomeDirectory` | `homeDirectory` | |
| `HomeDrive` | `homeDrive` | |
| `ProfilePath` | `profilePath` | |
| `ScriptPath` | `scriptPath` | |
| `OtherAttributes` | – | Hashtable with other attributes. Only here, the keys are LDAP names. |

The value `$null` clears an attribute. Any other attribute name is an error.

#### Country

Active Directory has three separate fields for the country. The attribute `Country` changes only the first one. To change
the others too, use `OtherAttributes`:

| LDAP name | Content | Example |
| --- | --- | --- |
| `c` | Two-letter code from ISO 3166 | `DE` |
| `co` | Name of the country. Not the company, which is `Company`. | `Germany` |
| `countryCode` | Numeric code from ISO 3166 | `276` |

```powershell
Attributes = @{
  Country         = 'DE'
  OtherAttributes = @{ co = 'Germany'; countryCode = 276 }
}
```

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
