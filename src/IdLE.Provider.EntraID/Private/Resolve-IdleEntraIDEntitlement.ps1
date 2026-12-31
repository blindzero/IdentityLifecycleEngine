function Resolve-IdleEntraIDEntitlement {
    <#
    .SYNOPSIS
    Checks an entitlement of a workflow and returns it with the object ID.

    .PARAMETER Adapter
    Adapter of the auth session.

    .PARAMETER Entitlement
    Entitlement with Kind and Id. Id is the object ID or the display name.

    .PARAMETER TrustObjectId
    Does not check if an object ID exists. For many entitlements, this saves one request for each of them.

    .OUTPUTS
    Entitlement (ConvertTo-IdleEntraIDEntitlement).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object] $Adapter,

        [Parameter(Mandatory)]
        [object] $Entitlement,

        [Parameter()]
        [switch] $TrustObjectId
    )

    $resolved = ConvertTo-IdleEntraIDEntitlement -Value $Entitlement
    $path = Get-IdleEntraIDEntitlementPath -Kind $resolved.Kind

    $guid = [guid]::Empty
    if ([guid]::TryParse($resolved.Id, [ref] $guid)) {
        if (-not $TrustObjectId -and $null -eq $Adapter.Invoke('GET', "$path/${guid}?`$select=id", $null, $true)) {
            throw "$($resolved.Kind) with objectId '$($resolved.Id)' not found."
        }
        $resolved.Id = $guid.ToString()
        return $resolved
    }

    $object = Find-IdleEntraIDObject -Adapter $Adapter -Path $path -Property 'displayName' -Value $resolved.Id
    if ($null -eq $object) {
        throw "$($resolved.Kind) '$($resolved.Id)' not found."
    }
    $resolved.Id = $object.id
    return $resolved
}
