function Invoke-IdleStepMailboxTypeEnsure {
    <#
    .SYNOPSIS
    Converts a mailbox to another type, for example to a shared mailbox.

    .DESCRIPTION
    If the mailbox already has the type, the step changes nothing.

    .PARAMETER With
    Keys of With in the workflow:
    - IdentityKey: Mailbox: UPN, primary SMTP address or GUID.
    - MailboxType: The new type.

    .PARAMETER Provider
    Provider handle created by the engine (see docs/extend/steps.md).

    .EXAMPLE
    @{
      Name = 'Convert to shared mailbox'
      Type = 'IdLE.Step.Mailbox.EnsureType'
      With = @{
        IdentityKey = '{{Request.IdentityKeys.UserPrincipalName}}'
        MailboxType = 'Shared'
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

    # Provider contract: EnsureMailboxType(IdentityKey, MailboxType) returns an object with the property Changed.
    $result = $Provider.Invoke('EnsureMailboxType', @($With.IdentityKey, $With.MailboxType))

    $changed = $null -ne $result -and ($result.PSObject.Properties.Name -contains 'Changed') -and [bool]$result.Changed
    return @{ Changed = $changed }
}
