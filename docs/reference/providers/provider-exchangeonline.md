---
title: Provider Reference - Exchange Online (IdLE.Provider.ExchangeOnline)
sidebar_label: Exchange Online
---

import CodeBlock from '@theme/CodeBlock';

import ExoJoinerMailboxBaseline from '@site/../examples/workflows/templates/exo-joiner.psd1';
import ExoLeaverMailboxOffboarding from '@site/../examples/workflows/templates/exo-leaver.psd1';

## Summary

| Item | Value |
| --- | --- |
| **Provider name** | `ExchangeOnlineProvider` |
| **Module** | `IdLE.Provider.ExchangeOnline` |
| **Provider role** | Messaging |
| **Targets** | Exchange Online via `ExchangeOnlineManagement` v3.1.0 or later (PowerShell 7+) |
| **Status** | Built-in |
| **PowerShell** | PowerShell 7+ |

---

## When to use this provider

### Use cases

- Read mailbox details (type, primary SMTP address, identifiers)
- Apply a safe baseline at onboarding (verify mailbox exists, ensure expected type)
- Convert mailbox type (e.g. user → shared for leavers)
- Set Out of Office messages (internal/external) and audience
- Converge delegate permissions (FullAccess, SendAs, SendOnBehalf)

### Out of scope

- Establishing the Exchange Online session (host/runtime responsibility — see [Authentication](#authentication))
- Creating or deleting mailboxes (use Entra ID / AD providers for account lifecycle)
- Managing identity objects or directory attributes (use AD / Entra ID providers)

---

## Getting started

### Requirements

- **Module:** `ExchangeOnlineManagement` v3.1.0 or later installed on the execution host
- **Session:** An Exchange Online session must be established **before** IdLE runs (call `Connect-ExchangeOnline` in your host/runtime)
- **Permissions:** The session identity must have rights for the mailbox operations you intend to run

> **PowerShell 7+ compatibility:** `ExchangeOnlineManagement` supports PowerShell 7+ on Windows, macOS, and Linux via REST-based cmdlets.

### Install (PowerShell Gallery)

The provider is part of the `IdLE` package.

```powershell
Install-Module IdLE -Scope CurrentUser
Import-Module IdLE
```

---

## Quickstart (minimal runnable)

```powershell
# 1) Establish Exchange Online session (host responsibility — outside IdLE)
Connect-ExchangeOnline -UserPrincipalName admin@contoso.com

# 2) Provider instance
$provider = New-IdleExchangeOnlineProvider

# 3) Broker that returns no session object: the provider uses the connection from step 1
$authSessionBroker = [pscustomobject]@{}
$authSessionBroker | Add-Member -MemberType ScriptMethod -Name AcquireAuthSession -Value { param($Name, $Options) $null }

# 4) Provider map (alias used in workflow files)
$providers = @{
  ExchangeOnline    = $provider
  AuthSessionBroker = $authSessionBroker
}

# 5) Plan + execute
$plan   = New-IdlePlan -WorkflowPath './workflow.psd1' -Request $request -Providers $providers
$result = Invoke-IdlePlan -Plan $plan -Providers $providers
```

---

## Authentication

This provider does **not** authenticate by itself. Your host/runtime must establish the Exchange Online session before IdLE runs.
An **AuthSessionBroker** is required, but the provider does not use the session that it returns. It always uses the
connection that the host opened with `Connect-ExchangeOnline`. So the broker can return `$null`, see
[Use the identity of the host process](../../use/providers.md#use-the-identity-of-the-host-process).

Steps do not need `With.AuthSessionName` or `With.AuthSessionOptions`: every step uses the same connection.

### Connect to Exchange Online

| Case | Command |
| --- | --- |
| Interactive, with a browser | `Connect-ExchangeOnline -UserPrincipalName admin@contoso.com` |
| Interactive, without a browser on this computer | `Connect-ExchangeOnline -Device` |
| Unattended, certificate in the certificate store (only on Windows) | `Connect-ExchangeOnline -CertificateThumbprint '<thumbprint>' -AppId '<app-id>' -Organization '<tenant>.onmicrosoft.com'` |
| Unattended, certificate file (all platforms) | `Connect-ExchangeOnline -CertificateFilePath '<file>.pfx' -CertificatePassword $password -AppId '<app-id>' -Organization '<tenant>.onmicrosoft.com'` |
| With a token that the host already has | `Connect-ExchangeOnline -AccessToken '<token>' -UserPrincipalName admin@contoso.com` |

More information: [Connect to Exchange Online PowerShell](https://learn.microsoft.com/powershell/exchange/connect-to-exchange-online-powershell).

### Token requirements

These requirements apply to `-AccessToken`. Request the token for `https://outlook.office365.com/.default`.

For **delegated** flows, the token's `scp` claim must include:
- `https://outlook.office365.com/Exchange.Manage` — full mailbox management (delegated)

For **app-only** flows, the token's `roles` claim must include:
- `Exchange.ManageAsApp` — app-only/service principal access

> **Note:** The `.default` scope requests all delegated permissions pre-consented on the app registration. For app-only flows, ensure the `Exchange.ManageAsApp` app role is granted to your Entra ID application.

:::warning
**Security**
- Do not pass secrets or access tokens in provider options or workflow files.
- Ensure credentials/tokens are not written to logs or events.
- The provider redacts token values from error messages automatically.
:::

---

## Supported step types

| Step Type | Capability Required | Description |
| --- | --- | --- |
| `IdLE.Step.Mailbox.GetInfo` | `IdLE.Mailbox.Info.Read` | Read mailbox details |
| `IdLE.Step.Mailbox.EnsureType` | `IdLE.Mailbox.Type.Ensure` | Convert mailbox type (User/Shared/Room/Equipment) |
| `IdLE.Step.Mailbox.EnsureOutOfOffice` | `IdLE.Mailbox.OutOfOffice.Ensure` | Configure Out of Office (enabled/disabled/scheduled) |
| `IdLE.Step.Mailbox.EnsurePermissions` | `IdLE.Mailbox.Permissions.Ensure` | Converge delegate permissions |

---

## Context Resolvers

This provider does **not** support any of the allowlisted Context Resolver capabilities.

Context Resolvers can only use read-only capabilities like `IdLE.Identity.Read` and `IdLE.Entitlement.List`.
This provider does not advertise these capabilities, so it cannot be used in the workflow `ContextResolvers` section.

## Configuration

### Provider creation

- **Factory cmdlet:** `New-IdleExchangeOnlineProvider`

**Parameters**

- `-Adapter` — Internal use only (dependency injection for unit tests; do not set in production)

### Provider alias usage

```powershell
$providers = @{
  ExchangeOnline    = New-IdleExchangeOnlineProvider
  AuthSessionBroker = $authSessionBroker
}
```

- **Recommended alias:** `ExchangeOnline`
- **Default alias expected by mailbox steps:** `ExchangeOnline`

### Options reference

This provider has no options.

---

## Operational behavior

- **Idempotency:** Yes — all `Ensure*` methods check current state before making changes; unchanged state = `Changed = $false`
- **Consistency model:** Depends on Exchange Online replication (eventual consistency for permission changes)
- **Retry:** The provider marks throttling and server errors of Exchange Online as transient. IdLE then runs the step again,
  by default up to 3 attempts. To change this, use `-ExecutionOptions` of
  [Invoke-IdlePlan](../cmdlets/Invoke-IdlePlan.md).

---

## Examples (canonical templates)

<CodeBlock language="powershell" title="examples/workflows/templates/exo-joiner.psd1">{ExoJoinerMailboxBaseline}</CodeBlock>

<CodeBlock language="powershell" title="examples/workflows/templates/exo-leaver.psd1">{ExoLeaverMailboxOffboarding}</CodeBlock>

### Delegate permissions example

```powershell
@{
    Name = 'Set Shared Mailbox Permissions'
    Type = 'IdLE.Step.Mailbox.EnsurePermissions'
    With = @{
        Provider    = 'ExchangeOnline'
        IdentityKey = 'shared@contoso.com'
        Permissions = @(
            @{ AssignedUser = 'user1@contoso.com';  Right = 'FullAccess'; Ensure = 'Present' }
            @{ AssignedUser = 'user2@contoso.com';  Right = 'SendAs';     Ensure = 'Present' }
            @{ AssignedUser = 'leaver@contoso.com'; Right = 'FullAccess'; Ensure = 'Absent'  }
        )
    }
}
```

Supported rights: `FullAccess`, `SendAs`, `SendOnBehalf`.
Each entry requires `AssignedUser` (UPN/SMTP), `Right`, and `Ensure` (`Present` or `Absent`).

- Exchange Online can return a delegate as a name or GUID. The provider then resolves it with `Get-Recipient`. If this is
  not possible, it writes the event `IdLE.Provider.ExchangeOnline.DelegateNotResolved`: check this delegate by hand.
- *Deny* entries are not counted as granted and are not changed.

### More examples

- `examples/workflows/templates/entraid-exo-leaver.psd1` — cross-provider leaver (Entra ID + Exchange Online)

---

## Troubleshooting

### Common problems

- **`ExchangeOnlineManagement` module not installed**
  → Install it: `Install-Module ExchangeOnlineManagement -MinimumVersion 3.1.0 -Scope CurrentUser`

- **Provider warns "No active Exchange Online session"**
  → `Connect-ExchangeOnline` was not called before creating the provider.
  Run `Connect-ExchangeOnline -UserPrincipalName admin@contoso.com` in your host/runtime first.

- **`Get-EXOMailbox` not found / module not imported**
  → Module is installed but not imported in this session: `Import-Module ExchangeOnlineManagement`

- **`Get-Mailbox` not recognized (session proxy cmdlet missing)**
  → No active Exchange Online session. Call `Connect-ExchangeOnline` before using the provider.

- **`Connect-ExchangeOnline` fails when Microsoft Graph or Az modules are loaded in the same session**
  → These modules can load different versions of the same assemblies. Get a token first and connect with `-AccessToken` (see [Token requirements](#token-requirements)).

- **`Unauthorized` / 401 when using `-AccessToken`**
  → Token is not scoped for Exchange Online. Ensure you requested scopes for `https://outlook.office365.com/.default`, not `https://graph.microsoft.com/.default`.
  Check the claims of the token: `scp` contains `Exchange.Manage` (delegated), or `roles` contains `Exchange.ManageAsApp` (app-only).

- **Access denied when changing mailbox settings**
  → The session identity must have the *Mail Recipients* management role (or Exchange Administrator) for mailbox changes, and *Recipient Management* for permission changes.

- **OOO formatting issues**
  → Use `MessageFormat = 'Html'` and validate HTML in a test mailbox first. The provider normalizes HTML before comparing for idempotency.

- **Permission changes not visible immediately**
  → Exchange Online replication is eventually consistent; allow a few minutes for changes to propagate.

### What to collect for support

- IdLE version, `IdLE.Provider.ExchangeOnline` module version
- `ExchangeOnlineManagement` module version
- Redacted error message (the provider automatically redacts tokens from error output)
- Whether using delegated or app-only auth (without sharing credentials)
