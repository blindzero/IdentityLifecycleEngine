---
title: Walkthrough 6 - Entra ID
sidebar_label: "6. Entra ID"
doc_type: tutorial
---

## Goal

You put everything into one script and connect it to Entra ID. You do not need page 5 for this.

## Before you start

- You need a test tenant with an account and a security group.
- You need an [app registration](https://learn.microsoft.com/graph/auth-v2-service) with a client secret in this tenant.
- The app needs these application permissions for Microsoft Graph, with the consent of an administrator:
  `User.ReadWrite.All`, `Group.Read.All` and `GroupMember.ReadWrite.All`.

## Instructions

### 1. Adapt the workflow

Copy `joiner.psd1` to `joiner-entra.psd1`. In the step `Add sales group`, replace the ID of the group with the object ID of
your test group:

```powershell
Entitlement = @{ Kind = 'Group'; Id = '11111111-2222-3333-4444-555555555555' }
```

### 2. Write the script

The script is the host: it creates the request, the provider and the broker. The broker gives IdLE the access token that the
provider uses.

```powershell title="Start-EntraJoiner.ps1"
param(
  [Parameter(Mandatory)] [string] $UserPrincipalName,
  [Parameter(Mandatory)] [string] $GivenName,
  [Parameter(Mandatory)] [string] $Surname,
  [Parameter(Mandatory)] [string] $Department,
  [Parameter(Mandatory)] [securestring] $AccessToken
)

Import-Module -Name IdLE

$request = New-IdleRequest -LifecycleEvent 'Joiner' -Actor 'Walkthrough' -IdentityKeys @{
  UserPrincipalName = $UserPrincipalName
} -Intent @{
  GivenName  = $GivenName
  Surname    = $Surname
  Department = $Department
}

# The token is the password of this credential. The user name has no meaning.
$tokenCredential = [pscredential]::new('AccessToken', $AccessToken)

# The broker holds the token. The workflow and the request never contain it.
$broker = New-IdleAuthSession -DefaultAuthSession $tokenCredential -AuthSessionType 'OAuth'

$providers = @{
  # The steps look for the alias Identity, as before. Now it is Entra ID.
  Identity          = New-IdleEntraIDIdentityProvider
  # Fixed name. IdLE gets the token from here before it calls the provider.
  AuthSessionBroker = $broker
}

$plan = New-IdlePlan -WorkflowPath './joiner-entra.psd1' -Request $request -Providers $providers

# Out-Host shows the steps, but keeps them out of the result of the script.
$plan.Steps | Select-Object Name, Status | Out-Host

if ((Read-Host 'Execute this plan? (y/n)') -eq 'y') {
  Invoke-IdlePlan -Plan $plan
}
```

Only `$providers` and the group are different. The steps are the same as with the mock provider.

### 3. Get an access token

The app signs in, not you. Enter the client ID as the user name and the client secret as the password. Replace the tenant
with the ID or the domain of your test tenant.

```powershell
$tenant = 'example.onmicrosoft.com'
$app = Get-Credential -Message 'Client ID and client secret'

$response = Invoke-RestMethod -Method Post -Uri "https://login.microsoftonline.com/$tenant/oauth2/v2.0/token" -Body @{
  grant_type    = 'client_credentials'
  client_id     = $app.UserName
  client_secret = $app.GetNetworkCredential().Password
  # All permissions that the app has for Microsoft Graph
  scope         = 'https://graph.microsoft.com/.default'
}
$token = ConvertTo-SecureString -String $response.access_token -AsPlainText
```

The token is valid for about one hour.

### 4. Run it for the test account

Use the user principal name of your test account:

```powershell
$account = @{
  UserPrincipalName = 'max.power@example.com'
  GivenName         = 'Max'
  Surname           = 'Power'
  Department        = 'Sales'
}
$result = ./Start-EntraJoiner.ps1 @account -AccessToken $token
```

The script shows the same plan as on page 3 and waits for your answer.

## Result

```powershell
$result.Steps | Select-Object Name, Status, Changed, Error
```

All steps are `Completed`, and the test account has the display name, the department and the group. If a step is `Failed`,
`Error` contains the reason.

## Next

- [Workflow file](../workflows.md): all keys of a workflow and of a step
- [Providers](../providers.md): several providers and accounts in one workflow
- [Examples](https://github.com/blindzero/IdentityLifecycleEngine/tree/main/examples): complete workflows as a start for
  your own
