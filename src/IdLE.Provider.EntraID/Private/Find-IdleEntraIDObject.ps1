function Find-IdleEntraIDObject {
    <#
    .SYNOPSIS
    Finds a user, a group or an administrative unit by the value of a property. Fails if several objects have it.

    .PARAMETER Adapter
    Adapter of the auth session.

    .PARAMETER Path
    Path of the collection, for example '/groups'.

    .PARAMETER Property
    Name of the property in Microsoft Graph.

    .PARAMETER Value
    Value of the property.

    .PARAMETER Select
    Properties to read, separated by commas.

    .OUTPUTS
    The object, or nothing.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object] $Adapter,

        [Parameter(Mandatory)]
        [string] $Path,

        [Parameter(Mandatory)]
        [string] $Property,

        [Parameter(Mandatory)]
        [string] $Value,

        [Parameter()]
        [string] $Select = 'id'
    )

    $filter = "$Property eq '$(ConvertTo-IdleEntraIDFilterValue -Value $Value)'"
    $objects = @($Adapter.GetAll("${Path}?`$filter=$filter&`$select=$Select"))
    if ($objects.Count -gt 1) {
        throw "Multiple $($Path.Split('/')[-1]) found with $Property '$Value'. Use the object ID."
    }
    return $objects
}
