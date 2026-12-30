Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule
}

Describe 'Invoke-IdleStepPruneEntitlements (built-in step)' {
    BeforeEach {
        $script:Provider = New-IdleMockIdentityProvider
        $script:Context = [pscustomobject]@{
            PSTypeName = 'IdLE.ExecutionContext'
            Plan       = $null
            Providers  = @{ Identity = $script:Provider }
            EventSink  = (New-IdleTestEventSink)
        }

        # Seed the identity with some entitlements
        $null = $script:Provider.EnsureAttribute('user1', 'Seed', 'Value')
        $null = $script:Provider.GrantEntitlement('user1', @{ Kind = 'Group'; Id = 'CN=G-All,DC=contoso,DC=com' })
        $null = $script:Provider.GrantEntitlement('user1', @{ Kind = 'Group'; Id = 'CN=G-HR,DC=contoso,DC=com' })
        $null = $script:Provider.GrantEntitlement('user1', @{ Kind = 'Group'; Id = 'CN=LEAVER-RETAIN,DC=contoso,DC=com' })
        $null = $script:Provider.GrantEntitlement('user1', @{ Kind = 'Group'; Id = 'CN=LEAVER-EXTRA,DC=contoso,DC=com' })

        $script:StepTemplate = [pscustomobject]@{
            Name = 'Prune group memberships'
            Type = 'IdLE.Step.PruneEntitlements'
            With = @{
                IdentityKey = 'user1'
                Provider    = 'Identity'
                Kind        = 'Group'
                Keep        = @(
                    @{ Kind = 'Group'; Id = 'CN=LEAVER-RETAIN,DC=contoso,DC=com' }
                )
            }
        }
    }

    Context 'Behavior: Keep only' {
        It 'removes entitlements not in the keep set' {
            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $result.Status | Should -Be 'Completed'
            $result.Changed | Should -BeTrue

            $remaining = $script:Provider.ListEntitlements('user1')
            @($remaining).Count | Should -Be 1
            $remaining[0].Id | Should -Be 'CN=LEAVER-RETAIN,DC=contoso,DC=com'
        }

        It 'keeps explicitly kept entitlement regardless of case' {
            $step = $script:StepTemplate
            $step.With.Keep = @(
                @{ Kind = 'Group'; Id = 'cn=leaver-retain,dc=contoso,dc=com' }
            )

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'

            $remaining = $script:Provider.ListEntitlements('user1')
            @($remaining).Count | Should -Be 1
        }

        It 'is idempotent when all non-keep entitlements are already absent' {
            # Remove non-keep entitlements manually first
            $null = $script:Provider.RevokeEntitlement('user1', @{ Kind = 'Group'; Id = 'CN=G-All,DC=contoso,DC=com' })
            $null = $script:Provider.RevokeEntitlement('user1', @{ Kind = 'Group'; Id = 'CN=G-HR,DC=contoso,DC=com' })
            $null = $script:Provider.RevokeEntitlement('user1', @{ Kind = 'Group'; Id = 'CN=LEAVER-EXTRA,DC=contoso,DC=com' })

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $result.Status | Should -Be 'Completed'
            $result.Changed | Should -BeFalse
        }
    }

    Context 'Behavior: No keep-set (prune all)' {
        It 'removes all entitlements when neither Keep nor KeepPattern is provided' {
            $step = [pscustomobject]@{
                Name = 'Prune all groups'
                Type = 'IdLE.Step.PruneEntitlements'
                With = @{ IdentityKey = 'user1'; Provider = 'Identity'; Kind = 'Group' }
            }

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status  | Should -Be 'Completed'
            $result.Changed | Should -BeTrue

            $remaining = $script:Provider.ListEntitlements('user1')
            @($remaining | Where-Object { $_.Kind -eq 'Group' }).Count | Should -Be 0
        }

        It 'removes all entitlements when Keep is an empty array and KeepPattern is absent' {
            $step = [pscustomobject]@{
                Name = 'Prune all groups (empty keep)'
                Type = 'IdLE.Step.PruneEntitlements'
                With = @{ IdentityKey = 'user1'; Provider = 'Identity'; Kind = 'Group'; Keep = @() }
            }

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status  | Should -Be 'Completed'
            $result.Changed | Should -BeTrue

            $remaining = $script:Provider.ListEntitlements('user1')
            @($remaining | Where-Object { $_.Kind -eq 'Group' }).Count | Should -Be 0
        }
    }

    Context 'Behavior: Keep + KeepPattern union' {
        It 'keeps entitlements matching wildcard KeepPattern' {
            $step = $script:StepTemplate
            $step.With.KeepPattern = @('CN=LEAVER-*,DC=contoso,DC=com')

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
            $result.Changed | Should -BeTrue

            $remaining = $script:Provider.ListEntitlements('user1')
            # Keep: explicit LEAVER-RETAIN + pattern LEAVER-* (LEAVER-RETAIN + LEAVER-EXTRA)
            @($remaining).Count | Should -Be 2
            $remainingIds = $remaining | Select-Object -ExpandProperty Id
            $remainingIds | Should -Contain 'CN=LEAVER-RETAIN,DC=contoso,DC=com'
            $remainingIds | Should -Contain 'CN=LEAVER-EXTRA,DC=contoso,DC=com'
        }

        It 'unions Keep and KeepPattern (keep-set is the union)' {
            $step = $script:StepTemplate
            # Keep CN=G-All explicitly, KeepPattern matches LEAVER-*
            $step.With.Keep = @(
                @{ Kind = 'Group'; Id = 'CN=G-All,DC=contoso,DC=com' }
            )
            $step.With.KeepPattern = @('CN=LEAVER-*,DC=contoso,DC=com')

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
            $result.Changed | Should -BeTrue

            $remaining = $script:Provider.ListEntitlements('user1')
            $remainingIds = $remaining | Select-Object -ExpandProperty Id
            # G-All (explicit) + LEAVER-RETAIN + LEAVER-EXTRA (pattern)
            @($remaining).Count | Should -Be 3
            $remainingIds | Should -Contain 'CN=G-All,DC=contoso,DC=com'
            $remainingIds | Should -Contain 'CN=LEAVER-RETAIN,DC=contoso,DC=com'
            $remainingIds | Should -Contain 'CN=LEAVER-EXTRA,DC=contoso,DC=com'
        }

        It 'only keeps entitlements matching KeepPattern when Keep is absent' {
            $step = [pscustomobject]@{
                Name = 'Prune with pattern only'
                Type = 'IdLE.Step.PruneEntitlements'
                With = @{
                    IdentityKey = 'user1'
                    Provider    = 'Identity'
                    Kind        = 'Group'
                    KeepPattern = @('CN=G-All,*')
                }
            }

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'

            $remaining = $script:Provider.ListEntitlements('user1')
            @($remaining).Count | Should -Be 1
            $remaining[0].Id | Should -Be 'CN=G-All,DC=contoso,DC=com'
        }
    }

    Context 'Behavior: EnsureKeep (IdLE.Step.PruneEntitlementsEnsureKeep)' {
        It 'grants missing explicit Keep entitlements' {
            $step = $script:StepTemplate
            # Add a Keep item that does NOT exist in current entitlements
            $step.With.Keep = @(
                @{ Kind = 'Group'; Id = 'CN=LEAVER-RETAIN,DC=contoso,DC=com' }
                @{ Kind = 'Group'; Id = 'CN=LEAVER-NEW,DC=contoso,DC=com' }
            )
            $step.Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
            $result.Changed | Should -BeTrue

            $remaining = $script:Provider.ListEntitlements('user1')
            $remainingIds = $remaining | Select-Object -ExpandProperty Id
            $remainingIds | Should -Contain 'CN=LEAVER-RETAIN,DC=contoso,DC=com'
            $remainingIds | Should -Contain 'CN=LEAVER-NEW,DC=contoso,DC=com'
        }

        It 'does not re-grant already present Keep entitlements' {
            $step = $script:StepTemplate
            $step.Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'

            # Replace GrantEntitlement with a counter to verify it is never called
            # (CN=LEAVER-RETAIN is already present in the seeded entitlements)
            $script:grantCount = 0
            $script:Provider | Add-Member -MemberType ScriptMethod -Name GrantEntitlement -Value {
                param($IdentityKey, $Entitlement)
                $script:grantCount++
                return [pscustomobject]@{ Changed = $true }
            } -Force

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
            $script:grantCount | Should -Be 0 -Because 'CN=LEAVER-RETAIN is already present; GrantEntitlement must not be called'

            $remaining = $script:Provider.ListEntitlements('user1')
            $remainingIds = $remaining | Select-Object -ExpandProperty Id
            $remainingIds | Should -Contain 'CN=LEAVER-RETAIN,DC=contoso,DC=com'
        }

    }

    Context 'Behavior: Non-removable entitlement handling' {
        It 'skips non-removable entitlements and continues without failing' {
            # Mark CN=G-All as protected (non-removable, like AD primary group)
            $script:Provider.ProtectedEntitlementIds = @('CN=G-All,DC=contoso,DC=com')

            $script:Context.EventSink = New-IdleTestEventSink

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $result.Status | Should -Be 'Completed'
            $result.Data.Skipped | Should -Not -BeNullOrEmpty
            $result.Data.Skipped[0].EntitlementId | Should -Be 'CN=G-All,DC=contoso,DC=com'

            # Non-protected entitlements should still be removed
            $remaining = $script:Provider.ListEntitlements('user1')
            $remainingIds = $remaining | Select-Object -ExpandProperty Id
            $remainingIds | Should -Contain 'CN=G-All,DC=contoso,DC=com'
            $remainingIds | Should -Contain 'CN=LEAVER-RETAIN,DC=contoso,DC=com'
            $remainingIds | Should -Not -Contain 'CN=G-HR,DC=contoso,DC=com'
        }

        It 'includes the skip reason from the provider error message' {
            $script:Provider.ProtectedEntitlementIds = @('CN=G-All,DC=contoso,DC=com')

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $result.Data.Skipped | Should -Not -BeNullOrEmpty
            $result.Data.Skipped[0].Reason | Should -Not -BeNullOrEmpty
        }
    }

    # Before, every error counted as "not removable": the step was completed, and the account kept the entitlement.
    Context 'Behavior: transient error during removal (regression)' {
        BeforeEach {
            # The first BusyCalls calls for G-HR fail with a transient error.
            $script:Provider | Add-Member -NotePropertyName BusyCalls -NotePropertyValue 0
            $script:Provider | Add-Member -MemberType ScriptMethod -Name RevokeEntitlementOriginal -Value $script:Provider.PSObject.Methods['RevokeEntitlement'].Script
            $script:Provider | Add-Member -MemberType ScriptMethod -Name RevokeEntitlement -Force -Value {
                param($IdentityKey, $Entitlement)
                if ($Entitlement.Id -like 'CN=G-HR,*' -and $this.BusyCalls-- -gt 0) {
                    $exception = [System.Exception]::new('Too many requests')
                    $exception.Data['Idle.IsTransient'] = $true
                    throw $exception
                }
                $this.RevokeEntitlementOriginal($IdentityKey, $Entitlement)
            }
            $script:AddBulkMethod = {
                $script:Provider | Add-Member -MemberType ScriptMethod -Name BulkRevokeEntitlements -Value {
                    param($IdentityKey, $Entitlements)
                    foreach ($entitlement in $Entitlements) {
                        $failed = $entitlement.Id -like 'CN=G-HR,*' -and $this.BusyCalls-- -gt 0
                        if (-not $failed) { $null = $this.RevokeEntitlementOriginal($IdentityKey, $entitlement) }
                        [pscustomobject]@{ Changed = -not $failed; Error = $(if ($failed) { 'Too many requests' }); IsTransient = $failed; Entitlement = $entitlement }
                    }
                }
            }
            $script:WorkflowPath = New-IdleTestWorkflowFile -BasePath $TestDrive -FileName 'prune.psd1' -Content @'
@{
    Name           = 'Leaver'
    LifecycleEvent = 'Leaver'
    Steps          = @(
        @{ Name = 'Prune'; Type = 'IdLE.Step.PruneEntitlements'; With = @{ IdentityKey = 'user1'; Kind = 'Group'; Keep = @(@{ Id = 'CN=LEAVER-RETAIN,DC=contoso,DC=com' }) } }
    )
}
'@
            $script:Execute = {
                $plan = New-IdlePlan -WorkflowPath $script:WorkflowPath -Request (New-IdleTestRequest -LifecycleEvent 'Leaver') -Providers @{ Identity = $script:Provider }
                Invoke-IdlePlan -Plan $plan -ExecutionOptions @{ RetryProfiles = @{ Fast = @{ MaxAttempts = 3; InitialDelayMilliseconds = 0 } }; DefaultRetryProfile = 'Fast' }
            }
        }

        It 'removes the entitlement with the next attempt (bulk method: <Bulk>)' -ForEach @(@{ Bulk = $false }, @{ Bulk = $true }) {
            if ($Bulk) { & $script:AddBulkMethod }
            $script:Provider.BusyCalls = 1

            $result = & $script:Execute

            $result.Status | Should -Be 'Completed'
            $result.Steps[0].Attempts | Should -Be 2
            $result.Steps[0].Data.Skipped | Should -BeNullOrEmpty
            @($script:Provider.ListEntitlements('user1')).Id | Should -Be @('CN=LEAVER-RETAIN,DC=contoso,DC=com')
        }

        It 'fails if the error does not disappear, and removes all others (bulk method: <Bulk>)' -ForEach @(@{ Bulk = $false }, @{ Bulk = $true }) {
            if ($Bulk) { & $script:AddBulkMethod }
            $script:Provider.BusyCalls = 100

            $result = & $script:Execute

            $result.Status | Should -Be 'Failed'
            $result.Steps[0].Attempts | Should -Be 3
            $result.Steps[0].Error | Should -BeLike "*1 entitlement(s) could not be removed from 'user1': 'CN=G-HR,DC=contoso,DC=com' (*Too many requests*"
            @($script:Provider.ListEntitlements('user1')).Id | Should -Be @('CN=G-HR,DC=contoso,DC=com', 'CN=LEAVER-RETAIN,DC=contoso,DC=com')
            @($result.Events | Where-Object Type -EQ 'IdLE.Step.PruneEntitlements.EntitlementSkipped').Count | Should -Be 0
        }

        It 'adds the entitlements of Keep before it fails (IdLE.Step.PruneEntitlementsEnsureKeep)' {
            $script:Provider.BusyCalls = 100
            $script:StepTemplate.Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'
            $script:StepTemplate.With.Keep = @(@{ Id = 'CN=NEW-RETAIN,DC=contoso,DC=com' })

            { Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate } | Should -Throw "*could not be removed from 'user1'*"

            @($script:Provider.ListEntitlements('user1')).Id | Should -Be @('CN=G-HR,DC=contoso,DC=com', 'CN=NEW-RETAIN,DC=contoso,DC=com')
        }
    }

    Context 'Behavior: Kind filtering' {
        It 'only prunes entitlements matching the specified Kind' {
            # Grant an entitlement of a different kind
            $null = $script:Provider.GrantEntitlement('user1', @{ Kind = 'Role'; Id = 'admin-role' })

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $result.Status | Should -Be 'Completed'

            # The Role entitlement must survive (different kind)
            $remaining = $script:Provider.ListEntitlements('user1')
            $roleEntitlements = $remaining | Where-Object { $_.Kind -eq 'Role' }
            @($roleEntitlements).Count | Should -Be 1
            $roleEntitlements[0].Id | Should -Be 'admin-role'
        }
    }

    Context 'Validation' {
        It 'throws when Keep item is missing an Id' {
            $step = [pscustomobject]@{
                Name = 'bad'
                Type = 'IdLE.Step.PruneEntitlements'
                With = @{
                    IdentityKey = 'user1'
                    Kind        = 'Group'
                    Provider    = 'Identity'
                    Keep        = @(@{ Kind = 'Group' })
                }
            }

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            { Invoke-IdleTestStepHandler -Context $script:Context -Step $step } | Should -Throw
        }

        It 'throws when KeepPattern contains a ScriptBlock' {
            $step = [pscustomobject]@{
                Name = 'bad'
                Type = 'IdLE.Step.PruneEntitlements'
                With = @{
                    IdentityKey = 'user1'
                    Kind        = 'Group'
                    Provider    = 'Identity'
                    KeepPattern = @({ 'CN=*' })
                }
            }

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            { Invoke-IdleTestStepHandler -Context $script:Context -Step $step } | Should -Throw
        }
    }

    Context 'Behavior: step normalizes Keep IDs via provider.ResolveEntitlement when available' {
        It 'normalizes Keep item IDs before comparison so non-canonical IDs are matched correctly' {
            # Build a provider that: returns canonical IDs from ListEntitlements,
            # normalizes 'short-name' Keep IDs → canonical 'CN=...' form via ResolveEntitlement,
            # and tracks which IDs were passed to RevokeEntitlement.
            $revokedIds = @()
            $mockProvider = [pscustomobject]@{
                PSTypeName   = 'MockNormProvider'
                RevokedIds   = $revokedIds
            }

            $mockProvider | Add-Member -MemberType ScriptMethod -Name ListEntitlements -Value {
                param($IdentityKey)
                return @(
                    [pscustomobject]@{ Kind = 'Group'; Id = 'CN=G-All,OU=Groups,DC=contoso,DC=com' },
                    [pscustomobject]@{ Kind = 'Group'; Id = 'CN=G-Keep,OU=Groups,DC=contoso,DC=com' },
                    [pscustomobject]@{ Kind = 'Group'; Id = 'CN=G-Remove,OU=Groups,DC=contoso,DC=com' }
                )
            } -Force

            $mockProvider | Add-Member -MemberType ScriptMethod -Name ResolveEntitlement -Value {
                param($Entitlement, $AuthSession)
                # Map short sAMAccountName-style IDs to canonical DNs
                $idMap = @{
                    'G-Keep' = 'CN=G-Keep,OU=Groups,DC=contoso,DC=com'
                    'G-All'  = 'CN=G-All,OU=Groups,DC=contoso,DC=com'
                }
                $rawId = if ($Entitlement -is [hashtable]) { $Entitlement['Id'] } else { $Entitlement.Id }
                $canonicalId = if ($idMap.ContainsKey($rawId)) { $idMap[$rawId] } else { $rawId }
                $kind = if ($Entitlement -is [hashtable]) { $Entitlement['Kind'] } else { $Entitlement.Kind }
                return [pscustomobject]@{ Kind = $kind; Id = $canonicalId }
            } -Force

            $mockProvider | Add-Member -MemberType ScriptMethod -Name RevokeEntitlement -Value {
                param($IdentityKey, $Entitlement)
                $id = if ($Entitlement -is [hashtable]) { $Entitlement['Id'] } else { $Entitlement.Id }
                $this.RevokedIds += $id
                return [pscustomobject]@{ Changed = $true }
            } -Force

            $script:Context.Providers['Identity'] = $mockProvider

            $step = [pscustomobject]@{
                Name = 'Prune via ResolveEntitlement'
                Type = 'IdLE.Step.PruneEntitlements'
                With = @{
                    IdentityKey = 'user1'
                    Kind        = 'Group'
                    Provider    = 'Identity'
                    Keep        = @(
                        @{ Kind = 'Group'; Id = 'G-Keep' },   # short/non-canonical ID
                        @{ Id = 'G-All' }                     # short/non-canonical ID, Kind from With.Kind
                    )
                }
            }

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status  | Should -Be 'Completed'
            $result.Changed | Should -BeTrue
            # G-Remove should have been revoked (not in keep set), G-Keep and G-All preserved
            $mockProvider.RevokedIds | Should -Contain 'CN=G-Remove,OU=Groups,DC=contoso,DC=com'
            $mockProvider.RevokedIds | Should -Not -Contain 'CN=G-Keep,OU=Groups,DC=contoso,DC=com'
            $mockProvider.RevokedIds | Should -Not -Contain 'CN=G-All,OU=Groups,DC=contoso,DC=com'
        }

        It 'passes only the Keep entitlement (with the scope Kind) to ResolveEntitlement' {
            $mockProvider = [pscustomobject]@{ PSTypeName = 'MockResolveProvider'; ResolveCalls = @() }
            $mockProvider | Add-Member -MemberType ScriptMethod -Name ListEntitlements -Value {
                param($IdentityKey)
                return @()
            } -Force
            $mockProvider | Add-Member -MemberType ScriptMethod -Name ResolveEntitlement -Value {
                param($Entitlement, $AuthSession)
                $this.ResolveCalls += $Entitlement
                return $Entitlement
            } -Force
            $mockProvider | Add-Member -MemberType ScriptMethod -Name RevokeEntitlement -Value {
                param($IdentityKey, $Entitlement)
                return [pscustomobject]@{ Changed = $true }
            } -Force
            $script:Context.Providers['Identity'] = $mockProvider

            $step = [pscustomobject]@{
                Name = 'Prune'
                Type = 'IdLE.Step.PruneEntitlements'
                With = @{ IdentityKey = 'user1'; Kind = 'Group'; Keep = @(@{ Id = 'G-Keep' }) }
            }

            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
            @($mockProvider.ResolveCalls).Count | Should -Be 1
            $mockProvider.ResolveCalls[0].Kind | Should -Be 'Group'
            $mockProvider.ResolveCalls[0].Id | Should -Be 'G-Keep'
        }
    }

    Context 'Behavior: Keep entry Kind' {
        It 'applies With.Kind to Keep entries without Kind' {
            $step = $script:StepTemplate
            $step.With.Keep = @(@{ Id = 'CN=LEAVER-RETAIN,DC=contoso,DC=com' })

            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
            $remaining = @($script:Provider.ListEntitlements('user1'))
            $remaining.Count | Should -Be 1
            $remaining[0].Id | Should -Be 'CN=LEAVER-RETAIN,DC=contoso,DC=com'
        }

        It 'accepts a Keep entry that repeats With.Kind in a different casing' {
            $step = $script:StepTemplate
            $step.With.Keep = @(@{ Kind = 'group'; Id = 'CN=LEAVER-RETAIN,DC=contoso,DC=com' })

            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
            @($script:Provider.ListEntitlements('user1')).Count | Should -Be 1
        }

        It 'fails without changes when a Keep entry has a different Kind (<Type>)' -ForEach @(
            @{ Type = 'IdLE.Step.PruneEntitlements' }
            @{ Type = 'IdLE.Step.PruneEntitlementsEnsureKeep' }
        ) {
            # Regression: the entry was matched by Id only and EnsureKeep granted it with the foreign Kind.
            $step = [pscustomobject]@{
                Name = 'Prune with mixed Keep'
                Type = $Type
                With = @{
                    IdentityKey = 'user1'
                    Provider    = 'Identity'
                    Kind        = 'Group'
                    Keep        = @(@{ Kind = 'Role'; Id = 'admin-role' })
                }
            }

            { Invoke-IdleTestStepHandler -Context $script:Context -Step $step } |
                Should -Throw -ExpectedMessage "*Keep entry 'admin-role' has Kind 'Role', but the step prunes Kind 'Group'*"

            $remaining = @($script:Provider.ListEntitlements('user1'))
            $remaining.Count | Should -Be 4
            @($remaining | Where-Object { $_.Kind -eq 'Role' }).Count | Should -Be 0
        }

        It 'grants a missing Keep entry without Kind using With.Kind (EnsureKeep)' {
            $step = [pscustomobject]@{
                Name = 'Prune and ensure'
                Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'
                With = @{
                    IdentityKey = 'user1'
                    Provider    = 'Identity'
                    Kind        = 'Group'
                    Keep        = @(@{ Id = 'CN=NEW-RETAIN,DC=contoso,DC=com' })
                }
            }

            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
            $remaining = @($script:Provider.ListEntitlements('user1'))
            $remaining.Count | Should -Be 1
            $remaining[0].Kind | Should -Be 'Group'
            $remaining[0].Id | Should -Be 'CN=NEW-RETAIN,DC=contoso,DC=com'
        }
    }

    Context 'Behavior: step uses BulkRevokeEntitlements when provider exposes it' {
        It 'delegates remove-set to BulkRevokeEntitlements and surfaces per-item errors as Skipped' {
            $mockProvider = [pscustomobject]@{
                PSTypeName   = 'MockBulkProvider'
                BulkCalled   = $false
                BulkInputIds = [System.Collections.Generic.List[string]]::new()
            }

            $mockProvider | Add-Member -MemberType ScriptMethod -Name ListEntitlements -Value {
                param($IdentityKey)
                return @(
                    [pscustomobject]@{ Kind = 'Group'; Id = 'CN=G-Keep,DC=contoso,DC=com' },
                    [pscustomobject]@{ Kind = 'Group'; Id = 'CN=G-Remove1,DC=contoso,DC=com' },
                    [pscustomobject]@{ Kind = 'Group'; Id = 'CN=G-Protected,DC=contoso,DC=com' }
                )
            } -Force

            $mockProvider | Add-Member -MemberType ScriptMethod -Name RevokeEntitlement -Value {
                param($IdentityKey, $Entitlement) # fallback; not called when BulkRevokeEntitlements is present
            } -Force

            $mockProvider | Add-Member -MemberType ScriptMethod -Name BulkRevokeEntitlements -Value {
                param($IdentityKey, $Entitlements)
                $this.BulkCalled = $true
                $results = @()
                foreach ($ent in $Entitlements) {
                    $id = if ($ent -is [hashtable]) { $ent['Id'] } else { $ent.Id }
                    $this.BulkInputIds.Add($id)
                    if ($id -match 'Protected') {
                        $results += [pscustomobject]@{ Changed = $false; Error = 'Cannot remove primary group'; Entitlement = $ent }
                    } else {
                        $results += [pscustomobject]@{ Changed = $true; Error = $null; Entitlement = $ent }
                    }
                }
                return $results
            } -Force

            $script:Context.Providers['Identity'] = $mockProvider

            $step = [pscustomobject]@{
                Name = 'Bulk prune test'
                Type = 'IdLE.Step.PruneEntitlements'
                With = @{
                    IdentityKey = 'user1'
                    Kind        = 'Group'
                    Provider    = 'Identity'
                    Keep        = @( @{ Kind = 'Group'; Id = 'CN=G-Keep,DC=contoso,DC=com' } )
                }
            }

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlements'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status              | Should -Be 'Completed'
            $result.Changed             | Should -BeTrue
            $mockProvider.BulkCalled    | Should -BeTrue
            # G-Remove1 bulk-revoked, G-Protected returned as error → Skipped
            $mockProvider.BulkInputIds  | Should -Contain 'CN=G-Remove1,DC=contoso,DC=com'
            $mockProvider.BulkInputIds  | Should -Contain 'CN=G-Protected,DC=contoso,DC=com'
            $result.Data.Skipped             | Should -Not -BeNullOrEmpty
            $result.Data.Skipped[0].EntitlementId | Should -Match 'Protected'
        }
    }
}

Describe 'Invoke-IdleStepPruneEntitlementsEnsureKeep (built-in step)' {
    BeforeEach {
        $script:Provider = New-IdleMockIdentityProvider
        $script:Context = [pscustomobject]@{
            PSTypeName = 'IdLE.ExecutionContext'
            Plan       = $null
            Providers  = @{ Identity = $script:Provider }
            EventSink  = (New-IdleTestEventSink)
        }

        # Seed the identity with some entitlements
        $null = $script:Provider.EnsureAttribute('user1', 'Seed', 'Value')
        $null = $script:Provider.GrantEntitlement('user1', @{ Kind = 'Group'; Id = 'CN=G-All,DC=contoso,DC=com' })
        $null = $script:Provider.GrantEntitlement('user1', @{ Kind = 'Group'; Id = 'CN=G-HR,DC=contoso,DC=com' })
        $null = $script:Provider.GrantEntitlement('user1', @{ Kind = 'Group'; Id = 'CN=LEAVER-RETAIN,DC=contoso,DC=com' })
        $null = $script:Provider.GrantEntitlement('user1', @{ Kind = 'Group'; Id = 'CN=LEAVER-EXTRA,DC=contoso,DC=com' })

        $script:Handler = 'IdLE.Steps.Common\Invoke-IdleStepPruneEntitlementsEnsureKeep'
        $script:StepTemplate = [pscustomobject]@{
            Name = 'Prune and ensure keep (leaver)'
            Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'
            With = @{
                IdentityKey = 'user1'
                Provider    = 'Identity'
                Kind        = 'Group'
                Keep        = @(
                    @{ Kind = 'Group'; Id = 'CN=LEAVER-RETAIN,DC=contoso,DC=com' }
                )
            }
        }
    }

    Context 'Step registration' {
        It 'is registered in the step registry' {
            $catalog = IdLE.Steps.Common\Get-IdleStepMetadataCatalog
            $catalog.ContainsKey('IdLE.Step.PruneEntitlementsEnsureKeep') | Should -BeTrue
        }

        It 'requires IdLE.Entitlement.Grant capability' {
            $catalog = IdLE.Steps.Common\Get-IdleStepMetadataCatalog
            $catalog['IdLE.Step.PruneEntitlementsEnsureKeep'].RequiredCapabilities | Should -Contain 'IdLE.Entitlement.Grant'
        }

        It 'PruneEntitlements does NOT require IdLE.Entitlement.Grant capability' {
            $catalog = IdLE.Steps.Common\Get-IdleStepMetadataCatalog
            $catalog['IdLE.Step.PruneEntitlements'].RequiredCapabilities | Should -Not -Contain 'IdLE.Entitlement.Grant'
        }
    }

    Context 'Behavior: Keep only (prune + ensure)' {
        It 'removes non-kept entitlements and reports Changed' {
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $result.Status | Should -Be 'Completed'
            $result.Changed | Should -BeTrue

            $remaining = $script:Provider.ListEntitlements('user1')
            @($remaining).Count | Should -Be 1
            $remaining[0].Id | Should -Be 'CN=LEAVER-RETAIN,DC=contoso,DC=com'
        }

        It 'grants an explicit Keep item that is not yet present' {
            $step = $script:StepTemplate
            $step.With.Keep = @(
                @{ Kind = 'Group'; Id = 'CN=LEAVER-RETAIN,DC=contoso,DC=com' }
                @{ Kind = 'Group'; Id = 'CN=LEAVER-NEW,DC=contoso,DC=com' }
            )

            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status  | Should -Be 'Completed'
            $result.Changed | Should -BeTrue

            $remaining = $script:Provider.ListEntitlements('user1')
            ($remaining | Select-Object -ExpandProperty Id) | Should -Contain 'CN=LEAVER-NEW,DC=contoso,DC=com'
        }

        It 'grants the Keep items if the account has no entitlement of this kind' {
            $null = $script:Provider.EnsureAttribute('user2', 'Seed', 'Value')
            $script:StepTemplate.With.IdentityKey = 'user2'

            (Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate).Changed | Should -BeTrue

            @($script:Provider.ListEntitlements('user2')).Id | Should -Be @('CN=LEAVER-RETAIN,DC=contoso,DC=com')
        }

        It 'is idempotent when keep set is already the only entitlements' {
            $null = $script:Provider.RevokeEntitlement('user1', @{ Kind = 'Group'; Id = 'CN=G-All,DC=contoso,DC=com' })
            $null = $script:Provider.RevokeEntitlement('user1', @{ Kind = 'Group'; Id = 'CN=G-HR,DC=contoso,DC=com' })
            $null = $script:Provider.RevokeEntitlement('user1', @{ Kind = 'Group'; Id = 'CN=LEAVER-EXTRA,DC=contoso,DC=com' })

            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $result.Status  | Should -Be 'Completed'
            $result.Changed | Should -BeFalse
        }
    }

    Context 'Validation: KeepPattern unsupported' {
        It 'throws when KeepPattern is provided' {
            $step = $script:StepTemplate
            $step.With.KeepPattern = @('CN=LEAVER-*,DC=contoso,DC=com')

            { Invoke-IdleTestStepHandler -Context $script:Context -Step $step } | Should -Throw -ExpectedMessage '*KeepPattern*'
        }

        It 'throws when KeepPattern is provided even if empty' {
            $step = $script:StepTemplate
            $step.With.KeepPattern = @()

            { Invoke-IdleTestStepHandler -Context $script:Context -Step $step } | Should -Throw -ExpectedMessage '*KeepPattern*'
        }
    }

    Context 'Behavior: No keep-set (prune all, no grants)' {
        It 'removes all entitlements and makes no grants when Keep is absent' {
            $step = [pscustomobject]@{
                Name = 'Prune all groups'
                Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'
                With = @{ IdentityKey = 'user1'; Kind = 'Group'; Provider = 'Identity' }
            }

            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status  | Should -Be 'Completed'
            $result.Changed | Should -BeTrue

            $remaining = $script:Provider.ListEntitlements('user1')
            @($remaining | Where-Object { $_.Kind -eq 'Group' }).Count | Should -Be 0
        }
    }

    Context 'Behavior: Non-removable entitlement handling' {
        It 'skips non-removable entitlements with a structured warning and continues' {
            $script:Provider.ProtectedEntitlementIds = @('CN=G-All,DC=contoso,DC=com')

            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $result.Status  | Should -Be 'Completed'
            $result.Data.Skipped | Should -Not -BeNullOrEmpty
            $result.Data.Skipped[0].EntitlementId | Should -Be 'CN=G-All,DC=contoso,DC=com'

            # Non-protected items should still have been removed
            $remaining = $script:Provider.ListEntitlements('user1')
            ($remaining | Select-Object -ExpandProperty Id) | Should -Not -Contain 'CN=G-HR,DC=contoso,DC=com'
        }
    }

    Context 'Behavior: a Keep entitlement cannot be added' {
        BeforeEach {
            # Id with "Denied": permanent error. Id with "Busy": transient error.
            $script:Provider | Add-Member -MemberType ScriptMethod -Name GrantEntitlementOriginal -Value $script:Provider.PSObject.Methods['GrantEntitlement'].Script
            $script:Provider | Add-Member -MemberType ScriptMethod -Name GrantEntitlement -Force -Value {
                param($IdentityKey, $Entitlement)
                if ($Entitlement.Id -match 'Denied|Busy') {
                    $exception = [System.Exception]::new('Access denied')
                    if ($Entitlement.Id -match 'Busy') { $exception.Data['Idle.IsTransient'] = $true }
                    throw $exception
                }
                $this.GrantEntitlementOriginal($IdentityKey, $Entitlement)
            }
            $script:AddBulkMethod = {
                $script:Provider | Add-Member -MemberType ScriptMethod -Name BulkGrantEntitlements -Value {
                    param($IdentityKey, $Entitlements)
                    foreach ($entitlement in $Entitlements) {
                        $failed = $entitlement.Id -match 'Denied|Busy'
                        if (-not $failed) { $null = $this.GrantEntitlementOriginal($IdentityKey, $entitlement) }
                        [pscustomobject]@{
                            Changed = -not $failed; Error = $(if ($failed) { 'Access denied' }); Entitlement = $entitlement
                            IsTransient = $entitlement.Id -match 'Busy'
                        }
                    }
                }
            }
        }

        # Regression for #466: with the bulk method, the step was completed.
        It 'fails after it has tried all entries (bulk method: <Bulk>)' -ForEach @(@{ Bulk = $false }, @{ Bulk = $true }) {
            if ($Bulk) { & $script:AddBulkMethod }
            $script:StepTemplate.With.Keep = @(@{ Id = 'CN=G-Denied' }, @{ Id = 'CN=G-New' })

            { Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate } |
                Should -Throw "*1 entitlement(s) of With.Keep could not be added to 'user1': 'CN=G-Denied' (*Access denied*"

            @($script:Provider.ListEntitlements('user1')).Id | Should -Be @('CN=G-New')
            $failed = @($script:Context.EventSink.Events | Where-Object Type -EQ 'IdLE.Step.PruneEntitlements.KeepGrantFailed')
            $failed.Count | Should -Be 1
            $failed[0].Level | Should -Be 'Error'
        }

        It 'marks the error as transient if the provider does for one entry (bulk method: <Bulk>, <Id>)' -ForEach @(
            @{ Bulk = $false; Id = 'CN=G-Denied'; Transient = $false }
            @{ Bulk = $false; Id = 'CN=G-Busy'; Transient = $true }
            @{ Bulk = $true; Id = 'CN=G-Denied'; Transient = $false }
            @{ Bulk = $true; Id = 'CN=G-Busy'; Transient = $true }
            @{ Bulk = $false; Id = 'CN=G-Denied', 'CN=G-Busy'; Transient = $true }
            @{ Bulk = $true; Id = 'CN=G-Denied', 'CN=G-Busy'; Transient = $true }
        ) {
            if ($Bulk) { & $script:AddBulkMethod }
            $script:StepTemplate.With.Keep = @($Id | ForEach-Object { @{ Id = $_ } })

            $exception = $null
            try { Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate } catch { $exception = $_.Exception }

            $exception | Should -Not -BeNullOrEmpty
            InModuleScope -ModuleName 'IdLE.Core' -Parameters @{ Exception = $exception } {
                param($Exception)
                Test-IdleTransientError -Exception $Exception
            } | Should -Be $Transient
        }

        It 'writes no event for a grant if the account has all Keep entries (bulk method: <Bulk>)' -ForEach @(@{ Bulk = $false }, @{ Bulk = $true }) {
            if ($Bulk) { & $script:AddBulkMethod }

            # The template keeps an entry that the account already has.
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $result.Status | Should -Be 'Completed'
            @($script:Context.EventSink.Events | Where-Object Type -Like '*.KeepGrant*').Count | Should -Be 0
        }

        It 'reports only entries that could not be removed as Skipped' {
            & $script:AddBulkMethod
            $script:StepTemplate.With.Keep = @(@{ Id = 'CN=G-New' })

            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $result.Changed | Should -BeTrue
            $result.Data.Skipped | Should -BeNullOrEmpty
        }
    }
}
