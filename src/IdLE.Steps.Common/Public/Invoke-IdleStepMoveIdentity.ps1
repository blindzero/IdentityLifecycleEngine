function Invoke-IdleStepMoveIdentity {
    <#
    .SYNOPSIS
    Moves an account to another container, for example an OU.

    .DESCRIPTION
    If the account is already in the container, the step changes nothing.

    .PARAMETER With
    Keys of With in the workflow:
    - IdentityKey: Account, for example a UPN. The supported forms depend on the provider.
    - TargetContainer: The new container, for example an OU. The provider page describes the form.

    .PARAMETER Provider
    Provider handle created by the engine (see docs/extend/steps.md).

    .EXAMPLE
    @{
      Name = 'Move to the OU for leavers'
      Type = 'IdLE.Step.MoveIdentity'
      With = @{
        IdentityKey     = '{{Request.IdentityKeys.UserPrincipalName}}'
        TargetContainer = 'OU=Leavers,DC=example,DC=com'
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

    # Provider contract: MoveIdentity(IdentityKey, TargetContainer) returns an object with the property Changed.
    $result = $Provider.Invoke('MoveIdentity', @($With.IdentityKey, $With.TargetContainer))

    $changed = $null -ne $result -and ($result.PSObject.Properties.Name -contains 'Changed') -and [bool]$result.Changed
    return @{ Changed = $changed }
}
