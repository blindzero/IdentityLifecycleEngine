---
title: Provider Reference - Mock (IdLE.Provider.Mock)
sidebar_label: Mock
---

import CodeBlock from '@theme/CodeBlock';

## Summary

- **Module:** `IdLE.Provider.Mock`
- **What it’s for:** Running workflows **without touching real systems** (dry runs, demos, pipeline tests)
- **Provider kind:** Identity + Entitlement (in-memory)

## When to use

Use the Mock provider when you want to:

- validate **workflow logic**, conditions, and error handling
- validate **template placeholders** (e.g. `{{Request.Intent...}}`) without external dependencies
- build demos or CI checks that should never modify production systems

Non-goals:

- not a replacement for integration testing against real providers
- not meant for performance testing or concurrency simulation

## Getting started

### Requirements

None beyond IdLE itself. The Mock provider stores everything in-memory during the workflow run.

### Install (PowerShell Gallery)

The provider is part of the `IdLE` package.

```powershell
Install-Module IdLE -Scope CurrentUser
Import-Module IdLE
```

## Quickstart

Create the provider and register it under a workflow alias (example):

```powershell
$providers = @{
  Identity = New-IdleMockIdentityProvider
}
```

## Authentication

The Mock provider needs no authentication. A step with `With.AuthSessionName` still needs an
`AuthSessionBroker` and fails without one.

## Supported operations

All changes are only in memory.

| Step type | Notes |
| --- | --- |
| `IdLE.Step.EnsureAttributes` | A missing identity is created. |
| `IdLE.Step.DisableIdentity` | |
| `IdLE.Step.EnsureEntitlement` | Every `Kind` is accepted. The identity must exist. |
| `IdLE.Step.PruneEntitlements`, `IdLE.Step.PruneEntitlementsEnsureKeep` | |

Other step types cannot be planned, for example `IdLE.Step.CreateIdentity`.

## Context Resolvers

This provider supports Context Resolvers for the allowlisted, read-only capabilities below.

### Capability: `IdLE.Identity.Read`

Writes to scoped path: `Request.Context.Providers.<ProviderAlias>.<AuthSessionKey>.Identity.Profile`  
Engine-defined View: `Request.Context.Views.Identity.Profile`  
Type: `PSCustomObject` (`PSTypeName = 'IdLE.Identity'`)

Top-level properties:

| Property | Type | Notes |
| --- | --- | --- |
| `PSTypeName` | `string` | Always `IdLE.Identity`. |
| `IdentityKey` | `string` | The identity key used by the workflow. |
| `Enabled` | `bool` | Stored boolean value (defaults to `$true` when created on demand). |
| `Attributes` | `hashtable` | Free-form key/value bag stored in the mock provider store. |

Mock-specific behavior:
- Missing identities are created **on-demand** on first `GetIdentity` call (planning-time resolvers may therefore “create” a record in the in-memory store).
- `Attributes` is whatever your tests/demos put into the store (commonly `string` values).

> **Attribute access**: Profile attributes are nested under the `Attributes` key. In Conditions, use the full path including `Attributes`, for example: `Request.Context.Views.Identity.Profile.Attributes.DisplayName` (or the scoped `Request.Context.Providers.<ProviderAlias>.<AuthSessionKey>.Identity.Profile.Attributes.DisplayName`), **not** `Request.Context.Views.Identity.Profile.DisplayName`.

### Capability: `IdLE.Entitlement.List`

Writes to scoped path: `Request.Context.Providers.<ProviderAlias>.<AuthSessionKey>.Identity.Entitlements`  
Engine-defined View: `Request.Context.Views.Identity.Entitlements`  
Type: `object[]` (array of `PSCustomObject`, `PSTypeName = 'IdLE.Entitlement'`)

Each element is normalized via `ConvertToEntitlement`:

| Property | Type | Notes |
| --- | --- | --- |
| `PSTypeName` | `string` | Always `IdLE.Entitlement`. |
| `Kind` | `string` | Required; non-empty. Any Kind is accepted (test provider). |
| `Id` | `string` | Required; non-empty. |

Notes:
- The output paths are fixed by the engine and cannot be changed.
- Each entry is automatically annotated with `SourceProvider` and `SourceAuthSessionName` metadata.
- Use the global View (`Request.Context.Views.Identity.Entitlements`) in **Conditions** when you don't need to filter by provider. Use the scoped path when you need results from a specific provider only.
- See [Context Resolvers](../../use/workflows/context-resolver.md) for the full path reference.

## Configuration

This provider has no admin-facing options.

## Troubleshooting

- **Values don’t persist across runs**: the Mock provider is in-memory per execution by design.
- **You need to test real permissions or connectivity**: switch to the real provider (AD/Entra/EXO/DirectorySync) and run in a test environment.
