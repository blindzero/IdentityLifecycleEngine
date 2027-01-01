function Get-IdleEntraIDGraphResponseProperty {
    <#
    .SYNOPSIS
    Reads a property of a response, or returns $null if it is missing.

    .DESCRIPTION
    Strict mode does not allow reading a missing property directly.

    .PARAMETER InputObject
    Response of Microsoft Graph, or $null.

    .PARAMETER PropertyName
    Name of the property, for example '@odata.nextLink'.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $InputObject,

        [Parameter(Mandatory)]
        [string] $PropertyName
    )

    if ($null -ne $InputObject -and $null -ne $InputObject.PSObject.Properties[$PropertyName]) {
        return $InputObject.PSObject.Properties[$PropertyName].Value
    }
}
