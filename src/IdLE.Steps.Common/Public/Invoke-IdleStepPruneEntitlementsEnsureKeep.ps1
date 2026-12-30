function Invoke-IdleStepPruneEntitlementsEnsureKeep {
    <#
    .SYNOPSIS
    Removes all entitlements of one kind from an account, except a list, and adds missing ones from the list.

    .DESCRIPTION
    After the step, the account has the entitlements in `Keep` and no others of this kind. To remove without adding, use
    `IdLE.Step.PruneEntitlements`. Patterns are not possible, because IdLE cannot add a pattern.

    Without `Keep`, the step removes all entitlements of this kind. If one cannot be removed, the step writes a warning event
    and continues. After a transient error, for example throttling, IdLE repeats the step. If the error does not disappear, the
    step fails.

    If an entitlement in `Keep` cannot be added, the step fails after it has tried all others. The other entitlements are
    already removed then.

    .PARAMETER With
    Keys of With in the workflow:
    - IdentityKey: Account, for example a UPN. The supported forms depend on the provider.
    - Kind: Only entitlements of this kind are removed, for example `Group`. Use one step for each kind.
    - Keep: Entitlements that the account has after the step.
    - Keep.Kind: Can be left out. Another value than `With.Kind` is an error.
    - Keep.Id: Identifier of the entitlement.
    - Keep.DisplayName: Name for readers of the workflow. IdLE does not use it.

    .PARAMETER Context
    Execution context created by the engine.

    .PARAMETER Provider
    Provider handle created by the engine (see docs/extend/steps.md).

    .PARAMETER Step
    Plan step (Name, Type). The step uses the name for events.

    .EXAMPLE
    @{
      Name = 'Keep only the group for leavers'
      Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'
      With = @{
        IdentityKey = '{{Request.IdentityKeys.UserPrincipalName}}'
        Kind        = 'Group'
        Keep        = @(
          @{ Id = 'CN=Leavers,OU=Groups,DC=example,DC=com' }
        )
      }
    }

    .OUTPUTS
    System.Collections.Hashtable (Changed, Data)
    - Data.Skipped: List with `EntitlementId` and `Reason` for each entitlement that could not be removed.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Context,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable] $With,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Provider,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Step
    )

    # Provider contract: see Invoke-IdlePruneEntitlementsOperation.
    return Invoke-IdlePruneEntitlementsOperation -Context $Context -With $With -Provider $Provider -StepName ([string]$Step.Name) -EnsureKeep
}
