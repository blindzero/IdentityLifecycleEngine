---
title: Walkthrough 5 - Active Directory
sidebar_label: "5. Active Directory"
doc_type: tutorial
---

## Goal

You put everything into one script and connect it to Active Directory. If you have no test domain, continue with
[6. Entra ID](./06-entra-id.md).

## Before you start

- You need a computer with Windows and the PowerShell module `ActiveDirectory`.
- You need a test domain with an account, a group, and a credential that can change both.

## Instructions

### 1. Adapt the workflow

Copy `joiner.psd1` to `joiner-ad.psd1`. In the step `Add sales group`, replace the ID of the group with the distinguished
name of your test group:

```powershell
Entitlement = @{ Kind = 'Group'; Id = 'CN=Sales,OU=Groups,DC=example,DC=com' }
```

### 2. Write the script

The script is the host: it creates the request, the provider and the broker. The broker gives IdLE the credential that the
provider uses.

```powershell title="Start-AdJoiner.ps1"
param(
  [Parameter(Mandatory)] [string] $UserPrincipalName,
  [Parameter(Mandatory)] [string] $GivenName,
  [Parameter(Mandatory)] [string] $Surname,
  [Parameter(Mandatory)] [string] $Department,
  [Parameter(Mandatory)] [pscredential] $Credential
)

Import-Module -Name IdLE

$request = New-IdleRequest -LifecycleEvent 'Joiner' -Actor $env:USERNAME -IdentityKeys @{
  UserPrincipalName = $UserPrincipalName
} -Intent @{
  GivenName  = $GivenName
  Surname    = $Surname
  Department = $Department
}

# The broker holds the credential. The workflow and the request never contain it.
$broker = New-IdleAuthSession -DefaultAuthSession $Credential -AuthSessionType 'Credential'

$providers = @{
  # The steps look for the alias Identity, as before. Now it is Active Directory.
  Identity          = New-IdleADIdentityProvider
  # Fixed name. IdLE gets the credential from here before it calls the provider.
  AuthSessionBroker = $broker
}

$plan = New-IdlePlan -WorkflowPath './joiner-ad.psd1' -Request $request -Providers $providers

# Out-Host shows the steps, but keeps them out of the result of the script.
$plan.Steps | Select-Object Name, Status | Out-Host

if ((Read-Host 'Execute this plan? (y/n)') -eq 'y') {
  Invoke-IdlePlan -Plan $plan
}
```

Only `$providers` and the group are different. The steps are the same as with the mock provider.

### 3. Run it for the test account

Use the user principal name of your test account:

```powershell
$account = @{
  UserPrincipalName = 'max.power@example.com'
  GivenName         = 'Max'
  Surname           = 'Power'
  Department        = 'Sales'
}
$result = ./Start-AdJoiner.ps1 @account -Credential (Get-Credential)
```

The script shows the same plan as on page 3 and waits for your answer.

## Result

```powershell
$result.Steps | Select-Object Name, Status, Changed, Error
```

All steps are `Completed`, and the test account has the display name, the department and the group. If a step is `Failed`,
`Error` contains the reason.

## Next

- [6. Entra ID](./06-entra-id.md): the same workflow with another provider
