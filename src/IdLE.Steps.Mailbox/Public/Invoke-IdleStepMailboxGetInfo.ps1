function Invoke-IdleStepMailboxGetInfo {
    <#
    .SYNOPSIS
    Reads a mailbox, so that later steps can use its values.

    .DESCRIPTION
    Use this step for values that can appear or change during the run. An example is the address of a mailbox that is created
    after the account. A context resolver reads only accounts and entitlements, and only during planning.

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
    # A later step uses a value of the mailbox.
    @{
      Name = 'Report address'
      Type = 'IdLE.Step.EmitEvent'
      With = @{
        Message = 'The address of the mailbox is {{State.ReadMailbox.Mailbox.PrimarySmtpAddress}}.'
      }
    }

    .OUTPUTS
    System.Collections.Hashtable (State)
    - State.Mailbox: The mailbox with the properties `PrimarySmtpAddress`, `UserPrincipalName`, `DisplayName`, `Type`, `RecipientType`, `RecipientTypeDetails` and `Guid`.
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
