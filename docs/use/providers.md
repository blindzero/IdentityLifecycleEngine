---
title: Providers
sidebar_label: Providers
doc_type: reference
---

## Summary

A provider connects IdLE to one target system. Your host creates the providers and passes them to IdLE in a hashtable,
the provider map. The workflow refers only to the alias of a provider. All providers of IdLE are in the
[provider reference](../reference/providers.md).

## Provider map

| Key | Value | Used by |
| --- | --- | --- |
| Provider alias, for example `Identity` | Provider object, for example from `New-IdleADIdentityProvider` | `With.Provider` of steps and context resolvers |
| `AuthSessionBroker` | Object that returns the auth sessions, see [Broker](#broker) | Every step whose provider needs a session |

The alias can be any name. If a step has no `With.Provider`, it uses the default alias of its step type: `Identity`,
`ExchangeOnline` or `DirectorySync`.

| Command | `-Providers` |
| --- | --- |
| `New-IdlePlan` | Required if a step needs a capability. Planning fails if no provider has it. The plan keeps the map. |
| `Invoke-IdlePlan` | Optional. Replaces the complete map of the plan, including the broker. |

## Auth sessions

IdLE does not authenticate. Before a step calls the provider, IdLE asks the broker for an auth session. A step selects it
with `With.AuthSessionName` and `With.AuthSessionOptions`. If the step has no `AuthSessionName`:

- Mailbox steps use the provider alias as the name, for example `ExchangeOnline`.
- All other steps get the default session, and `AuthSessionOptions` has no effect.

| Provider | Auth session | Session type `HostProcess` |
| --- | --- | --- |
| Active Directory | `PSCredential` | Uses the account of the host process |
| Entra ID | Access token for Microsoft Graph: text, or an object with `AccessToken` | Error |
| Exchange Online | Object with an access token and the organization or user, see [Authentication](../reference/providers/provider-exchangeonline.md#authentication) | Uses the connection of `Connect-ExchangeOnline` |
| Entra Connect | `PSCredential` | Error |
| Mock | Not used | No effect |

The broker always decides which identity a provider uses. Without a broker, or if the broker returns `$null`, the steps and
context resolvers of all these providers fail, except for the mock provider without `AuthSessionName`.

## Broker

[New-IdleAuthSession](../reference/cmdlets/New-IdleAuthSession.md) creates a broker. `-AuthSessionType` is the type of its
sessions: `Credential`, `OAuth`, `PSRemoting` or `HostProcess`. `HostProcess` has no value: the provider uses the identity of
the host process, for example the account that runs PowerShell.

It selects the session in this order:

| Case | Session |
| --- | --- |
| IdLE asks for the default session | `-DefaultAuthSession` |
| One key of `-SessionMap` contains the name, and all its other values are equal to the options | The value of this key |
| No key contains the name, and one key contains only options that are equal | The value of this key |
| No key fits | `-DefaultAuthSession` |
| No key fits, and there is no default | Error |
| More than one key fits | Error |

A key with only `AuthSessionName` does not fit if the step has `AuthSessionOptions`.

### Your own broker

A broker is an object with the method `AcquireAuthSession(Name, Options)`.

- `Name` is `With.AuthSessionName`, or an empty text for the default session.
- `Options` contains `With.AuthSessionOptions`. During execution, IdLE adds `CorrelationId` and `Actor`.
- The return value is the session. For the identity of the host process, return `@{ AuthSessionType = 'HostProcess' }`.
  `$null` is an error.

## Example

A workflow uses Active Directory and Entra ID. The steps for administrators select another account with
`AuthSessionOptions = @{ Role = 'Tier0' }`.

```powershell
$broker = New-IdleAuthSession -SessionMap @{
  @{ AuthSessionName = 'AD' }                 = @{ AuthSessionType = 'Credential'; Credential = $adCredential }
  @{ AuthSessionName = 'AD'; Role = 'Tier0' } = @{ AuthSessionType = 'Credential'; Credential = $tier0Credential }
  @{ AuthSessionName = 'MicrosoftGraph' }     = @{ AuthSessionType = 'OAuth'; Credential = $graphToken }
}
```

```powershell
$providers = @{
  AD                = New-IdleADIdentityProvider
  Entra             = New-IdleEntraIDIdentityProvider
  AuthSessionBroker = $broker
}
$plan = New-IdlePlan -WorkflowPath './joiner.psd1' -Request $request -Providers $providers
```

A step in this workflow:

```powershell
@{
  Name = 'Set department'
  Type = 'IdLE.Step.EnsureAttributes'
  With = @{
    Provider        = 'AD'
    AuthSessionName = 'AD'
    IdentityKey     = '{{Request.IdentityKeys.SamAccountName}}'
    Attributes      = @{ Department = '{{Request.Intent.Department}}' }
  }
}
```

How-to: [Use the account of the host process](./how-to/use-the-account-of-the-host-process.md)
