function Get-IdleEntraIDUser {
    <#
    .SYNOPSIS
    Reads a user.

    .PARAMETER Adapter
    Adapter of the auth session.

    .PARAMETER IdentityKey
    Object ID, UPN or mail address.

    .PARAMETER AllowNotFound
    Returns nothing if the user does not exist. Without it, this is an error.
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

    $select = "id,accountEnabled,$((Get-IdleEntraIDUserAttributeName).Values -join ',')"

    # TryParse accepts all GUID formats, also without hyphens.
    $guid = [guid]::Empty
    if ([guid]::TryParse($IdentityKey, [ref] $guid)) {
        $keyType = 'objectId'
        $user = $Adapter.Invoke('GET', "/users/${guid}?`$select=$select", $null, $true)
    }
    elseif ($IdentityKey.Contains('@')) {
        $keyType = 'UPN/mail'
        $user = Find-IdleEntraIDObject -Adapter $Adapter -Path '/users' -Property 'userPrincipalName' -Value $IdentityKey -Select $select
        if ($null -eq $user) {
            $user = Find-IdleEntraIDObject -Adapter $Adapter -Path '/users' -Property 'mail' -Value $IdentityKey -Select $select
        }
    }
    else {
        throw "Identity key '$IdentityKey' is not in a recognized format (objectId GUID, UPN, or mail)."
    }

    if ($null -eq $user -and -not $AllowNotFound) {
        throw "Identity with $keyType '$IdentityKey' not found."
    }
    return $user
}
