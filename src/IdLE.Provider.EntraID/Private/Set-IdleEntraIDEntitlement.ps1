function Set-IdleEntraIDEntitlement {
    <#
    .SYNOPSIS
    Implements GrantEntitlement and RevokeEntitlement of the provider.

    .PARAMETER Adapter
    Adapter of the auth session.

    .PARAMETER Action
    Grant or Revoke.

    .PARAMETER IdentityKey
    Object ID, UPN or mail address of the user.

    .PARAMETER Entitlement
    Entitlement from the workflow.

    .OUTPUTS
    PSCustomObject (PSTypeName: IdLE.ProviderResult)
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Internal function. IdLE plans changes before it executes them.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object] $Adapter,

        [Parameter(Mandatory)]
        [ValidateSet('Grant', 'Revoke')]
        [string] $Action,

        [Parameter(Mandatory)]
        [string] $IdentityKey,

        [Parameter(Mandatory)]
        [object] $Entitlement
    )

    $user = Get-IdleEntraIDUser -Adapter $Adapter -IdentityKey $IdentityKey
    $resolved = Resolve-IdleEntraIDEntitlement -Adapter $Adapter -Entitlement $Entitlement
    $request = Get-IdleEntraIDMemberRequest -Adapter $Adapter -Action $Action -Entitlement $resolved -UserId $user.id

    return [pscustomobject]@{
        PSTypeName  = 'IdLE.ProviderResult'
        Operation   = "${Action}Entitlement"
        IdentityKey = $IdentityKey
        Changed     = $Adapter.InvokeChange($request.Method, $request.Path, $request.Body)
        Entitlement = $resolved
    }
}
