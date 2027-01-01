function Resolve-IdleADGroup {
    <#
    .SYNOPSIS
    Returns the distinguished name of a group.

    .PARAMETER Adapter
    Adapter of the auth session.

    .PARAMETER GroupId
    Distinguished name, GUID or sAMAccountName.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object] $Adapter,

        [Parameter(Mandatory)]
        [string] $GroupId
    )

    # Get-ADGroup accepts all three forms, but a GUID only with hyphens.
    $guid = [guid]::Empty
    $identity = if ([guid]::TryParse($GroupId, [ref] $guid)) { $guid.ToString() } else { $GroupId }

    $group = $Adapter.Invoke('Get-ADGroup', @{ Identity = $identity }, $true)
    if ($null -eq $group) {
        throw "Group '$GroupId' not found."
    }
    return $group.DistinguishedName
}
