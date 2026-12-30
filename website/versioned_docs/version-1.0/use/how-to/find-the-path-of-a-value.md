---
title: Find the path of a context resolver value
sidebar_label: Find the path of a context resolver value
doc_type: how-to
---

## Goal

You know the exact path of a value that a context resolver reads, and you can use it in a condition or a template.

## Before you start

You need a workflow with a context resolver. This guide uses the
[example of the page about context resolvers](../workflows/context-resolver.md#example), saved as `leaver.psd1`. It reads the
profile and the groups of an account.

## Instructions

1. Build a plan. This does not change the target system. `$providers` contains the
   [providers of your host](../providers.md).

   ```powershell
   $request = New-IdleRequest -LifecycleEvent 'Leaver' -IdentityKeys @{ SamAccountName = 'mpower' }
   $plan = New-IdlePlan -WorkflowPath './leaver.psd1' -Request $request -Providers $providers
   ```

2. Show all values of the context resolvers:

   ```powershell
   $plan.Request.Context.Views.Identity | ConvertTo-Json -Depth 5
   ```

3. Write the path from the first to the last key, and start with `Request.Context`:

   | Value in the output | Path |
   | --- | --- |
   | `Profile` → `Attributes` → `DisplayName` | `Request.Context.Views.Identity.Profile.Attributes.DisplayName` |
   | `Entitlements` → list → `Id` | `Request.Context.Views.Identity.Entitlements.Id` |

## Result

Read the value with the path:

```powershell
$plan.Request.Context.Views.Identity.Profile.Attributes.DisplayName
```

```text
Max Power
```

The output is the display name of the account. If it is empty, compare the path with the output of instruction 2.
