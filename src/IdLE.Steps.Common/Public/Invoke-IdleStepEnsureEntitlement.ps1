function Invoke-IdleStepEnsureEntitlement {
    <#
    .SYNOPSIS
    Adds or removes one entitlement of an account, for example a group membership.

    .DESCRIPTION
    If the account already has the right state, the step changes nothing. To remove all entitlements except a list, use
    `IdLE.Step.PruneEntitlements`.

    With Active Directory and Entra ID, the step fails if the group does not exist, also with `Absent`.

    .PARAMETER With
    Keys of With in the workflow:
    - IdentityKey: Account, for example a UPN. The supported forms depend on the provider.
    - Entitlement: The entitlement.
    - Entitlement.Kind: Kind of the entitlement, for example `Group`. The provider page lists the supported kinds.
    - Entitlement.Id: Identifier, for example the distinguished name or the object ID of a group. The provider page lists all forms.
    - Entitlement.DisplayName: Name for readers of the workflow. IdLE does not use it.
    - State: `Present` adds the entitlement, `Absent` removes it.

    .PARAMETER Provider
    Provider handle created by the engine (see docs/extend/steps.md).

    .EXAMPLE
    @{
      Name = 'Add sales group'
      Type = 'IdLE.Step.EnsureEntitlement'
      With = @{
        IdentityKey = '{{Request.IdentityKeys.SamAccountName}}'
        Entitlement = @{ Kind = 'Group'; Id = 'CN=Sales,OU=Groups,DC=contoso,DC=com' }
        State       = 'Present'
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

    function Test-IdleStepEntitlementEquals {
        param([object] $A, [object] $B)

        $kindA = if ($A -is [System.Collections.IDictionary]) { $A['Kind'] } else { $A.Kind }
        $idA = if ($A -is [System.Collections.IDictionary]) { $A['Id'] } else { $A.Id }

        if (-not [string]::Equals([string]$kindA, [string]$B.Kind, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $false
        }

        return [string]::Equals([string]$idA, [string]$B.Id, [System.StringComparison]::OrdinalIgnoreCase)
    }

    $identityKey = [string]$With.IdentityKey
    $entitlement = [pscustomobject]@{
        Kind = [string]$With.Entitlement.Kind
        Id   = [string]$With.Entitlement.Id
    }

    # Provider contract: ListEntitlements(IdentityKey[, Kind]), GrantEntitlement(IdentityKey, Entitlement),
    # RevokeEntitlement(IdentityKey, Entitlement) and optional ResolveEntitlement(Entitlement).
    # Pass Kind to the provider when supported, so it can skip fetching unrelated objects
    # (e.g. avoid AU Graph calls for a Group entitlement check).
    $listArguments = if ($Provider.HasParameter('ListEntitlements', 'Kind')) { @($identityKey, $entitlement.Kind) } else { @($identityKey) }
    $current = @($Provider.Invoke('ListEntitlements', $listArguments))
    $isAssigned = @($current | Where-Object { Test-IdleStepEntitlementEquals -A $_ -B $entitlement }).Count -gt 0

    # The workflow can use another identifier than ListEntitlements returns, for example the name of a group. Without the
    # canonical Id, Absent would report success and leave the assignment.
    if (-not $isAssigned -and $Provider.HasMethod('ResolveEntitlement')) {
        $entitlement = $Provider.Invoke('ResolveEntitlement', @($entitlement))
        $isAssigned = @($current | Where-Object { Test-IdleStepEntitlementEquals -A $_ -B $entitlement }).Count -gt 0
    }

    $method = $null
    if ($With.State -eq 'Present' -and -not $isAssigned) { $method = 'GrantEntitlement' }
    if ($With.State -eq 'Absent' -and $isAssigned) { $method = 'RevokeEntitlement' }

    if ($null -eq $method) {
        return @{ Changed = $false }
    }

    $result = $Provider.Invoke($method, @($identityKey, $entitlement))

    # Providers without a result object are assumed to have changed the assignment.
    $changed = if ($null -ne $result -and ($result.PSObject.Properties.Name -contains 'Changed')) { [bool]$result.Changed } else { $true }
    return @{ Changed = $changed }
}
