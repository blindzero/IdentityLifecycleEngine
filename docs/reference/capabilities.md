---
title: Capabilities
sidebar_label: Capabilities
doc_type: reference
---

## Summary

A capability is the name of something that a provider can do. A step type requires capabilities, and a provider returns its
own from `GetCapabilities()`. IdLE compares them during planning. If one is missing, planning fails.

The page of each step type in the [step reference](./steps.md) lists the capabilities that it requires.

## Capabilities of IdLE

| Capability | The provider can |
| --- | --- |
| `IdLE.Identity.Read` | Read one account |
| `IdLE.Identity.List` | Search accounts |
| `IdLE.Identity.Create` | Create an account |
| `IdLE.Identity.Enable` | Enable an account |
| `IdLE.Identity.Disable` | Disable an account |
| `IdLE.Identity.Move` | Move an account to another container, for example an OU |
| `IdLE.Identity.Delete` | Delete an account |
| `IdLE.Identity.Attribute.Ensure` | Set and clear attributes |
| `IdLE.Identity.RevokeSessions` | Revoke the sign-in sessions of an account |
| `IdLE.Entitlement.List` | Read the entitlements of an account, for example groups |
| `IdLE.Entitlement.Grant` | Add an entitlement |
| `IdLE.Entitlement.Revoke` | Remove an entitlement |
| `IdLE.Entitlement.Prune` | Remove all entitlements of a kind except a list. The provider must also have `List` and `Revoke`. It is separate, because it removes many entitlements at once. |
| `IdLE.Mailbox.Info.Read` | Read the settings of a mailbox, not its messages |
| `IdLE.Mailbox.Type.Ensure` | Convert a mailbox, for example to a shared mailbox |
| `IdLE.Mailbox.OutOfOffice.Ensure` | Set the automatic reply |
| `IdLE.Mailbox.Permissions.Ensure` | Set the permissions of delegates |
| `IdLE.DirectorySync.Status` | Read the state of a synchronization |
| `IdLE.DirectorySync.Trigger` | Start a synchronization |

- Changes are idempotent: if the account or the mailbox already has the state, the provider changes nothing. Exceptions:
  `IdLE.DirectorySync.Trigger` and `IdLE.Identity.RevokeSessions` run every time.
- [Context resolvers](../use/workflows/context-resolver.md) can use only `IdLE.Identity.Read` and `IdLE.Entitlement.List`.
- The list in the code is `src/IdLE.Core/Data/ReservedNamespaces.psd1`. A test compares it with this table.

## Naming rules

| Name | Used for | Example |
| --- | --- | --- |
| `IdLE.<Domain>.<Verb>` | Only the capabilities in the table above. All providers and step types can use them. | `IdLE.Identity.Read` |
| `<Owner>.IdLE.<Domain>.<Verb>` | Your own capabilities | `Contoso.IdLE.Hr.Manager.Read` |

- Each part starts with an upper-case letter and contains only letters and digits. The last part is a verb if possible.
- The name says what is possible, not which provider does it.
- Do not rename a capability. Workflows and modules of other people can depend on it.

## Errors

| Message | Cause |
| --- | --- |
| `required provider capabilities are missing` | No provider in the provider map has the capability |
| `UnknownCapability` | The name starts with `IdLE.`, but it is not in the table |
| `InvalidExtensionNamespace` | The name is not `<Owner>.IdLE.<Domain>.<Verb>`, for example `Contoso.Hr.Read` |

## Example

Show the capabilities of a provider:

```powershell
(New-IdleMockIdentityProvider).GetCapabilities()
```
