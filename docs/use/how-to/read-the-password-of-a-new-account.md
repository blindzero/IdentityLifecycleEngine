---
title: Read the password of a new account
sidebar_label: Read the password of a new account
doc_type: how-to
---

## Goal

The provider generated the password of a new account. You read it from the result of the run and hand it over.

## Before you start

- You need a workflow with the step type `IdLE.Step.CreateIdentity`, here `joiner.psd1`, for Active Directory or Entra ID.
  The step sets no password.
- The result contains the password. Do not write it to a log or a file. IdLE replaces the password with `[REDACTED]` only in
  events.
- On Windows, only the same user on the same computer can decrypt the password. On Linux and macOS, PowerShell does not
  encrypt it, so treat it like plain text.

## Instructions

1. Run the workflow, and find the step that created the account:

   ```powershell
   $plan = New-IdlePlan -WorkflowPath './joiner.psd1' -Request $request -Providers $providers
   $result = Invoke-IdlePlan -Plan $plan
   $step = $result.Steps | Where-Object { $_.Type -eq 'IdLE.Step.CreateIdentity' -and $_.Data }
   ```

   If the account already existed, IdLE did not generate a password, and `$step` is empty.

2. Decrypt the password in the same process that ran the workflow:

   ```powershell
   $password = ConvertTo-SecureString -String $step.Data.GeneratedAccountPasswordProtected
   ```

3. Hand over the password, for example to a password vault. If you need it as plain text:

   ```powershell
   $plainText = ConvertFrom-SecureString -SecureString $password -AsPlainText
   ```

## Result

The user signs in with the password. By default, the user must change it at the first sign-in.
