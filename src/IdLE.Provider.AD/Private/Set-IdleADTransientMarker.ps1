function Set-IdleADTransientMarker {
    <#
    .SYNOPSIS
    Marks an error as transient if no domain controller could be reached.

    .DESCRIPTION
    IdLE retries a step only if the error has this marker.

    .PARAMETER Exception
    The exception of an ActiveDirectory cmdlet.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only the exception object in memory.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Exception] $Exception
    )

    if ($Exception.GetType().FullName -eq 'Microsoft.ActiveDirectory.Management.ADServerDownException' -or
        $Exception -is [System.TimeoutException]) {
        $Exception.Data['Idle.IsTransient'] = $true
    }
}
