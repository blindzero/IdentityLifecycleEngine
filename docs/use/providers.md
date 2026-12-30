---
title: Providers
sidebar_label: Providers
doc_type: reference
---

## Summary

A provider connects IdLE to one target system. Your host creates the providers and passes them to IdLE in a hashtable,
the provider map. The workflow refers only to the alias of a provider.

The [provider reference](../reference/providers.md) describes all built-in providers.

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

IdLE does not authenticate. Before a step calls the provider, IdLE asks the broker for an auth session. The provider uses it
to sign in to the target system.

A step selects its auth session with these keys in `With`:

| Key | Description |
| --- | --- |
| `AuthSessionName` | Name of the auth session, for example `AD` |
| `AuthSessionOptions` | Hashtable that selects between several auth sessions, for example `@{ Role = 'Tier0' }` |

If the step has no `AuthSessionName`:

- Mailbox steps use the provider alias as the name, for example `ExchangeOnline`.
- All other steps get the default auth session. `AuthSessionOptions` has no effect then, and planning writes a warning.

The step fails if there is no broker, or if the broker has no auth session for it. The same applies to
[context resolvers](./workflows/context-resolver.md). Exception: the mock provider needs a broker only for steps with
`AuthSessionName`.

## Broker

The broker holds the auth sessions. [New-IdleAuthSession](../reference/cmdlets/New-IdleAuthSession.md) creates it with these
parameters:

| Parameter | Description |
| --- | --- |
| `-DefaultAuthSession` | One auth session for all steps that select no other |
| `-SessionMap` | Several auth sessions. The key says which selection the auth session is for. |
| `-AuthSessionType` | Type of all auth sessions. Without it, each value names its own type, see the [example](#example). |

### Types of auth sessions

| Type | Value | Usually for |
| --- | --- | --- |
| `Credential` | `PSCredential` | Active Directory, Entra Connect |
| `OAuth` | Access token | Entra ID, Exchange Online |
| `HostProcess` | None. The provider uses the identity of the host process, for example the account that runs PowerShell. | Active Directory, Exchange Online |
| `PSRemoting` | `PSSession`, `PSCredential`, or an object with the method `InvokeCommand` | Your own providers |

The section "Authentication" on the page of each [provider](../reference/providers.md) describes the exact form of the value,
and if the provider supports `HostProcess`.

### Selection of the auth session

If the step has no `AuthSessionName` and no name from its provider alias, the broker returns `-DefaultAuthSession`.
Otherwise it uses the first case that applies:

1. A key of `-SessionMap` contains the name, and all its other values are equal to the options of the step.
2. A key without a name contains only values that are equal to the options of the step.
3. No key fits: the broker returns `-DefaultAuthSession`. Without a default, the step fails.

If more than one key fits in the same case, the step fails. A key that contains only `AuthSessionName` does not fit if the
step has `AuthSessionOptions`.

## Example

A workflow changes accounts in Active Directory and in Entra ID. In Active Directory, IdLE uses two accounts: a normal one,
and a Tier 0 account for administrators.

The workflow contains these steps:

```powershell
@{
  Name = 'Set department in AD'
  Type = 'IdLE.Step.EnsureAttributes'
  With = @{
    Provider        = 'AD'
    AuthSessionName = 'AD'
    IdentityKey     = '{{Request.IdentityKeys.UserPrincipalName}}'
    Attributes      = @{ Department = '{{Request.Intent.Department}}' }
  }
}
@{
  Name = 'Set department of the administrator account'
  Type = 'IdLE.Step.EnsureAttributes'
  With = @{
    # The same provider, but with the Tier 0 account
    Provider           = 'AD'
    AuthSessionName    = 'AD'
    AuthSessionOptions = @{ Role = 'Tier0' }
    IdentityKey        = '{{Request.IdentityKeys.AdminAccount}}'
    Attributes         = @{ Department = '{{Request.Intent.Department}}' }
  }
}
@{
  Name = 'Set department in Entra ID'
  Type = 'IdLE.Step.EnsureAttributes'
  With = @{
    Provider        = 'Entra'
    AuthSessionName = 'MicrosoftGraph'
    IdentityKey     = '{{Request.IdentityKeys.UserPrincipalName}}'
    Attributes      = @{ Department = '{{Request.Intent.Department}}' }
  }
}
```

The host creates one auth session for each account:

```powershell
$broker = New-IdleAuthSession -SessionMap @{
  # Steps with AuthSessionName = 'AD' and no options
  @{ AuthSessionName = 'AD' } = @{
    AuthSessionType = 'Credential'
    Credential      = $adCredential
  }
  # Steps that also have AuthSessionOptions = @{ Role = 'Tier0' }
  @{ AuthSessionName = 'AD'; Role = 'Tier0' } = @{
    AuthSessionType = 'Credential'
    Credential      = $tier0Credential
  }
  # Steps with AuthSessionName = 'MicrosoftGraph'
  @{ AuthSessionName = 'MicrosoftGraph' } = @{
    AuthSessionType = 'OAuth'
    Credential      = $graphToken
  }
}
```

The provider map contains one provider for each target system. The number of accounts does not matter:

```powershell
$providers = @{
  AD                = New-IdleADIdentityProvider
  Entra             = New-IdleEntraIDIdentityProvider
  AuthSessionBroker = $broker
}
$plan = New-IdlePlan -WorkflowPath './joiner.psd1' -Request $request -Providers $providers
```

| Step | Provider | Auth session |
| --- | --- | --- |
| Set department in AD | `AD` | `$adCredential` |
| Set department of the administrator account | `AD` | `$tier0Credential` |
| Set department in Entra ID | `Entra` | `$graphToken` |

## See also

- [Use the account of the host process](./how-to/use-the-account-of-the-host-process.md)
- [Walkthrough 5: Active Directory](./walkthrough/05-active-directory.md) and
  [Walkthrough 6: Entra ID](./walkthrough/06-entra-id.md): complete scripts with one provider
