---
title: Read the password of a new account
sidebar_label: Read the password of a new account
doc_type: how-to
---

## Goal

The provider generated the password of a new account. You read it from the result of the run and hand it over.

## Before you start

- You need the provider for [Active Directory](../../reference/providers/provider-ad.md) or
  [Entra ID](../../reference/providers/provider-entraID.md) in `$providers`.
- No option is necessary: the providers generate a password if the workflow sets none, and return it as protected text. The
  attribute `AllowPlainTextPasswordOutput` is only for hosts that need the password as plain text in the result.
- The result contains the password. Do not write it to a log or a file. IdLE replaces the password with `[REDACTED]` only in
  events.
- On Windows, only the same user on the same computer can decrypt the password. On Linux and macOS, PowerShell does not
  encrypt it, so treat it like plain text.

## Instructions

1. Save the workflow as `create-account.psd1`. It creates the account and sets no password.

   ```powershell title="create-account.psd1"
   @{
     Name           = 'Create account'
     LifecycleEvent = 'Joiner'

     Steps          = @(
       @{
         Name = 'Create account'
         Type = 'IdLE.Step.CreateIdentity'
         With = @{
           IdentityKey = '{{Request.IdentityKeys.UserPrincipalName}}'
           Attributes  = @{
             # Only Active Directory needs this attribute. Entra ID ignores it.
             SamAccountName = '{{Request.Intent.SamAccountName}}'
             GivenName      = '{{Request.Intent.GivenName}}'
             Surname        = '{{Request.Intent.Surname}}'
           }
         }
       }
     )
   }
   ```

2. Run the workflow, and find the step that created the account:

   ```powershell
   $request = New-IdleRequest -LifecycleEvent 'Joiner' -IdentityKeys @{
     UserPrincipalName = 'max.power@example.com'
   } -Intent @{
     SamAccountName = 'mpower'
     GivenName      = 'Max'
     Surname        = 'Power'
   }
   $plan = New-IdlePlan -WorkflowPath './create-account.psd1' -Request $request -Providers $providers
   $result = Invoke-IdlePlan -Plan $plan
   $step = $result.Steps | Where-Object { $_.Name -eq 'Create account' -and $_.Data }
   ```

   If the account already existed, IdLE did not generate a password, and `$step` is empty.

3. Decrypt the password in the same process that ran the workflow:

   ```powershell
   $password = ConvertTo-SecureString -String $step.Data.GeneratedAccountPasswordProtected
   ```

4. Hand over the password, for example to a password vault. If you need it as plain text:

   ```powershell
   $plainText = ConvertFrom-SecureString -SecureString $password -AsPlainText
   ```

## Result

The user signs in with the password. By default, the user must change it at the first sign-in.
