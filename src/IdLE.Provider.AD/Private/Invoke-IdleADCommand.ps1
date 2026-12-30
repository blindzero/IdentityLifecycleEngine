function Invoke-IdleADCommand {
    <#
    .SYNOPSIS
    Runs an ActiveDirectory cmdlet and marks transient errors for the retry logic.

    .DESCRIPTION
    An error of New-ADUser is never marked: the first attempt can have created the account. The next one would find it, and
    a generated password would be lost.

    .PARAMETER CommandName
    Name of the cmdlet.

    .PARAMETER Parameters
    Parameters of the cmdlet, without Credential and ErrorAction.

    .PARAMETER Credential
    Credential of the auth session. Without it, the cmdlet uses the account of the host process.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $CommandName,

        [Parameter(Mandatory)]
        [hashtable] $Parameters,

        [Parameter()]
        [AllowNull()]
        [pscredential] $Credential
    )

    $commonParameters = @{ ErrorAction = 'Stop' }
    if ($null -ne $Credential) {
        $commonParameters['Credential'] = $Credential
    }

    try {
        & $CommandName @Parameters @commonParameters
    }
    catch {
        if ($CommandName -ne 'New-ADUser') {
            Set-IdleADTransientMarker -Exception $_.Exception
        }
        throw
    }
}
