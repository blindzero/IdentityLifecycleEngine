---
title: Capabilities
description: Reference for IdLE capability identifiers and naming rules.
---

This document defines the **IdLE capability catalog** and the rules for capability IDs.
Capabilities are the contract between **Steps**, **Providers**, and the **Planning Engine**.

For the conceptual model (why capabilities exist, how discovery/merging works, and how validation behaves), see
- [About -> Concepts](../about/concepts.md)
- [Extend -> Extensibility](../extend/extensibility.md)

---

## Naming rules

A capability is a **stable string identifier** describing a feature a provider can perform.

Namespaces (enforced during planning):

- `IdLE.*` capabilities are defined by the IdLE project. Only the capabilities listed in the [catalog](#catalog)
  are valid; any other `IdLE.*` capability is rejected with `UnknownCapability`. Providers (also third-party
  providers) may advertise them, and steps may require them.
- Extensions define their own capabilities as `<Owner>.IdLE.<Domain>.<Verb>`, e.g. `Contoso.IdLE.Hr.Manager.Read`.
  Anything else (e.g. `Contoso.Hr.Read`) is rejected with `InvalidExtensionNamespace`.
- The rules apply to capabilities advertised by providers (`GetCapabilities()`) and to capabilities required
  by step metadata (`RequiredCapabilities`).

Format rules:

- Use **PascalCase** for each segment (e.g., `Identity`, `OutOfOffice`).
- Use **verbs** for the last segment whenever possible (`Read`, `List`, `Create`, `Disable`, `Ensure`).
- No provider names inside a capability ID. Capabilities describe *what* is possible, not *where* it is implemented.
- Dot-separated segments (for example: `IdLE.Identity.Read`)
- No whitespace
- Starts with a letter
- Keep identifiers stable (treat changes as breaking changes)

Examples:

- `IdLE.Identity.Read`
- `IdLE.Identity.Disable`
- `IdLE.Entitlement.List`

---

## Catalog

The catalog below is the complete list of IdLE-defined capabilities. It matches the list in
`src/IdLE.Core/Data/ReservedNamespaces.psd1` (enforced by tests).

### Identity

#### `IdLE.Identity.Read`
Read a single identity record by a stable identifier (e.g., object id, SID, GUID). Used to confirm existence and fetch current state before planning or executing changes.

#### `IdLE.Identity.List`
List/search identities based on a query/filter (e.g., by UPN, employeeId, mail, or custom criteria). Used for lookup/discovery scenarios.

#### `IdLE.Identity.Create`
Create a new identity/account object in the target system.

#### `IdLE.Identity.Enable`
Enable/reactivate an identity/account that exists but is disabled (e.g., unlock, enable user, re-enable sign-in).

#### `IdLE.Identity.Disable`
Disable/suspend an identity/account (soft-deprovision). Should be idempotent (disabling an already disabled identity is a no-op).

#### `IdLE.Identity.Move`
Move/relocate an identity within the same system boundary (e.g., change OU, move to another container, transfer to another org unit).

#### `IdLE.Identity.Delete`
Delete an identity/account (hard deprovision). Typically irreversible; steps should be careful and may require explicit confirmation patterns.

#### `IdLE.Identity.Attribute.Ensure`
Ensure one or more attributes on an identity match desired state (set/clear/replace). Provider decides how to map logical attribute names to system fields.

#### `IdLE.Identity.RevokeSessions`
Revoke active sign-in sessions and refresh tokens of an identity (e.g., force sign-out during offboarding).

### Entitlements

#### `IdLE.Entitlement.List`
List entitlements/assignments for an identity and/or enumerate available entitlements (licenses, groups, roles).

#### `IdLE.Entitlement.Grant`
Grant/assign an entitlement to an identity (e.g., add group membership, assign license/role). Must be idempotent.

#### `IdLE.Entitlement.Revoke`
Revoke/remove an entitlement from an identity. Must be idempotent.

#### `IdLE.Entitlement.Prune`
Explicit opt-in for bulk entitlement convergence ("remove all except"). Providers that advertise this capability support the `IdLE.Step.PruneEntitlements` step, which removes all entitlements of a given kind except an explicit keep-set and/or pattern-matched entitlements. This is a separate capability from `Revoke` because the operation is bulk and destructive by design. Providers must also implement `ListEntitlements` and `RevokeEntitlement` (and optionally `GrantEntitlement`) to support this step.

### Mailbox

#### `IdLE.Mailbox.Info.Read`
Read mailbox metadata (existence, type, primary addresses, key properties) without reading message contents.

#### `IdLE.Mailbox.Type.Ensure`
Ensure mailbox type/config matches desired state (e.g., shared vs user mailbox, litigation hold mode where applicable).

#### `IdLE.Mailbox.OutOfOffice.Ensure`
Ensure out-of-office / automatic replies configuration matches desired state.

#### `IdLE.Mailbox.Permissions.Ensure`
Ensure mailbox delegate permissions (e.g., FullAccess, SendAs, SendOnBehalf) match desired state.

### Directory synchronization

#### `IdLE.DirectorySync.Status`
Read directory synchronization status/health (e.g., scheduler state, last run, errors) for a directory sync provider.

#### `IdLE.DirectorySync.Trigger`
Trigger a directory synchronization run (e.g., delta sync). Provider may expose safeguards/retry behavior.

---

## Relationship to steps

Steps require capabilities, but **capabilities are not step names**.

Examples of step type identifiers (not capabilities):

- `IdLE.Step.EnsureAttributes`
- `IdLE.Step.DisableIdentity`

If you need a mapping between step types and required capabilities, document that mapping next to the
step implementation and/or in the step reference.

---

## Provider declarations

Providers should declare the capabilities they implement. During planning, IdLE validates that all planned steps can be satisfied by the selected provider set (including any host-supplied capabilities).

Recommended provider documentation pattern:

- List supported capabilities in the provider documentation.
- If a capability is only partially supported (e.g., limited attribute set), document constraints explicitly.


---

## Capabilities for context resolvers

[Context resolvers](../use/workflows/context-resolver.md) can use only `IdLE.Identity.Read` and `IdLE.Entitlement.List`.
