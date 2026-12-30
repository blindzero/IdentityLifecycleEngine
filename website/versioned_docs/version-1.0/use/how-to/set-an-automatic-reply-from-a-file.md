---
title: Set an automatic reply from an HTML file
sidebar_label: Set an automatic reply from a file
doc_type: how-to
---

## Goal

The text of an automatic reply is in an HTML file and not in the workflow. The host reads the file and gives the text to
IdLE.

## Before you start

- A workflow cannot read a file. The host does this and puts the text into the request.
- You need the [provider for Exchange Online](../../reference/providers/provider-exchangeonline.md) in `$providers`.

:::warning

IdLE does not replace `{{...}}` in a text that comes from the request. The sender would see the placeholder. Use another
form in the file, for example `%ManagerName%`, and replace it in the host.

:::

## Instructions

1. Save the text as `reply.html`:

   ```html
   <p>I have left the company.</p>
   <p>Please contact <strong>%ManagerName%</strong>.</p>
   ```

2. Save the workflow as `leaver.psd1`. It takes the complete text from the request.

   ```powershell title="leaver.psd1"
   @{
     Name           = 'Leaver'
     LifecycleEvent = 'Leaver'

     Steps          = @(
       @{
         Name = 'Set automatic reply'
         Type = 'IdLE.Step.Mailbox.EnsureOutOfOffice'
         With = @{
           IdentityKey = '{{Request.IdentityKeys.UserPrincipalName}}'
           Config      = @{
             Mode            = 'Enabled'
             MessageFormat   = 'Html'
             InternalMessage = '{{Request.Intent.AutomaticReply}}'
           }
         }
       }
     )
   }
   ```

3. Read the file, insert the values and create the request:

   ```powershell
   # HtmlEncode, so that characters such as & or < in the name do not change the HTML
   $managerName = [System.Net.WebUtility]::HtmlEncode('Anna Field')
   $reply = (Get-Content -Path './reply.html' -Raw).Replace('%ManagerName%', $managerName)

   $request = New-IdleRequest -LifecycleEvent 'Leaver' -IdentityKeys @{
     UserPrincipalName = 'max.power@example.com'
   } -Intent @{
     AutomaticReply = $reply
   }
   ```

4. Build the plan:

   ```powershell
   $plan = New-IdlePlan -WorkflowPath './leaver.psd1' -Request $request -Providers $providers
   ```

## Result

The plan contains the complete text:

```powershell
$plan.Steps[0].With.Config.InternalMessage
```

```text
<p>I have left the company.</p>
<p>Please contact <strong>Anna Field</strong>.</p>
```

Check it before you execute the plan with `Invoke-IdlePlan`.

## See also

- [IdLE.Step.Mailbox.EnsureOutOfOffice](../../reference/steps/step-mailbox-ensure-out-of-office.md): all settings
