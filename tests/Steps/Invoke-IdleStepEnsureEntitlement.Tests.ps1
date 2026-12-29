Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule
}

Describe 'Invoke-IdleStepEnsureEntitlement (built-in step)' {
    BeforeEach {
        $script:Provider = New-IdleMockIdentityProvider
        $script:Context = [pscustomobject]@{
            PSTypeName = 'IdLE.ExecutionContext'
            Plan       = $null
            Providers  = @{ Identity = $script:Provider }
            EventSink  = (New-IdleTestEventSink)
        }

        $script:StepTemplate = [pscustomobject]@{
            Name = 'Ensure entitlement'
            Type = 'IdLE.Step.EnsureEntitlement'
            With = @{
                IdentityKey = 'user1'
                Entitlement = @{ Kind = 'Group'; Id = 'demo-group' }
                State       = 'Present'
                Provider    = 'Identity'
            }
        }
    }

    Context 'Behavior' {
        It 'grants entitlement when missing' {
            $null = $script:Provider.EnsureAttribute('user1', 'Seed', 'Value')

            $step = $script:StepTemplate
            $handler = 'IdLE.Steps.Common\Invoke-IdleStepEnsureEntitlement'

            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
            $result.Changed | Should -BeTrue

            $assignments = $script:Provider.ListEntitlements('user1')
            $assignments | Where-Object { $_.Kind -eq 'Group' -and $_.Id -eq 'demo-group' } | Should -Not -BeNullOrEmpty
        }

        It 'skips grant when entitlement already present (case-insensitive id match)' {
            $null = $script:Provider.EnsureAttribute('user1', 'Seed', 'Value')
            $null = $script:Provider.GrantEntitlement('user1', @{ Kind = 'Group'; Id = 'DEMO-GROUP' })

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepEnsureEntitlement'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $result.Status | Should -Be 'Completed'
            $result.Changed | Should -BeFalse
        }

        It 'revokes entitlement when state is Absent' {
            $null = $script:Provider.EnsureAttribute('user1', 'Seed', 'Value')
            $null = $script:Provider.GrantEntitlement('user1', @{ Kind = 'Group'; Id = 'demo-group' })

            $step = $script:StepTemplate
            $step.With.State = 'Absent'

            $handler = 'IdLE.Steps.Common\Invoke-IdleStepEnsureEntitlement'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
            $result.Changed | Should -BeTrue

            $script:Provider.ListEntitlements('user1') | Should -BeNullOrEmpty
        }
    }

    # Regression for #470: the step compared only the Id of the workflow, so Absent did not remove a group by its name.
    Context 'Another identifier than ListEntitlements returns' {
        BeforeEach {
            $script:Provider | Add-Member -MemberType NoteProperty -Name Calls -Value ([System.Collections.Generic.List[string]]::new())
            $script:Provider | Add-Member -MemberType ScriptMethod -Name ResolveEntitlement -Value {
                param($Entitlement)
                $this.Calls.Add("Resolve $($Entitlement.Id)")
                if ($Entitlement.Id -notin 'Demo Group', 'demo-group') { throw "Group '$($Entitlement.Id)' not found." }
                [pscustomobject]@{ Kind = $Entitlement.Kind; Id = 'demo-group' }
            }
            $null = $script:Provider.EnsureAttribute('user1', 'Seed', 'Value')
            $null = $script:Provider.GrantEntitlement('user1', @{ Kind = 'Group'; Id = 'demo-group' })
            $script:StepTemplate.With.Entitlement.Id = 'Demo Group'
        }

        It 'removes the entitlement' {
            $script:StepTemplate.With.State = 'Absent'

            (Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate).Changed | Should -BeTrue
            $script:Provider.ListEntitlements('user1') | Should -BeNullOrEmpty

            (Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate).Changed | Should -BeFalse
        }

        It 'adds the entitlement once, with the canonical Id' {
            (Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate).Changed | Should -BeFalse

            $null = $script:Provider.RevokeEntitlement('user1', @{ Kind = 'Group'; Id = 'demo-group' })
            (Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate).Changed | Should -BeTrue
            @($script:Provider.ListEntitlements('user1')).Id | Should -Be @('demo-group')
        }

        It 'fails for <State> if the entitlement does not exist' -ForEach @(@{ State = 'Present' }, @{ State = 'Absent' }) {
            $script:StepTemplate.With.State = $State
            $script:StepTemplate.With.Entitlement.Id = 'Demo Grup'

            { Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate } | Should -Throw "*'Demo Grup' not found*"
        }

        It 'does not ask the provider if the Id matches directly' {
            $script:StepTemplate.With.Entitlement.Id = 'DEMO-GROUP'
            $script:StepTemplate.With.State = 'Absent'

            (Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate).Changed | Should -BeTrue
            $script:Provider.Calls.Count | Should -Be 0
        }
    }

    Context 'Validation' {
        It 'bubbles up provider errors when the identity is unknown' {
            $handler = 'IdLE.Steps.Common\Invoke-IdleStepEnsureEntitlement'
            { Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate } | Should -Throw -ErrorId *
        }
    }
}
