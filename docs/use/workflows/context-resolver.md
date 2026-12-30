---
title: Context resolvers
sidebar_label: Context Resolvers
doc_type: reference
---

## Summary

A context resolver reads data from a target system during planning and writes it to `Request.Context`. Conditions,
preconditions and templates of all steps can use the data. For the difference between them, see
[Concepts](../../about/concepts.md#workflows).

`ContextResolvers` is a list on the first level of the workflow. IdLE runs the context resolvers in this order, before it
evaluates the conditions.

## Keys

| Key | Type | Required | Description |
| --- | --- | --- | --- |
| `Capability` | String | Yes | `IdLE.Identity.Read` or `IdLE.Entitlement.List` |
| `With` | Hashtable | Yes | See the next table |

Keys of `With`. The values can contain [templates](./templates.md) with `Request.*`.

| Key | Type | Required | Description |
| --- | --- | --- | --- |
| `IdentityKey` | String | Yes | Key of the identity |
| `Provider` | String | No | Provider alias. Required if more than one provider has the capability. |
| `AuthSessionName` | String | No | Name of the auth session. Without this key, the context resolver uses the default session of the broker. |
| `AuthSessionOptions` | Hashtable | No | Options for the broker, only used together with `AuthSessionName`. Without it, planning writes a warning. |
| `Kind` | String | No | Only for `IdLE.Entitlement.List`: return only entitlements of this kind, for example `Group`. For Entra ID, `Group` avoids the permissions for administrative units. |

The provider alias and `AuthSessionName` contain only letters, digits, `-` and `_`. They have at most 64 characters.

## Results

| Capability | `<Data>` in the paths below | Value |
| --- | --- | --- |
| `IdLE.Identity.Read` | `Identity.Profile` | One object with `IdentityKey`, `Enabled` and `Attributes`, for example `Attributes.DisplayName` |
| `IdLE.Entitlement.List` | `Identity.Entitlements` | List of objects with `Kind` and `Id`. The list can be empty. |

- All objects also have `SourceProvider` (provider alias) and `SourceAuthSessionName` (`Default` without a name).
- The [provider reference](../../reference/providers.md) lists the attributes and the format of `Id`.
- If the identity does not exist, the providers for Active Directory and Entra ID return an error, and planning fails. So
  a condition cannot check if the identity exists. The mock provider creates the identity.

## Paths

| Path | Contains the data of |
| --- | --- |
| `Request.Context.Providers.<Alias>.<Session>.<Data>` | One context resolver |
| `Request.Context.Views.<Data>` | All context resolvers |
| `Request.Context.Views.Providers.<Alias>.<Data>` | One provider, all sessions |
| `Request.Context.Views.Sessions.<Session>.<Data>` | One session, all providers |
| `Request.Context.Views.Providers.<Alias>.Sessions.<Session>.<Data>` | One provider and one session |
| `Request.Context.Current.<Data>` | The provider and the session of the step, only in `Precondition` |

- `<Session>` is `AuthSessionName`, or `Default`.
- `Current` uses the values in `With` of the step: `Provider` (or the default alias of the step type) and
  `AuthSessionName` (or `Default`). It is empty if no context resolver used this provider and session.
- If a view contains the entitlements of several context resolvers, the lists are combined.
- If a view contains several profiles, only the last one counts. The order is by alias, then by session.

Example: the display name is in `Request.Context.Views.Identity.Profile.Attributes.DisplayName`, the IDs of all
entitlements are in `Request.Context.Views.Identity.Entitlements.Id`.

## Errors

All errors stop the planning.

| Message | Cause |
| --- | --- |
| `is not in the read-only allow-list` | Another capability than the two in this page |
| `Multiple providers advertise capability` | `Provider` is missing |
| `no provider in the Providers map advertises it` | No provider has the capability |
| `already resolves` | Two context resolvers with the same capability, provider and session. To read several kinds, omit `Kind`. |
| `No AuthSessionBroker configured` | The provider needs an auth session, or `AuthSessionName` is set, but there is no broker |
| `No default auth session` | The broker has no default session, and `AuthSessionName` is missing |
| `failed while resolving capability` | Error of the provider, for example because the identity does not exist |

## Example

The step runs only for enabled accounts that are not members of the group.

```powershell
@{
  Name             = 'Leaver'
  LifecycleEvent   = 'Leaver'

  ContextResolvers = @(
    @{
      Capability = 'IdLE.Identity.Read'
      With       = @{ IdentityKey = '{{Request.IdentityKeys.SamAccountName}}'; Provider = 'Identity' }
    }
    @{
      Capability = 'IdLE.Entitlement.List'
      With       = @{ IdentityKey = '{{Request.IdentityKeys.SamAccountName}}'; Provider = 'Identity'; Kind = 'Group' }
    }
  )

  Steps            = @(
    @{
      Name      = 'Disable account'
      Type      = 'IdLE.Step.DisableIdentity'
      Condition = @{
        All = @(
          @{ Equals = @{ Path = 'Request.Context.Views.Identity.Profile.Enabled'; Value = 'true' } }
          @{
            NotContains = @{
              Path  = 'Request.Context.Views.Identity.Entitlements.Id'
              Value = 'CN=Protected-Accounts,OU=Groups,DC=example,DC=com'
            }
          }
        )
      }
      With      = @{ IdentityKey = '{{Request.IdentityKeys.SamAccountName}}' }
    }
  )
}
```

## See also

- [Find the path of a context resolver value](../how-to/find-the-path-of-a-value.md)
- [Skip a step for protected accounts](../how-to/skip-step-for-protected-accounts.md)
