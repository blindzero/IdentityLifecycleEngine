Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule

    # The guard documented in docs/use/workflows/skip-step-for-protected-accounts.md, as Condition or Precondition.
    function New-GuardWorkflow {
        param([string] $Key, [string] $Path, [bool] $WithResolver = $true)

        $resolver = if ($WithResolver) { "ContextResolvers = @(@{ Capability = 'IdLE.Entitlement.List'; With = @{ IdentityKey = 'user1'; Provider = 'Identity' } })" }
        New-IdleTestWorkflowFile -FileName 'guard.psd1' -Content @"
@{
  Name           = 'Guard'
  LifecycleEvent = 'Leaver'
  $resolver
  Steps          = @(
    @{
      Name = 'Disable'
      Type = 'IdLE.Step.DisableIdentity'
      With = @{ IdentityKey = 'user1' }
      $Key = @{ NotContains = @{ Path = '$Path'; Value = 'Protected' } }
    }
  )
}
"@
    }

    function New-GuardProviders {
        param([string[]] $Groups)

        @{
            Identity = New-IdleMockIdentityProvider -InitialStore @{
                user1 = @{ IdentityKey = 'user1'; Enabled = $true; Attributes = @{}; Entitlements = @($Groups | ForEach-Object { @{ Kind = 'Group'; Id = $_ } }) }
            }
        }
    }

    $script:Path = 'Request.Context.Views.Identity.Entitlements.Id'
}

Describe 'Guard for members of a protected group' {
    It 'groups [<Groups>]: Condition <PlanStatus>, Precondition <RunStatus>' -ForEach @(
        @{ Groups = @(); PlanStatus = 'Planned'; RunStatus = 'Completed' }
        @{ Groups = @('Other'); PlanStatus = 'Planned'; RunStatus = 'Completed' }
        @{ Groups = @('Protected'); PlanStatus = 'NotApplicable'; RunStatus = 'Blocked' }
        @{ Groups = @('Other', 'Protected'); PlanStatus = 'NotApplicable'; RunStatus = 'Blocked' }
    ) {
        $providers = New-GuardProviders -Groups $Groups

        $plan = New-IdlePlan -WorkflowPath (New-GuardWorkflow -Key 'Condition' -Path $script:Path) -Request (New-IdleRequest -LifecycleEvent 'Leaver') -Providers $providers
        $plan.Steps[0].Status | Should -Be $PlanStatus

        $plan = New-IdlePlan -WorkflowPath (New-GuardWorkflow -Key 'Precondition' -Path $script:Path) -Request (New-IdleRequest -LifecycleEvent 'Leaver') -Providers $providers
        (Invoke-IdlePlan -Plan $plan -Providers $providers).Steps[0].Status | Should -Be $RunStatus
    }

    It 'does not pass with <Problem>' -ForEach @(
        @{ Problem = 'a typing error in the path'; Path = 'Request.Context.Views.Identity.Entitlement.Id'; WithResolver = $true }
        @{ Problem = 'a missing context resolver'; Path = 'Request.Context.Views.Identity.Entitlements.Id'; WithResolver = $false }
    ) {
        $providers = New-GuardProviders -Groups 'Protected'

        { New-IdlePlan -WorkflowPath (New-GuardWorkflow -Key 'Condition' -Path $Path -WithResolver $WithResolver) -Request (New-IdleRequest -LifecycleEvent 'Leaver') -Providers $providers } |
            Should -Throw "*$Path*"

        $plan = New-IdlePlan -WorkflowPath (New-GuardWorkflow -Key 'Precondition' -Path $Path -WithResolver $WithResolver) -Request (New-IdleRequest -LifecycleEvent 'Leaver') -Providers $providers -WarningAction SilentlyContinue
        (Invoke-IdlePlan -Plan $plan -Providers $providers).Steps[0].Status | Should -Be 'Blocked'
        $providers.Identity.GetIdentity('user1').Enabled | Should -BeTrue
    }
}
