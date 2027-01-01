function Get-IdleEntraIDMemberRequest {
    <#
    .SYNOPSIS
    Returns the request that adds a user to a group or an administrative unit, or removes the user.

    .PARAMETER Adapter
    Adapter of the auth session.

    .PARAMETER Action
    Grant or Revoke.

    .PARAMETER Entitlement
    Entitlement with the object ID (Resolve-IdleEntraIDEntitlement).

    .PARAMETER UserId
    Object ID of the user.

    .OUTPUTS
    Hashtable with Method, Path and Body.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [object] $Adapter,

        [Parameter(Mandatory)]
        [ValidateSet('Grant', 'Revoke')]
        [string] $Action,

        [Parameter(Mandatory)]
        [object] $Entitlement,

        [Parameter(Mandatory)]
        [string] $UserId
    )

    $members = "$(Get-IdleEntraIDEntitlementPath -Kind $Entitlement.Kind)/$($Entitlement.Id)/members"
    if ($Action -eq 'Revoke') {
        return @{ Method = 'DELETE'; Path = "$members/$UserId/`$ref"; Body = $null }
    }

    $collection = if ($Entitlement.Kind -eq 'Group') { 'directoryObjects' } else { 'users' }
    return @{ Method = 'POST'; Path = "$members/`$ref"; Body = @{ '@odata.id' = "$($Adapter.BaseUri)/$collection/$UserId" } }
}
