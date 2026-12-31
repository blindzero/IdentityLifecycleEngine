function Get-IdleExchangeOnlineMailboxType {
    <#
    .SYNOPSIS
    Returns the type of a mailbox: User, Shared, Room or Equipment.

    .PARAMETER Mailbox
    Output of Get-Mailbox.

    .OUTPUTS
    System.String. RecipientTypeDetails of the mailbox if it has another type.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object] $Mailbox
    )

    $details = [string]$Mailbox.RecipientTypeDetails
    switch -Regex ($details) {
        '^(Remote)?UserMailbox$|^LinkedMailbox$' { return 'User' }
        '^(Remote)?(Shared|Room|Equipment)Mailbox$' { return $Matches[2] }
        default { return $details }
    }
}
