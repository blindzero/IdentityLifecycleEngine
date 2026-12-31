function Get-IdleExchangeOnlineOutOfOffice {
    <#
    .SYNOPSIS
    Reads the automatic reply of a mailbox.

    .PARAMETER Adapter
    Adapter of the connection.

    .PARAMETER Mailbox
    Output of Get-Mailbox.

    .OUTPUTS
    PSCustomObject (PSTypeName: IdLE.MailboxOutOfOffice)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object] $Adapter,

        [Parameter(Mandatory)]
        [object] $Mailbox
    )

    $address = [string]$Mailbox.PrimarySmtpAddress
    $config = $Adapter.Invoke('Get-MailboxAutoReplyConfiguration', @{ Identity = $address })

    return [pscustomobject]@{
        PSTypeName       = 'IdLE.MailboxOutOfOffice'
        IdentityKey      = $address
        Mode             = [string]$config.AutoReplyState
        Start            = $config.StartTime
        End              = $config.EndTime
        InternalMessage  = $config.InternalMessage
        ExternalMessage  = $config.ExternalMessage
        ExternalAudience = $config.ExternalAudience
    }
}
