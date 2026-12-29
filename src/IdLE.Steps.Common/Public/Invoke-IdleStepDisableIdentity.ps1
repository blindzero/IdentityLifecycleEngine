function Invoke-IdleStepDisableIdentity {
    <#
    .SYNOPSIS
    Disables an account.

    .DESCRIPTION
    If the account is already disabled, the step changes nothing.

    .PARAMETER With
    Keys of With in the workflow:
    - IdentityKey: Account, for example a UPN. The supported forms depend on the provider.

    .PARAMETER Provider
    Provider handle created by the engine (see docs/extend/steps.md).

    .EXAMPLE
    @{
      Name = 'Disable account'
      Type = 'IdLE.Step.DisableIdentity'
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

    # Provider contract: DisableIdentity(IdentityKey) returns an object with the property Changed.
    $result = $Provider.Invoke('DisableIdentity', @($With.IdentityKey))

    $changed = $null -ne $result -and ($result.PSObject.Properties.Name -contains 'Changed') -and [bool]$result.Changed
    return @{ Changed = $changed }
}
