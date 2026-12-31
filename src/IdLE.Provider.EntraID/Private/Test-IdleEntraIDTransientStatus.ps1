function Test-IdleEntraIDTransientStatus {
    <#
    .SYNOPSIS
    Tests if a request can succeed when it is repeated.

    .PARAMETER Status
    HTTP status of the response.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [int] $Status
    )

    return $Status -ge 500 -or $Status -in 408, 429
}
