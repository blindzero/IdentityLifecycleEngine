function Invoke-IdleStepMailboxOutOfOfficeEnsure {
    <#
    .SYNOPSIS
    Sets or disables the automatic reply of a mailbox.

    .DESCRIPTION
    If the mailbox already has these settings, the step changes nothing.

    Exchange Online replaces the line breaks of a text with spaces. Use `<br>` or `<p>` for a new line.

    The texts can be HTML, but the step cannot read them from a file. The host can read a file and put the text into the request,
    see [Set an automatic reply from an HTML file](../../use/how-to/set-an-automatic-reply-from-a-file.md).

    .PARAMETER With
    Keys of With in the workflow:
    - IdentityKey: Mailbox: UPN, primary SMTP address or GUID.
    - Config: Settings of the automatic reply.
    - Config.Mode: `Enabled`, `Disabled`, or `Scheduled` for a period.
    - Config.Start: Start of the period, for example `2026-02-01T00:00:00Z`. Required for `Scheduled`.
    - Config.End: End of the period. Required for `Scheduled`.
    - Config.InternalMessage: Reply to senders in the organization.
    - Config.ExternalMessage: Reply to other senders.
    - Config.ExternalAudience: Which other senders get a reply: nobody, only contacts of the user, or all.
    - Config.MessageFormat: `Text` or `Html`. Deprecated, has no effect: the texts can always be HTML.

    .PARAMETER Provider
    Provider handle created by the engine (see docs/extend/steps.md).

    .EXAMPLE
    # Reply with the name of the manager
    @{
      Name = 'Set automatic reply'
      Type = 'IdLE.Step.Mailbox.EnsureOutOfOffice'
      With = @{
        IdentityKey = '{{Request.IdentityKeys.UserPrincipalName}}'
        Config      = @{
          Mode             = 'Enabled'
          InternalMessage  = 'I have left the company. Please contact {{Request.Intent.ManagerName}}.'
          ExternalMessage  = 'I have left the company. Please contact {{Request.Intent.ManagerMail}}.'
          ExternalAudience = 'All'
        }
      }
    }

    .EXAMPLE
    # Reply for a period, as HTML
    @{
      Name = 'Schedule automatic reply'
      Type = 'IdLE.Step.Mailbox.EnsureOutOfOffice'
      With = @{
        IdentityKey = '{{Request.IdentityKeys.UserPrincipalName}}'
        Config      = @{
          Mode            = 'Scheduled'
          Start           = '2026-02-01T00:00:00Z'
          End             = '2026-02-15T00:00:00Z'
          InternalMessage = '<p>I am back on <strong>16 February</strong>.</p>'
        }
      }
    }

    .OUTPUTS
    System.Collections.Hashtable (Changed)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable] $With,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Provider
    )

    $config = $With.Config
    if ($config.ContainsKey('MessageFormat')) {
        Write-Warning "DEPRECATED: With.Config.MessageFormat is deprecated in v1.0 and will be removed in v2.0. Remove the key, it has no effect."
    }
    if ($config.Mode -eq 'Scheduled' -and (-not $config.ContainsKey('Start') -or -not $config.ContainsKey('End'))) {
        throw "Mailbox.OutOfOffice.Ensure with Mode 'Scheduled' requires With.Config.Start and With.Config.End."
    }

    # Provider contract: EnsureOutOfOffice(IdentityKey, Config) returns an object with the property Changed.
    $result = $Provider.Invoke('EnsureOutOfOffice', @($With.IdentityKey, $config))

    $changed = $null -ne $result -and ($result.PSObject.Properties.Name -contains 'Changed') -and [bool]$result.Changed
    return @{ Changed = $changed }
}
