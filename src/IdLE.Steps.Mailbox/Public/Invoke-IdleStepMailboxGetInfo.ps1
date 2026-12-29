function Invoke-IdleStepMailboxGetInfo {
    <#
    .SYNOPSIS
    Reads a mailbox, so that later steps can use its values.

    .DESCRIPTION
    The step changes nothing. It fails if the mailbox does not exist.

    .PARAMETER With
    Keys of With in the workflow:
    - IdentityKey: Mailbox: UPN, primary SMTP address or GUID.

    .PARAMETER Provider
    Provider handle created by the engine (see docs/extend/steps.md).

    .EXAMPLE
    @{
      Name = 'ReadMailbox'
      Type = 'IdLE.Step.Mailbox.GetInfo'
      With = @{
        IdentityKey = '{{Request.IdentityKeys.UserPrincipalName}}'
      }
    }

    .OUTPUTS
    System.Collections.Hashtable (State)
    - State.Mailbox: The mailbox. The provider for Exchange Online returns `PrimarySmtpAddress`, `UserPrincipalName`, `DisplayName`, `Type`, `RecipientType`, `RecipientTypeDetails` and `Guid`.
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

    # Provider contract: GetMailbox(IdentityKey) returns the mailbox object.
    $result = $Provider.Invoke('GetMailbox', @($With.IdentityKey))

    # Mailbox data for downstream steps.
    return @{ State = @{ Mailbox = $result } }
}
