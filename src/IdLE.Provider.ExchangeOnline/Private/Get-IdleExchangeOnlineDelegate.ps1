function Get-IdleExchangeOnlineDelegate {
    <#
    .SYNOPSIS
    Reads who has a right on a mailbox.

    .DESCRIPTION
    Returns only direct entries. Not returned:
    - Deny entries: they do not grant access
    - NT AUTHORITY\*, *\SELF: entries of the system and of the owner
    - S-1-* (only FullAccess): accounts that do not exist any more

    .PARAMETER Adapter
    Adapter of the connection.

    .PARAMETER Mailbox
    Output of Get-Mailbox.

    .PARAMETER Right
    FullAccess, SendAs or SendOnBehalf.

    .OUTPUTS
    System.String, in lower case. Exchange Online returns a user as UPN, name or GUID.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object] $Adapter,

        [Parameter(Mandatory)]
        [object] $Mailbox,

        [Parameter(Mandatory)]
        [ValidateSet('FullAccess', 'SendAs', 'SendOnBehalf')]
        [string] $Right
    )

    $parameters = @{ Identity = [string]$Mailbox.PrimarySmtpAddress }

    $users = switch ($Right) {
        'FullAccess' {
            $Adapter.Invoke('Get-MailboxPermission', $parameters) |
                Where-Object { -not $_.Deny -and -not $_.IsInherited -and @($_.AccessRights | ForEach-Object { [string]$_ }) -contains 'FullAccess' } |
                ForEach-Object { [string]$_.User } |
                Where-Object { $_ -notmatch '^NT AUTHORITY\\|\\SELF$|^S-1-' }
        }
        'SendAs' {
            $Adapter.Invoke('Get-RecipientPermission', $parameters) |
                Where-Object { [string]$_.AccessControlType -ne 'Deny' -and -not $_.IsInherited -and ($_.AccessRights -join ',') -match 'SendAs' } |
                ForEach-Object { [string]$_.Trustee } |
                Where-Object { $_ -notmatch '^NT AUTHORITY\\' }
        }
        'SendOnBehalf' {
            foreach ($entry in $Mailbox.GrantSendOnBehalfTo) { [string]$entry }
        }
    }

    foreach ($user in $users) { $user.ToLowerInvariant() }
}
