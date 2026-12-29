function Test-IdleEntraIDTransientException {
    <#
    .SYNOPSIS
    Checks if the adapter marked an exception, or one of its inner exceptions, as transient.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Exception] $Exception
    )

    # PowerShell wraps an exception of a script method, so the marker is on an inner exception.
    # Test-IdleTransientError in IdLE.Core defines the marker, but it is not available in this module.
    for ($current = $Exception; $null -ne $current; $current = $current.InnerException) {
        if ($current.Data['Idle.IsTransient'] -eq $true) {
            return $true
        }
    }

    return $false
}
