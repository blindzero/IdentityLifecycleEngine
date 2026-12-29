---
title: Walkthrough 5 - Providers
sidebar_label: "5. Providers"
doc_type: tutorial
---

## Goal

You put everything into one script and connect it to Active Directory.

## Steps

You need a computer with Windows, the module `ActiveDirectory`, and a test domain with an account and a group. Without
them, read this page and continue with [Next](#next).

### 1. Adapt the workflow

In `joiner.psd1`, replace the ID of the group in the step `Add sales group` with the distinguished name of your test group,
for example `CN=Sales,OU=Groups,DC=example,DC=com`.

### 2. Write the script

The script is the host: it creates the request, the provider and the broker. The broker gives IdLE the credential for the
provider. Save the script as `Start-Joiner.ps1`:

```powershell
param(
  [Parameter(Mandatory)] [string] $SamAccountName,
  [Parameter(Mandatory)] [string] $GivenName,
  [Parameter(Mandatory)] [string] $Surname,
  [Parameter(Mandatory)] [string] $Department,
  [Parameter(Mandatory)] [pscredential] $Credential
)

Import-Module -Name IdLE

$request = New-IdleRequest -LifecycleEvent 'Joiner' -Actor $env:USERNAME -IdentityKeys @{
  EmployeeId = $SamAccountName
} -Intent @{
  GivenName  = $GivenName
  Surname    = $Surname
  Department = $Department
}

$providers = @{
  Identity          = New-IdleADIdentityProvider
  AuthSessionBroker = New-IdleAuthSession -DefaultAuthSession $Credential -AuthSessionType 'Credential'
}

$plan = New-IdlePlan -WorkflowPath './joiner.psd1' -Request $request -Providers $providers
$plan.Steps | Select-Object Name, Status | Out-Host

if ((Read-Host 'Execute this plan? (y/n)') -eq 'y') {
  Invoke-IdlePlan -Plan $plan
}
```

Only `$providers` and the group are different. The steps are the same as with the mock provider.

### 3. Run it for the test account

```powershell
$result = ./Start-Joiner.ps1 -SamAccountName 'mpower' -GivenName 'Max' -Surname 'Power' -Department 'Sales' -Credential (Get-Credential)
```

## Result

```powershell
$result.Steps | Select-Object Name, Status, Changed, Error
```

The test account has the display name, the department and the group. If a step has the status `Failed`, `Error` contains the
reason.

## Next

- Start from a complete example: [workflow templates](https://github.com/blindzero/IdentityLifecycleEngine/tree/main/examples)
- Look up what else a workflow can do: [Workflows](../workflows.md)
- Look up other systems and auth sessions: [Providers](../providers.md)
