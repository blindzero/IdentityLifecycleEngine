function Invoke-IdleStepMailboxPermissionsEnsure {
    <#
    .SYNOPSIS
    Adds or removes permissions of other users on a mailbox.

    .DESCRIPTION
    The step changes only the permissions in the list. All other permissions stay as they are.

    .PARAMETER With
    Keys of With in the workflow:
    - IdentityKey: Mailbox: UPN, primary SMTP address or GUID.
    - Permissions: List of permissions.
    - Permissions.AssignedUser: User who gets or loses the permission: UPN or SMTP address.
    - Permissions.Right: The permission.
    - Permissions.Ensure: `Present` adds the permission, `Absent` removes it.

    .PARAMETER Provider
    Provider handle created by the engine (see docs/extend/steps.md).

    .EXAMPLE
    @{
      Name = 'Set permissions of the shared mailbox'
      Type = 'IdLE.Step.Mailbox.EnsurePermissions'
      With = @{
        IdentityKey = 'shared@contoso.com'
        Permissions = @(
          @{ AssignedUser = '{{Request.Intent.ManagerMail}}'; Right = 'FullAccess'; Ensure = 'Present' }
          @{ AssignedUser = 'leaver@contoso.com'; Right = 'SendAs'; Ensure = 'Absent' }
        )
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

    # Provider contract: EnsureMailboxPermissions(IdentityKey, Permissions) returns an object with the property Changed.
    $result = $Provider.Invoke('EnsureMailboxPermissions', @($With.IdentityKey, $With.Permissions))

    $changed = $null -ne $result -and ($result.PSObject.Properties.Name -contains 'Changed') -and [bool]$result.Changed
    return @{ Changed = $changed }
}
