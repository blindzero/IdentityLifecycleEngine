function Get-IdleADUser {
    <#
    .SYNOPSIS
    Reads a user with all properties.

    .PARAMETER Adapter
    Adapter of the auth session.

    .PARAMETER IdentityKey
    GUID, UPN or sAMAccountName.

    .PARAMETER AllowNotFound
    Returns nothing if the user does not exist. Without it, this is an error.

    .OUTPUTS
    Output of Get-ADUser.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object] $Adapter,

        [Parameter(Mandatory)]
        [string] $IdentityKey,

        [Parameter()]
        [switch] $AllowNotFound
    )

    $keyType = Get-IdleADKeyType -Key $IdentityKey
    $parameters = @{ Properties = '*' }
    switch ($keyType) {
        'GUID' { $parameters['Identity'] = [guid]::Parse($IdentityKey).ToString() }
        'UPN' { $parameters['Filter'] = "UserPrincipalName -eq '$(ConvertTo-IdleADFilterValue -Value $IdentityKey)'" }
        'sAMAccountName' { $parameters['Filter'] = "sAMAccountName -eq '$(ConvertTo-IdleADFilterValue -Value $IdentityKey)'" }
    }

    $user = $Adapter.Invoke('Get-ADUser', $parameters, $true)
    if ($null -eq $user -and -not $AllowNotFound) {
        throw "Identity with $keyType '$IdentityKey' not found."
    }
    return $user
}
