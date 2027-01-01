function Resolve-IdleADManager {
    <#
    .SYNOPSIS
    Returns the distinguished name of a manager.

    .PARAMETER Adapter
    Adapter of the auth session.

    .PARAMETER Value
    Distinguished name, GUID, UPN or sAMAccountName from the workflow.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object] $Adapter,

        [Parameter(Mandatory)]
        [object] $Value
    )

    if ($Value -isnot [string]) {
        throw "Manager must be a string (DN, GUID, UPN, or sAMAccountName), but received type: $($Value.GetType().FullName)"
    }
    if ([string]::IsNullOrWhiteSpace($Value)) {
        throw 'Manager cannot be an empty or whitespace-only string.'
    }

    # A distinguished name
    if ($Value.Contains('=') -and $Value.Contains(',')) {
        return $Value
    }

    $user = Get-IdleADUser -Adapter $Adapter -IdentityKey $Value -AllowNotFound
    if ($null -eq $user) {
        throw "Manager: Could not find user with $(Get-IdleADKeyType -Key $Value) '$Value'."
    }
    return $user.DistinguishedName
}
