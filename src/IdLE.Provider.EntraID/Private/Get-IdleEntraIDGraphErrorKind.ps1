function Get-IdleEntraIDGraphErrorKind {
    <#
    .SYNOPSIS
    Returns the kind of an error of the Entra ID provider: NotFound, AlreadyMember, UnknownKeyFormat or Other.

    .DESCRIPTION
    The adapter and the provider store the kind in the exception data (key 'IdLE.EntraID.ErrorKind').
    PowerShell wraps the exceptions of script methods, so this function also searches the inner exceptions.

    The message text is used only for errors that do not come from a Graph request, for example when the provider reports
    that it did not find an identity. It is not reliable for Graph errors, because it contains the request ID.

    .PARAMETER Exception
    The exception to check.

    .OUTPUTS
    System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Exception] $Exception
    )

    $current = $Exception
    while ($true) {
        if ($current.Data.Contains('IdLE.EntraID.ErrorKind')) {
            return [string]$current.Data['IdLE.EntraID.ErrorKind']
        }
        if ($null -eq $current.InnerException) {
            break
        }
        $current = $current.InnerException
    }

    if ($current.Message -match 'not found|does not exist') {
        return 'NotFound'
    }

    return 'Other'
}
