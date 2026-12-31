function Get-IdleExchangeOnlineMailbox {
    <#
    .SYNOPSIS
    Reads a mailbox. Fails if it does not exist.

    .PARAMETER Adapter
    Adapter of the connection.

    .PARAMETER IdentityKey
    UPN, primary SMTP address or GUID.

    .OUTPUTS
    Output of Get-Mailbox.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object] $Adapter,

        [Parameter(Mandatory)]
        [string] $IdentityKey
    )

    $mailbox = $Adapter.Invoke('Get-Mailbox', @{ Identity = $IdentityKey }, $true)
    if ($null -eq $mailbox) {
        throw "Mailbox '$IdentityKey' not found."
    }
    return $mailbox
}
