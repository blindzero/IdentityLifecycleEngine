function Invoke-IdleStepRevokeIdentitySessions {
    <#
    .SYNOPSIS
    Revokes all sign-in sessions of an account.

    .DESCRIPTION
    The user must sign in again on every device. The step does not disable the account. For a leaver, disable the account first
    with `IdLE.Step.DisableIdentity`.

    It can take some minutes until all applications reject the old sessions.

    .PARAMETER With
    Keys of With in the workflow:
    - IdentityKey: Account, for example a UPN. The supported forms depend on the provider.

    .PARAMETER Provider
    Provider handle created by the engine (see docs/extend/steps.md).

    .EXAMPLE
    @{
      Name = 'Revoke sessions'
      Type = 'IdLE.Step.RevokeIdentitySessions'
      With = @{
        IdentityKey     = '{{Request.IdentityKeys.UserPrincipalName}}'
        AuthSessionName = 'MicrosoftGraph'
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

    # Provider contract: RevokeSessions(IdentityKey) returns an object with the property Changed.
    $result = $Provider.Invoke('RevokeSessions', @($With.IdentityKey))

    $changed = $null -ne $result -and ($result.PSObject.Properties.Name -contains 'Changed') -and [bool]$result.Changed
    return @{ Changed = $changed }
}
