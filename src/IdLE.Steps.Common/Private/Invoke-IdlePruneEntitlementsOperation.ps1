function Invoke-IdlePruneEntitlementsOperation {
    # Shared implementation of IdLE.Step.PruneEntitlements and IdLE.Step.PruneEntitlementsEnsureKeep.
    # -EnsureKeep additionally grants explicit Keep entries that are missing.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Context', Justification = 'Used by the nested Write-IdlePruneEvent function.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'StepName', Justification = 'Used by the nested Write-IdlePruneEvent function.')]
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
        [AllowEmptyString()]
        [string] $StepName,

        [Parameter()]
        [switch] $EnsureKeep
    )

    function Write-IdlePruneEvent {
        param([string] $Type, [string] $Message, [hashtable] $Data, [string] $Level = 'Information')
        $Context.EventSink.WriteEvent($Type, $Message, $StepName, $Data, $Level)
    }

    function Join-IdlePruneFailure {
        param([object[]] $Failure)
        return @($Failure | ForEach-Object { "'$($_.Id)' ($($_.Error))" }) -join '; '
    }

    $identityKey = [string]$With.IdentityKey
    $kind = [string]$With.Kind

    # Checked up front: the per-item revoke path below treats revoke failures as skipped entitlements,
    # which must not hide a provider that cannot revoke at all.
    $requiredMethods = @('ListEntitlements', 'RevokeEntitlement')
    if ($EnsureKeep) { $requiredMethods += 'GrantEntitlement' }
    foreach ($method in $requiredMethods) {
        if (-not $Provider.HasMethod($method)) {
            throw "Provider '$($Provider.Alias)' must implement method '$method' for PruneEntitlements."
        }
    }

    $keepItems = @()
    if ($With.ContainsKey('Keep')) {
        foreach ($item in @($With.Keep)) {
            $keepItems += ConvertTo-IdlePruneEntitlement -Value $item -Kind $kind
        }
    }

    $keepPatterns = if ($With.ContainsKey('KeepPattern')) { @($With.KeepPattern) } else { @() }

    # (No guardrail: empty keep-set is valid - prune everything of the given Kind)

    # Normalize Keep IDs to canonical form via ResolveEntitlement (when available) so that they compare
    # correctly with the canonical IDs returned by ListEntitlements. Each provider handles its own
    # ID-type detection (e.g., GUID/DN/sAMAccountName for AD; objectId/displayName for Entra ID).
    if ($keepItems.Count -gt 0 -and $Provider.HasMethod('ResolveEntitlement')) {
        $keepItems = @($keepItems | ForEach-Object { $Provider.Invoke('ResolveEntitlement', @($_)) })
    }

    # 1. List current entitlements, filter by Kind.
    # Pass Kind when supported so the provider can skip unrelated directory objects
    # (e.g. avoid AU Graph calls for Group-only prunes).
    $listArguments = if ($Provider.HasParameter('ListEntitlements', 'Kind')) { @($identityKey, $kind) } else { @($identityKey) }
    $allCurrent = @($Provider.Invoke('ListEntitlements', $listArguments))

    $current = @(
        $allCurrent | Where-Object { $null -ne $_ -and
            ($_.PSObject.Properties.Name -contains 'Kind') -and
            [string]::Equals([string]$_.Kind, $kind, [System.StringComparison]::OrdinalIgnoreCase)
        }
    )

    # 2. Compute keep-set and remove-set
    $toKeep = @()
    $toRemove = @()

    foreach ($ent in $current) {
        if (Test-IdlePruneEntitlementShouldKeep -Ent $ent -KeepItems $keepItems -KeepPatterns $keepPatterns) {
            $toKeep += $ent
        }
        else {
            $toRemove += $ent
        }
    }

    Write-IdlePruneEvent -Type 'IdLE.Step.PruneEntitlements.Planned' `
        -Message "PruneEntitlements: plan - keep=$(@($toKeep).Count), remove=$(@($toRemove).Count)" `
        -Data @{ Kind = $kind; KeepCount = @($toKeep).Count; PruneCount = @($toRemove).Count }

    $changed = $false
    $skippedItems = @()
    # The step fails for these errors, but only after all other changes.
    $failures = [System.Collections.Generic.List[object]]::new()
    $failureTexts = @()

    # 3. Revoke each entitlement in remove-set
    foreach ($revoke in @(Invoke-IdleEntitlementChange -Action Revoke -Provider $Provider -IdentityKey $identityKey -Entitlement $toRemove)) {
        if (-not $revoke.Error) {
            if ($revoke.Changed) { $changed = $true }
            Write-IdlePruneEvent -Type 'IdLE.Step.PruneEntitlements.EntitlementRevoked' `
                -Message "PruneEntitlements: revoked entitlement '$($revoke.Id)'" `
                -Data @{ Kind = $kind; EntitlementId = $revoke.Id }
        }
        elseif ($revoke.IsTransient) {
            # Not "non-removable": the next attempt can remove it. If it never succeeds, the identity must not keep it unnoticed.
            $failures.Add($revoke)
        }
        else {
            # Non-removable or permission-denied entitlement: skip with warning
            $skippedItems += [pscustomobject]@{ EntitlementId = $revoke.Id; Reason = $revoke.Error }
            Write-IdlePruneEvent -Type 'IdLE.Step.PruneEntitlements.EntitlementSkipped' `
                -Message "PruneEntitlements: skipped non-removable entitlement '$($revoke.Id)': $($revoke.Error)" `
                -Data @{ Kind = $kind; EntitlementId = $revoke.Id; Reason = $revoke.Error } -Level 'Warning'
        }
    }
    if ($failures.Count -gt 0) {
        $failureTexts += "$($failures.Count) entitlement(s) could not be removed from '$identityKey': $(Join-IdlePruneFailure $failures)"
    }

    # 4. EnsureKeep: grant any explicit Keep items that are missing
    if ($EnsureKeep) {
        $currentIds = @($current | ForEach-Object { [string]$_.Id })
        $toEnsure = @($keepItems | Where-Object { $currentIds -notcontains [string]$_.Id })
        $failedGrants = @()

        foreach ($grant in @(Invoke-IdleEntitlementChange -Action Grant -Provider $Provider -IdentityKey $identityKey -Entitlement $toEnsure)) {
            if ($grant.Error) {
                $failedGrants += $grant
                Write-IdlePruneEvent -Type 'IdLE.Step.PruneEntitlements.KeepGrantFailed' `
                    -Message "PruneEntitlements: failed to grant keep entitlement '$($grant.Id)': $($grant.Error)" `
                    -Data @{ Kind = $kind; EntitlementId = $grant.Id; Reason = $grant.Error } -Level 'Error'
            }
            else {
                if ($grant.Changed) { $changed = $true }
                Write-IdlePruneEvent -Type 'IdLE.Step.PruneEntitlements.KeepGranted' `
                    -Message "PruneEntitlements: granted keep entitlement '$($grant.Id)'" `
                    -Data @{ Kind = $kind; EntitlementId = $grant.Id }
            }
        }
        if ($failedGrants.Count -gt 0) {
            $failures.AddRange([object[]]$failedGrants)
            $failureTexts += "$($failedGrants.Count) entitlement(s) of With.Keep could not be added to '$identityKey': $(Join-IdlePruneFailure $failedGrants)"
        }
    }

    if ($failures.Count -gt 0) {
        $exception = [System.InvalidOperationException]::new("PruneEntitlements: $($failureTexts -join ' ')", $failures[0].Exception)
        # The engine repeats the step if at least one error is transient: the next attempt can make this change.
        if (@($failures | Where-Object { $_.IsTransient }).Count -gt 0) {
            $exception.Data['Idle.IsTransient'] = $true
        }
        throw $exception
    }

    return @{
        Changed = $changed
        Data    = @{ Skipped = $skippedItems }
    }
}
