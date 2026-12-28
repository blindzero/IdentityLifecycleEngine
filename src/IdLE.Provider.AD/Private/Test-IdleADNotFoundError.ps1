function Test-IdleADNotFoundError {
    <#
    .SYNOPSIS
    Tests if an error means that the object does not exist in Active Directory.

    .DESCRIPTION
    Checks the type of the error, also of the inner errors, because PowerShell wraps the errors of script methods.

    The message is not reliable: the ActiveDirectory module also uses words such as "not found" or "does not exist" when
    the server is not reachable. It is used only for errors that were thrown as text, for example by the provider itself.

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

    $current = $Exception
    while ($true) {
        # Compare by name, because the type exists only if the ActiveDirectory module is loaded.
        if ($current.GetType().FullName -eq 'Microsoft.ActiveDirectory.Management.ADIdentityNotFoundException') {
            return $true
        }
        if ($null -eq $current.InnerException) {
            break
        }
        $current = $current.InnerException
    }

    # 'throw "text"' creates exactly this type.
    $isTextError = $current.GetType() -eq [System.Management.Automation.RuntimeException]
    return $isTextError -and $current.Message -match 'not found|cannot be found|does not exist'
}
