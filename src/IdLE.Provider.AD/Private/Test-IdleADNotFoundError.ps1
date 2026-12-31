function Test-IdleADNotFoundError {
    <#
    .SYNOPSIS
    Tests if an error means that the object does not exist in Active Directory.

    .DESCRIPTION
    Checks the type of the error, also of the inner errors, because PowerShell wraps the errors of script methods.

    The message is not reliable: the ActiveDirectory module also uses words such as "not found" or "does not exist" when
    the server is not reachable.

    .PARAMETER Exception
    The exception to check.

    .OUTPUTS
    System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Exception] $Exception
    )

    for ($current = $Exception; $null -ne $current; $current = $current.InnerException) {
        # Compare by name, because the type exists only if the ActiveDirectory module is loaded.
        if ($current.GetType().FullName -eq 'Microsoft.ActiveDirectory.Management.ADIdentityNotFoundException') {
            return $true
        }
    }
    return $false
}
