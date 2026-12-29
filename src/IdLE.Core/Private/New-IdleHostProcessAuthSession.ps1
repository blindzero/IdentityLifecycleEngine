function New-IdleHostProcessAuthSession {
    <#
    .SYNOPSIS
    Creates the auth session that tells a provider to use the identity of the host process.

    .OUTPUTS
    PSCustomObject (PSTypeName: IdLE.HostProcessAuthSession)
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an object in memory only.')]
    param()

    return [pscustomobject]@{
        PSTypeName      = 'IdLE.HostProcessAuthSession'
        AuthSessionType = 'HostProcess'
    }
}
