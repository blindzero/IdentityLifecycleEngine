---
title: Install IdLE
sidebar_label: Installation
doc_type: how-to
---

## Goal

The module `IdLE` is installed, and you can use its commands.

## Before you start

- You need PowerShell 7. IdLE does not work with Windows PowerShell 5.1.
- The package contains the engine, all step types and all providers. The providers for Active Directory and Exchange Online
  also need a module of Microsoft, see the [provider reference](../reference/providers.md).

## Steps

1. Install the module from the PowerShell Gallery:

   ```powershell
   Install-Module -Name IdLE -Scope CurrentUser
   ```

2. Import it:

   ```powershell
   Import-Module -Name IdLE
   ```

To update the module later, run `Update-Module -Name IdLE` and start a new session.

If `Install-Module` reports that a command is already available, an older version is installed. Uninstall it first. This
includes the packages of version 0.9 or earlier, such as `IdLE.Core` or `IdLE.Provider.AD`:

```powershell
Get-InstalledModule -Name 'IdLE*' | Uninstall-Module -AllVersions
```

To use the source code instead, clone the repository and import `./src/IdLE/IdLE.psd1`. Do not import both versions in the
same session.

## Result

```powershell
Get-Command -Module IdLE
```

The list contains `New-IdleRequest`, `New-IdlePlan` and `Invoke-IdlePlan`. Continue with the [quick start](./quickstart.md).
