function Get-IdleEntraIDEntitlementPath {
    <#
    .SYNOPSIS
    Returns the path of the groups or administrative units in Microsoft Graph.

    .PARAMETER Kind
    Group or AdministrativeUnit.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Group', 'AdministrativeUnit')]
        [string] $Kind
    )

    if ($Kind -eq 'Group') { return '/groups' }
    return '/directory/administrativeUnits'
}
