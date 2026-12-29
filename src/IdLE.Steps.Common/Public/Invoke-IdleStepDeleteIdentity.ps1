function Invoke-IdleStepDeleteIdentity {
    <#
    .SYNOPSIS
    Deletes an account.

    .DESCRIPTION
    If the account does not exist, the step changes nothing.

    Planning fails if the provider does not allow deletion. For Active Directory and Entra ID, create the provider with
    `-AllowDelete`.

    .PARAMETER With
    Keys of With in the workflow:
    - IdentityKey: Account, for example a UPN. The supported forms depend on the provider.

    .PARAMETER Provider
    Provider handle created by the engine (see docs/extend/steps.md).

    .EXAMPLE
    @{
      Name = 'Delete account'
      Type = 'IdLE.Step.DeleteIdentity'
      With = @{
        IdentityKey = '{{Request.IdentityKeys.UserPrincipalName}}'
      }
    }

    .OUTPUTS
    System.Collections.Hashtable (Changed)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable] $With,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Provider
    )

    # Provider contract: DeleteIdentity(IdentityKey) returns an object with the property Changed.
    $result = $Provider.Invoke('DeleteIdentity', @($With.IdentityKey))

    $changed = $null -ne $result -and ($result.PSObject.Properties.Name -contains 'Changed') -and [bool]$result.Changed
    return @{ Changed = $changed }
}
