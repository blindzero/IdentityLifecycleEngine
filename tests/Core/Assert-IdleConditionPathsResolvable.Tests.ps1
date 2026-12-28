Set-StrictMode -Version Latest

BeforeDiscovery {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule
}

Describe 'Assert-IdleConditionPathsResolvable' {
    InModuleScope 'IdLE.Core' {
        It 'accepts condition paths that exist in planning context' {
            $condition = @{
                All = @(
                    @{ Equals = @{ Path = 'Plan.LifecycleEvent'; Value = 'Joiner' } }
                    @{ Exists = 'Request.Intent.OffboardingDate' }
                )
            }

            $context = @{
                Plan    = @{ LifecycleEvent = 'Joiner' }
                Request = @{ Intent = @{ OffboardingDate = '2026-02-28' }; Context = @{}; IdentityKeys = @{} }
            }

            {
                Assert-IdleConditionPathsResolvable -Condition $condition -Context $context -StepName 'CheckPaths' -Source 'Condition'
            } | Should -Not -Throw
        }

        It 'throws when at least one condition path does not exist in planning context' {
            $condition = @{
                All = @(
                    @{ Equals = @{ Path = 'Plan.LifecycleEvent'; Value = 'Joiner' } }
                    @{ Exists = 'Request.Context.OffboardingDate' }
                )
            }

            $context = @{
                Plan    = @{ LifecycleEvent = 'Joiner' }
                Request = @{ Intent = @{ OffboardingDate = '2026-02-28' }; Context = @{}; IdentityKeys = @{} }
            }

            {
                Assert-IdleConditionPathsResolvable -Condition $condition -Context $context -StepName 'CheckPaths' -Source 'Condition'
            } | Should -Throw
        }

        It 'reports unresolved paths in one clear error message with step/source context' {
            $condition = @{
                All = @(
                    @{ Exists = 'Request.Context.OffboardingDate' }
                    @{ Exists = 'Request.Context.Manager' }
                )
            }

            $context = @{
                Plan    = @{ LifecycleEvent = 'Joiner' }
                Request = @{ Intent = @{ OffboardingDate = '2026-02-28' }; Context = @{}; IdentityKeys = @{} }
            }

            {
                Assert-IdleConditionPathsResolvable -Condition $condition -Context $context -StepName 'RegionCheck' -Source 'Precondition'
            } | Should -Throw "*Workflow step 'RegionCheck' has unresolved condition path(s) in Precondition:*Request.Context.OffboardingDate*Request.Context.Manager*"
        }

        It 'can allow unresolved Request.Context paths when explicitly enabled' {
            $condition = @{
                All = @(
                    @{ Exists = 'Request.Context.OffboardingDate' }
                    @{ Exists = 'Request.Context.Manager' }
                )
            }

            $context = @{
                Plan    = @{ LifecycleEvent = 'Joiner' }
                Request = @{ Intent = @{ OffboardingDate = '2026-02-28' }; Context = @{}; IdentityKeys = @{} }
            }

            {
                Assert-IdleConditionPathsResolvable -Condition $condition -Context $context -StepName 'RegionCheck' -Source 'Precondition' -AllowMissingRequestContextPaths
            } | Should -Not -Throw
        }

        It 'allows unresolved Request.Context paths in any casing' {
            {
                Assert-IdleConditionPathsResolvable -Condition @{ NotContains = @{ Path = 'request.context.Region'; Value = 'EU' } } -Context @{ Request = @{ Context = @{} } } -StepName 'S' -Source 'Precondition' -AllowMissingRequestContextPaths -WarningAction SilentlyContinue
            } | Should -Not -Throw
        }

        It 'checks the path of <Operator>' -ForEach @(
            @{ Operator = 'Equals'; Operand = @{ Value = 'a' } }
            @{ Operator = 'NotEquals'; Operand = @{ Value = 'a' } }
            @{ Operator = 'In'; Operand = @{ Values = @('a') } }
            @{ Operator = 'Contains'; Operand = @{ Value = 'a' } }
            @{ Operator = 'NotContains'; Operand = @{ Value = 'a' } }
            @{ Operator = 'Like'; Operand = @{ Pattern = 'a' } }
            @{ Operator = 'NotLike'; Operand = @{ Pattern = 'a' } }
        ) {
            $context = @{ Request = @{ Context = @{ Entitlements = @() } } }

            {
                Assert-IdleConditionPathsResolvable -Condition @{ $Operator = $Operand + @{ Path = 'Request.Context.Entitlement.Id' } } -Context $context -StepName 'S' -Source 'Condition'
            } | Should -Throw '*Request.Context.Entitlement.Id*'

            # The identity has no entitlements: the path exists.
            {
                Assert-IdleConditionPathsResolvable -Condition @{ $Operator = $Operand + @{ Path = 'Request.Context.Entitlements.Id' } } -Context $context -StepName 'S' -Source 'Condition'
            } | Should -Not -Throw
        }

        It 'accepts a missing path that the condition tests with Exists (<ExistsPath>)' -ForEach @(
            @{ ExistsPath = 'Request.Context.Profile.Region' }
            @{ ExistsPath = 'context.Request.Context.Profile' }
        ) {
            $condition = @{ All = @(
                    @{ Exists = $ExistsPath }
                    @{ Equals = @{ Path = 'Request.Context.Profile.Region'; Value = 'EU' } }
                )
            }

            {
                Assert-IdleConditionPathsResolvable -Condition $condition -Context @{ Request = @{ Context = @{} } } -StepName 'S' -Source 'Condition' -ExcludeExistsOperatorPaths
            } | Should -Not -Throw
        }
    }
}
