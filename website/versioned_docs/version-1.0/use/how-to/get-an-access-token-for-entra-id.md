---
title: Get an access token for Entra ID
sidebar_label: Get an access token for Entra ID
doc_type: how-to
---

## Goal

You have an access token for Microsoft Graph in `$token`, and the provider for Entra ID can use it.

## Before you start

- The token needs the permissions for the steps of your workflow, see
  [Requirements](../../reference/providers/provider-entraID.md#requirements). This example uses the permissions for
  attributes and groups.
- An administrator must consent to these permissions once.
- A token is valid for about one hour. Do not write it to a log or a file.

## Instructions

Use option 1 for tests and for runs that you start yourself. Use option 2 if nobody can sign in, for example for a scheduled
task.

### Option 1: Sign in with your account

IdLE gets the permissions of your account. It needs an Entra role, for example *User Administrator*.

:::warning

The token can have more permissions than you request. You sign in to the app *Microsoft Graph Command Line Tools*, and the
token also contains the permissions that you or an administrator consented to for this app before. `(Get-MgContext).Scopes`
shows them after the sign-in.

:::

1. Install the module of Microsoft that signs you in:

   ```powershell
   Install-Module -Name Microsoft.Graph.Authentication -Scope CurrentUser
   ```

2. Sign in. A browser opens.

   ```powershell
   Connect-MgGraph -NoWelcome -Scopes @(
     'User.ReadWrite.All'
     'Group.Read.All'
     'GroupMember.ReadWrite.All'
   )
   ```

3. Read the token:

   ```powershell
   # The module has no command for the token, so take it from the header of a request.
   $response = Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/v1.0/me' -OutputType HttpResponseMessage
   $token = ConvertTo-SecureString -String $response.RequestMessage.Headers.Authorization.Parameter -AsPlainText
   ```

### Option 2: Use an app registration

An app signs in with its own permissions.

1. Create an [app registration](https://learn.microsoft.com/graph/auth-v2-service) with a client secret. Give it the
   *application* permissions `User.ReadWrite.All`, `Group.Read.All` and `GroupMember.ReadWrite.All`.

2. Request the token. Enter the client ID as the user name and the client secret as the password. Replace the tenant with
   the ID or the domain of your tenant.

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

## Result

Read an account of your tenant with the token:

```powershell
$uri = 'https://graph.microsoft.com/v1.0/users/max.power@example.com'
(Invoke-RestMethod -Uri $uri -Authentication Bearer -Token $token).displayName
```

The output is the display name of the account. Now give the token to the broker:

```powershell
# The token is the password of this credential. The user name has no meaning.
$tokenCredential = [pscredential]::new('AccessToken', $token)
$broker = New-IdleAuthSession -DefaultAuthSession $tokenCredential -AuthSessionType 'OAuth'
```

## See also

- [Entra ID](../../reference/providers/provider-entraID.md): permissions and attributes of the provider
- [6. Entra ID](../walkthrough/06-entra-id.md): a complete script that uses the token
