Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule
    $script:FixturesPath = Join-Path $PSScriptRoot '..' 'fixtures/workflows'
}

Describe 'New-IdlePlan - required provider capabilities' {
    Context 'Metadata requirements' {
        It 'fails fast when a step type has no metadata entry (MissingStepTypeMetadata)' {
            $wfPath = Join-Path -Path $script:FixturesPath -ChildPath 'joiner-no-metadata.psd1'

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $providers = @{
                StepRegistry = @{
                    'Custom.IdLE.Step.Unknown' = 'Invoke-CustomStepUnknown'
                }
            }

            try {
                New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers | Out-Null
                throw 'Expected an exception but none was thrown.'
            }
            catch {
                $_.Exception.Message | Should -Match 'MissingStepTypeMetadata'
                $_.Exception.Message | Should -Match 'Custom.IdLE.Step.Unknown'
            }
        }
    }

    Context 'Capability derivation' {
        It 'derives capabilities from built-in step metadata' {
            $wfPath = Join-Path -Path $script:FixturesPath -ChildPath 'joiner-builtin.psd1'

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $provider = [pscustomobject]@{ Name = 'IdentityProvider' }
            $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value {
                return @('IdLE.Identity.Disable')
            } -Force

            $providers = @{
                Identity = $provider
            }

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers

            $plan | Should -Not -BeNullOrEmpty
            $plan.Steps.Count | Should -Be 1
            $plan.Steps[0].RequiresCapabilities | Should -Contain 'IdLE.Identity.Disable'
        }

        It 'validates OnFailureSteps capabilities from metadata' {
            $wfPath = Join-Path -Path $script:FixturesPath -ChildPath 'joiner-onfailure.psd1'

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $provider = [pscustomobject]@{ Name = 'IdentityProvider' }
            $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value {
                return @('IdLE.Identity.Disable')
            } -Force

            $providers = @{
                Identity = $provider
            }

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers

            $plan | Should -Not -BeNullOrEmpty
            $plan.OnFailureSteps.Count | Should -Be 1
            $plan.OnFailureSteps[0].RequiresCapabilities | Should -Contain 'IdLE.Identity.Disable'
        }

        It 'validates entitlement capabilities from metadata' {
            $wfPath = Join-Path -Path $script:FixturesPath -ChildPath 'joiner-entitlements.psd1'

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            try {
                New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{} | Out-Null
                throw 'Expected an exception but none was thrown.'
            }
            catch {
                $_.Exception.Message | Should -BeLike "*provider 'Identity' was not supplied*IdLE.Entitlement*Supplied providers: <none>*"
            }

            $provider = [pscustomobject]@{ Name = 'EntProvider' }
            $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value {
                return @('IdLE.Entitlement.List', 'IdLE.Entitlement.Grant', 'IdLE.Entitlement.Revoke')
            } -Force

            $providers = @{ Identity = $provider }

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers

            $plan | Should -Not -BeNullOrEmpty
            $plan.Steps.Count | Should -Be 1
            $plan.Steps[0].RequiresCapabilities | Should -Contain 'IdLE.Entitlement.List'
            $plan.Steps[0].RequiresCapabilities | Should -Contain 'IdLE.Entitlement.Grant'
            $plan.Steps[0].RequiresCapabilities | Should -Contain 'IdLE.Entitlement.Revoke'
        }
    }

    Context 'Missing capabilities' {
        It 'fails fast when required capabilities are missing' {
            $wfPath = Join-Path -Path $script:FixturesPath -ChildPath 'joiner-missing-caps.psd1'

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            try {
                New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{} | Out-Null
                throw 'Expected an exception but none was thrown.'
            }
            catch {
                $_.Exception.Message | Should -BeLike "*Step 'Disable identity': provider 'Identity' was not supplied (required: IdLE.Identity.Disable)*"
            }
        }
    }

    Context 'Provider of a step' {
        BeforeAll {
            function New-CapabilityTestProvider {
                param([string[]] $Capability)

                [pscustomobject]@{ Capability = $Capability } |
                    Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value { $this.Capability } -PassThru
            }

            function Get-PlanError {
                param([string] $Step, [hashtable] $Providers)

                $path = Join-Path -Path $TestDrive -ChildPath 'workflow.psd1'
                Set-Content -Path $path -Value "@{ Name = 'Test'; LifecycleEvent = 'Joiner'; Steps = @( $Step ) }"
                try { $null = New-IdlePlan -WorkflowPath $path -Request (New-IdleTestRequest -LifecycleEvent 'Joiner') -Providers $Providers }
                catch { return $_.Exception.Message }
                return $null
            }

            $script:Disable = "@{ Name = 'Disable'; Type = 'IdLE.Step.DisableIdentity'; With = @{ IdentityKey = 'u1'; Provider = '{0}' } }"
            $script:Full = New-CapabilityTestProvider -Capability 'IdLE.Identity.Disable'
            $script:Empty = New-CapabilityTestProvider -Capability 'IdLE.Identity.Read'
        }

        It 'reports an alias that was not supplied, although another provider has the capability' {
            $message = Get-PlanError -Step $script:Disable.Replace('{0}', 'Direktory') -Providers @{ Directory = $script:Full }

            $message | Should -BeLike "*'Disable'*'Direktory' was not supplied*Supplied providers: Directory*"
        }

        It 'reports a provider without the capability, although another provider has it' {
            $message = Get-PlanError -Step $script:Disable.Replace('{0}', 'B') -Providers @{ A = $script:Full; B = $script:Empty }

            $message | Should -BeLike "*provider 'B' does not support IdLE.Identity.Disable*"
        }

        It 'accepts the alias in a different case' {
            Get-PlanError -Step $script:Disable.Replace('{0}', 'directory') -Providers @{ Directory = $script:Full } | Should -BeNullOrEmpty
        }

        # A workflow needs the same providers for every request.
        Context 'Step that is not applicable' {
            BeforeAll {
                $script:NotApplicable = $script:Disable.Replace("Name = 'Disable';", "Name = 'Disable'; Condition = @{ Exists = 'Request.Context.Nothing' };")
            }

            It 'reports an alias that was not supplied' {
                Get-PlanError -Step $script:NotApplicable.Replace('{0}', 'Missing') -Providers @{ Directory = $script:Full } |
                    Should -BeLike "*'Disable'*'Missing' was not supplied*"
            }

            It 'reports a missing default alias of the step type' {
                Get-PlanError -Step $script:NotApplicable.Replace("; Provider = '{0}'", '') -Providers @{ Directory = $script:Full } |
                    Should -BeLike "*'Disable'*'Identity' was not supplied*"
            }

            It 'reports a missing capability' {
                Get-PlanError -Step $script:NotApplicable.Replace('{0}', 'Directory') -Providers @{ Directory = $script:Empty } |
                    Should -BeLike "*provider 'Directory' does not support IdLE.Identity.Disable*"
            }

            It 'accepts a supplied provider, and an alias from a template' {
                Get-PlanError -Step $script:NotApplicable.Replace('{0}', 'Directory') -Providers @{ Directory = $script:Full } | Should -BeNullOrEmpty
                Get-PlanError -Step $script:NotApplicable.Replace('{0}', '{{Request.Intent.Missing}}') -Providers @{ Directory = $script:Full } | Should -BeNullOrEmpty
            }

            It 'reports a missing capability of all providers, if the alias comes from a template' {
                Get-PlanError -Step $script:NotApplicable.Replace('{0}', '{{Request.Intent.Missing}}') -Providers @{ Directory = $script:Empty } |
                    Should -BeLike "*'Disable': no supplied provider supports IdLE.Identity.Disable*"
            }
        }

        It 'reports a missing value in the Precondition of a step that is not applicable' {
            $step = "@{ Name = 'Info'; Type = 'IdLE.Step.EmitEvent'; Condition = @{ Exists = 'Request.Intent.Optional' }; Precondition = @{ Equals = @{ Path = 'Request.Intent.Optional'; Value = 'x' } } }"

            Get-PlanError -Step $step -Providers @{ Directory = $script:Full } | Should -BeLike "*'Info' has unresolved condition path(s) in Precondition*"
        }
    }

    Context 'Metadata validation' {
        It 'rejects host metadata for a first-party step type (ReservedNamespace)' {
            $wfPath = Join-Path -Path $script:FixturesPath -ChildPath 'joiner-override.psd1'

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $provider = [pscustomobject]@{ Name = 'IdentityProvider' }
            $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value {
                return @('Custom.IdLE.Capability.Override')
            } -Force

            $providers = @{
                Identity = $provider
                StepMetadata     = @{
                    'IdLE.Step.DisableIdentity' = @{
                        RequiredCapabilities = @('Custom.IdLE.Capability.Override')
                    }
                }
            }

            try {
                New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers | Out-Null
                throw 'Expected an exception but none was thrown.'
            }
            catch {
                $_.Exception.Message | Should -Match 'ReservedNamespace'
                $_.Exception.Message | Should -Match 'IdLE.Step.DisableIdentity'
            }
        }

        It 'rejects metadata with ScriptBlock values' {
            $wfPath = Join-Path -Path $script:FixturesPath -ChildPath 'joiner-scriptblock.psd1'

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $providers = @{
                StepRegistry = @{
                    'Custom.IdLE.Step.Test' = 'Invoke-CustomStep'
                }
                StepMetadata = @{
                    'Custom.IdLE.Step.Test' = @{
                        RequiredCapabilities = { 'Dynamic.Capability' }
                    }
                }
            }

            try {
                New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers | Out-Null
                throw 'Expected an exception but none was thrown.'
            }
            catch {
                $_.Exception.Message | Should -Match 'ScriptBlock'
            }
        }

        It 'rejects invalid metadata shapes' {
            $wfPath = Join-Path -Path $script:FixturesPath -ChildPath 'joiner-invalid.psd1'

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $providers = @{
                StepRegistry = @{
                    'Custom.IdLE.Step.Test' = 'Invoke-CustomStep'
                }
                StepMetadata = @{
                    'Custom.IdLE.Step.Test' = 'not-a-hashtable'
                }
            }

            try {
                New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers | Out-Null
                throw 'Expected an exception but none was thrown.'
            }
            catch {
                $_.Exception.Message | Should -Match 'must be a hashtable'
            }
        }

        It 'rejects invalid capability identifiers' {
            $wfPath = Join-Path -Path $script:FixturesPath -ChildPath 'joiner-invalid-cap.psd1'

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $providers = @{
                StepRegistry = @{
                    'Custom.IdLE.Step.Test' = 'Invoke-CustomStep'
                }
                StepMetadata = @{
                    'Custom.IdLE.Step.Test' = @{
                        RequiredCapabilities = @('Invalid Capability With Spaces')
                        WithSchema           = @{ Keys = @{} }
                    }
                }
            }

            try {
                New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers | Out-Null
                throw 'Expected an exception but none was thrown.'
            }
            catch {
                $_.Exception.Message | Should -BeLike "*'Custom.IdLE.Step.Test'*'Invalid Capability With Spaces' is invalid*"
            }
        }
    }
}

