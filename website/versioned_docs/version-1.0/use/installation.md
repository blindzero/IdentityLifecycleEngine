---
title: Install IdLE
sidebar_label: Installation
doc_type: how-to
---

## Goal

The module `IdLE` is installed, and you can use its commands.

## Before you start

- You need PowerShell 7. IdLE does not work with Windows PowerShell 5.1.
- The package contains the engine and all built-in step types and providers.
- Some providers also need a PowerShell module for their target system, for example for Active Directory or Exchange Online.
  Install it separately. The section "Requirements" on the page of each [provider](../reference/providers.md) names the module
  and the version. The quick start and the first pages of the walkthrough do not need one.

## Instructions

Install IdLE in one of two ways. Do not import both versions in the same session.

### Option 1: Install from the PowerShell Gallery

Use this way to run IdLE.

1. Install the module:

   ```powershell
   Install-Module -Name IdLE -Scope CurrentUser
   ```

   If the command reports that a command is already available, an older version is installed. Uninstall it first, see below.

2. Import it:

   ```powershell
   Import-Module -Name IdLE
   ```

**Update:** run this command and start a new session.

```powershell
Update-Module -Name IdLE
```

**Uninstall:** this command removes all versions. It also removes the separate packages of version 0.9 or earlier, such as
`IdLE.Core` or `IdLE.Provider.AD`.

```powershell
Get-InstalledModule -Name 'IdLE*' | Uninstall-Module -AllVersions
```

### Option 2: Install from source code

Use this way to test a version that is not released, or to work on IdLE. You need Git.

1. Clone the repository:

   ```powershell
   git clone https://github.com/blindzero/IdentityLifecycleEngine.git
   ```

2. Import the module from the folder `src`. It needs no build. Repeat this in each new session.

   ```powershell
   Import-Module -Name './IdentityLifecycleEngine/src/IdLE/IdLE.psd1'
   ```

**Update:** get the changes and start a new session.

```powershell
git -C ./IdentityLifecycleEngine pull
```

**Uninstall:** delete the folder `IdentityLifecycleEngine`.

## Result

```powershell
Get-Command -Module IdLE | Select-Object Name
```

```text
Name
----
Export-IdlePlan
Invoke-IdlePlan
New-IdleADIdentityProvider
New-IdleAuthSession
New-IdleEntraConnectDirectorySyncProvider
New-IdleEntraIDIdentityProvider
New-IdleExchangeOnlineProvider
New-IdleMockIdentityProvider
New-IdlePlan
New-IdleRequest
Test-IdleWorkflow
```

## See also

- [Quick start](./quickstart.md): run a first workflow
