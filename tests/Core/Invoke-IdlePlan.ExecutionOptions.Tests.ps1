Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule

    $script:RetryProfileTestModuleName = 'IdLE.RetryProfileTest'
    $script:RetryProfileTestModule = New-Module -Name $script:RetryProfileTestModuleName -ScriptBlock {
        Set-StrictMode -Version Latest

        $script:CallLog = [System.Collections.ArrayList]::new()

        function Invoke-IdleRetryProfileTestStep {
            [CmdletBinding()]
            param(
                [Parameter(Mandatory)]
                [ValidateNotNull()]
                [object] $Context,

                [Parameter(Mandatory)]
                [hashtable] $With,

                [Parameter(Mandatory)]
                [ValidateNotNull()]
                [object] $Step
            )

            $null = $script:CallLog.Add(@{
                StepName  = [string]$Step.Name
                Timestamp = [DateTimeOffset]::UtcNow
            })

            return $null
        }

        function Invoke-IdleRetryProfileTransientStep {
            [CmdletBinding()]
            param(
                [Parameter(Mandatory)]
                [ValidateNotNull()]
                [object] $Context,

                [Parameter(Mandatory)]
                [hashtable] $With,

                [Parameter(Mandatory)]
                [ValidateNotNull()]
                [object] $Step
            )

            $stepName = [string]$Step.Name
            $attempts = @($script:CallLog | Where-Object { $_.StepName -eq $stepName }).Count + 1

            $null = $script:CallLog.Add(@{
                StepName  = $stepName
                Attempt   = $attempts
                Timestamp = [DateTimeOffset]::UtcNow
            })

            if ($attempts -eq 1) {
                $ex = [System.Exception]::new("Transient failure for $stepName")
                $ex.Data['Idle.IsTransient'] = $true
                throw $ex
            }

            return $null
        }

        function Reset-IdleRetryProfileTestState {
            [CmdletBinding()]
            param()

            $script:CallLog.Clear()
        }

        function Get-IdleRetryProfileTestCallLog {
            [CmdletBinding()]
            param()

            return [array]$script:CallLog
        }

        Export-ModuleMember -Function @(
            'Invoke-IdleRetryProfileTestStep',
            'Invoke-IdleRetryProfileTransientStep',
            'Reset-IdleRetryProfileTestState',
            'Get-IdleRetryProfileTestCallLog'
        )
    }

    Import-Module -ModuleInfo $script:RetryProfileTestModule -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:RetryProfileTestModuleName -Force -ErrorAction SilentlyContinue
}

Describe 'Invoke-IdlePlan - ExecutionOptions' {
    Context 'Validation' {
        It 'rejects ExecutionOptions with invalid type (parameter binding)' {
            $wfPath = New-IdleTestWorkflowFile -Content @'
@{
  Name           = 'Test Workflow'
  LifecycleEvent = 'Joiner'
  Steps          = @()
}
'@

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'
            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req

            # Assert on type and error id instead of the message: PowerShell localizes binding errors.
            { Invoke-IdlePlan -Plan $plan -ExecutionOptions 'invalid' } |
                Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException]) -ErrorId 'ParameterArgumentTransformationError,Invoke-IdlePlan'
        }

        It 'rejects ExecutionOptions with ScriptBlocks' {
            $wfPath = New-IdleTestWorkflowFile -Content @'
@{
  Name           = 'Test Workflow'
  LifecycleEvent = 'Joiner'
  Steps          = @()
}
'@

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'
            $providers = @{ StepRegistry = @{} }
            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers

            $opts = @{ SomeKey = { Write-Host 'test' } }

            { Invoke-IdlePlan -Plan $plan -ExecutionOptions $opts } | Should -Throw -ExpectedMessage '*ScriptBlocks are not allowed*'
        }

        It 'rejects RetryProfile with invalid MaxAttempts' {
            $wfPath = New-IdleTestWorkflowFile -Content @'
@{
  Name           = 'Test Workflow'
  LifecycleEvent = 'Joiner'
  Steps          = @()
}
'@

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'
            $providers = @{ StepRegistry = @{} }
            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers

            $opts = @{ RetryProfiles = @{ Invalid = @{ MaxAttempts = 50 } } }

            { Invoke-IdlePlan -Plan $plan -ExecutionOptions $opts } | Should -Throw -ExpectedMessage '*MaxAttempts must be an integer between 0 and 10*'
        }

        It 'rejects DefaultRetryProfile that does not exist' {
            $wfPath = New-IdleTestWorkflowFile -Content @'
@{
  Name           = 'Test Workflow'
  LifecycleEvent = 'Joiner'
  Steps          = @()
}
'@

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'
            $providers = @{ StepRegistry = @{} }
            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers

            $opts = @{
                RetryProfiles = @{ Default = @{ MaxAttempts = 3 } }
                DefaultRetryProfile = 'Unknown'
            }

            { Invoke-IdlePlan -Plan $plan -ExecutionOptions $opts } | Should -Throw -ExpectedMessage '*does not exist*'
        }

        It 'rejects MaxDelayMilliseconds less than engine default InitialDelayMilliseconds' {
            $wfPath = New-IdleTestWorkflowFile -Content @'
@{
  Name           = 'Test Workflow'
  LifecycleEvent = 'Joiner'
  Steps          = @()
}
'@

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'
            $providers = @{ StepRegistry = @{} }
            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers

            $opts = @{
                RetryProfiles = @{
                    Invalid = @{ MaxDelayMilliseconds = 100 }
                }
            }

            { Invoke-IdlePlan -Plan $plan -ExecutionOptions $opts } | Should -Throw -ExpectedMessage '*MaxDelayMilliseconds*must be >= InitialDelayMilliseconds*'
        }
    }

    Context 'Option values' {
        It 'rejects <Name>' -ForEach @(
            @{ Name = 'RetryProfiles that is no hashtable'; Options = @{ RetryProfiles = 'x' }; Expected = '*RetryProfiles must be a hashtable*' }
            @{ Name = 'an invalid profile key'; Options = @{ RetryProfiles = @{ 'a b' = @{} } }; Expected = "*key 'a b' is invalid*" }
            @{ Name = 'a $null profile'; Options = @{ RetryProfiles = @{ P = $null } }; Expected = "*'P' is null*" }
            @{ Name = 'a profile that is no hashtable'; Options = @{ RetryProfiles = @{ P = 1 } }; Expected = "*'P' must be a hashtable*" }
            @{ Name = 'an empty DefaultRetryProfile'; Options = @{ DefaultRetryProfile = ' ' }; Expected = '*must not be an empty string*' }
            @{ Name = 'InitialDelayMilliseconds above the limit'; Options = @{ RetryProfiles = @{ P = @{ InitialDelayMilliseconds = 60001 } } }; Expected = '*InitialDelayMilliseconds must be an integer between*' }
            @{ Name = 'InitialDelayMilliseconds above the default of MaxDelayMilliseconds'; Options = @{ RetryProfiles = @{ P = @{ InitialDelayMilliseconds = 10000 } } }; Expected = '*MaxDelayMilliseconds (5000) must be >= InitialDelayMilliseconds (10000)*' }
            @{ Name = 'BackoffFactor below 1'; Options = @{ RetryProfiles = @{ P = @{ BackoffFactor = 0.5 } } }; Expected = '*BackoffFactor must be a number >= 1.0*' }
            @{ Name = 'MaxDelayMilliseconds above the limit'; Options = @{ RetryProfiles = @{ P = @{ MaxDelayMilliseconds = 300001 } } }; Expected = '*MaxDelayMilliseconds must be an integer between*' }
            @{ Name = 'JitterRatio above 1'; Options = @{ RetryProfiles = @{ P = @{ JitterRatio = 1.5 } } }; Expected = '*JitterRatio must be a number between*' }
        ) {
            InModuleScope 'IdLE.Core' -Parameters @{ Options = $Options; Expected = $Expected } {
                { Assert-IdleExecutionOptions -ExecutionOptions $Options } | Should -Throw -ExpectedMessage $Expected
            }
        }

        # An error would break hosts that already pass such options.
        It 'warns about <Name>' -ForEach @(
            @{ Name = 'an unknown key'; Options = @{ RetryProfile = @{} }; Expected = "*unknown key 'RetryProfile'*RetryProfiles, DefaultRetryProfile*" }
            @{ Name = 'an unknown key in a profile'; Options = @{ RetryProfiles = @{ P = @{ MaxAttempt = 9 } } }; Expected = "*'P'*unknown key 'MaxAttempt'*MaxAttempts*" }
            @{ Name = 'DefaultRetryProfile without RetryProfiles'; Options = @{ DefaultRetryProfile = 'P' }; Expected = "*DefaultRetryProfile 'P' has no effect*" }
        ) {
            InModuleScope 'IdLE.Core' -Parameters @{ Options = $Options; Expected = $Expected } {
                $warnings = @(Assert-IdleExecutionOptions -ExecutionOptions $Options 3>&1)

                $warnings.Count | Should -Be 1
                [string]$warnings[0] | Should -BeLike $Expected
            }
        }

        It 'accepts a complete retry profile' {
            InModuleScope 'IdLE.Core' {
                $options = @{
                    DefaultRetryProfile = 'P'
                    RetryProfiles       = @{
                        P = @{ MaxAttempts = 3; InitialDelayMilliseconds = 100; BackoffFactor = 2; MaxDelayMilliseconds = 1000; JitterRatio = 0.2 }
                    }
                }
                @(Assert-IdleExecutionOptions -ExecutionOptions $options 3>&1).Count | Should -Be 0
            }
        }
    }

    Context 'Retry profiles' {
        BeforeEach {
            & "$script:RetryProfileTestModuleName\Reset-IdleRetryProfileTestState"
        }

        It 'executes successfully without ExecutionOptions (backward compatibility)' {
            $wfPath = New-IdleTestWorkflowFile -FileName 'no-opts.psd1' -Content @'
@{
  Name           = 'Test Workflow'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{ Name = 'Step1'; Type = 'Test.IdLE.Step.Basic' }
  )
}
'@

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $providers = @{
                StepRegistry = @{ 'Test.IdLE.Step.Basic' = "$script:RetryProfileTestModuleName\Invoke-IdleRetryProfileTestStep" }
                StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.Basic')
            }

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers
            $result = Invoke-IdlePlan -Plan $plan -Providers $providers

            $result.Status | Should -Be 'Completed'
            $result.Steps[0].Status | Should -Be 'Completed'
        }

        It 'executes with custom RetryProfile on step' {
            Mock -ModuleName IdLE.Core -CommandName Start-Sleep -MockWith { }

            $wfPath = New-IdleTestWorkflowFile -FileName 'custom-profile.psd1' -Content @'
@{
  Name           = 'Test Workflow'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{ Name = 'Step1'; Type = 'Test.IdLE.Step.Transient'; RetryProfile = 'Custom' }
  )
}
'@

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $providers = @{
                StepRegistry = @{ 'Test.IdLE.Step.Transient' = "$script:RetryProfileTestModuleName\Invoke-IdleRetryProfileTransientStep" }
                StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.Transient')
            }

            $opts = @{
                RetryProfiles = @{
                    Custom = @{ MaxAttempts = 5; InitialDelayMilliseconds = 100 }
                }
            }

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers
            $result = Invoke-IdlePlan -Plan $plan -Providers $providers -ExecutionOptions $opts

            $result.Status | Should -Be 'Completed'
            $result.Steps[0].Status | Should -Be 'Completed'
            $result.Steps[0].Attempts | Should -Be 2
            @($result.Events | Where-Object Type -eq 'IdLE.Step.Retrying').Count | Should -Be 1
        }

        It 'uses DefaultRetryProfile when step does not specify RetryProfile' {
            Mock -ModuleName IdLE.Core -CommandName Start-Sleep -MockWith { }

            $wfPath = New-IdleTestWorkflowFile -FileName 'default-profile.psd1' -Content @'
@{
  Name           = 'Test Workflow'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{ Name = 'Step1'; Type = 'Test.IdLE.Step.Transient' }
  )
}
'@

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $providers = @{
                StepRegistry = @{ 'Test.IdLE.Step.Transient' = "$script:RetryProfileTestModuleName\Invoke-IdleRetryProfileTransientStep" }
                StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.Transient')
            }

            $opts = @{
                RetryProfiles = @{ Default = @{ MaxAttempts = 10; InitialDelayMilliseconds = 50 } }
                DefaultRetryProfile = 'Default'
            }

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers
            $result = Invoke-IdlePlan -Plan $plan -Providers $providers -ExecutionOptions $opts

            $result.Status | Should -Be 'Completed'
            $result.Steps[0].Attempts | Should -Be 2
        }

        It 'fails fast when step references unknown RetryProfile' {
            $wfPath = New-IdleTestWorkflowFile -FileName 'unknown-profile.psd1' -Content @'
@{
  Name           = 'Test Workflow'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{ Name = 'Step1'; Type = 'Test.IdLE.Step.Basic'; RetryProfile = 'Unknown' }
  )
}
'@

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $providers = @{
                StepRegistry = @{ 'Test.IdLE.Step.Basic' = "$script:RetryProfileTestModuleName\Invoke-IdleRetryProfileTestStep" }
                StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.Basic')
            }

            $opts = @{ RetryProfiles = @{ Standard = @{ MaxAttempts = 3 }; Aggressive = @{ MaxAttempts = 5 } } }

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers
            $result = Invoke-IdlePlan -Plan $plan -Providers $providers -ExecutionOptions $opts

            $result.Status | Should -Be 'Failed'
            $result.Steps[0].Status | Should -Be 'Failed'
            $result.Steps[0].Error | Should -Match 'unknown RetryProfile.*Unknown'
            $result.Steps[0].Error | Should -Match 'Available profiles: Aggressive, Standard(\W|$)'
        }

        It 'supports MaxAttempts = 0 (no retry)' {
            Mock -ModuleName IdLE.Core -CommandName Start-Sleep -MockWith { }

            $wfPath = New-IdleTestWorkflowFile -FileName 'no-retry.psd1' -Content @'
@{
  Name           = 'Test Workflow'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{ Name = 'Step1'; Type = 'Test.IdLE.Step.Transient'; RetryProfile = 'NoRetry' }
  )
}
'@

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $providers = @{
                StepRegistry = @{ 'Test.IdLE.Step.Transient' = "$script:RetryProfileTestModuleName\Invoke-IdleRetryProfileTransientStep" }
                StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.Transient')
            }

            $opts = @{ RetryProfiles = @{ NoRetry = @{ MaxAttempts = 0 } } }

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers
            $result = Invoke-IdlePlan -Plan $plan -Providers $providers -ExecutionOptions $opts

            $result.Status | Should -Be 'Failed'
            $result.Steps[0].Status | Should -Be 'Failed'
            $result.Steps[0].Attempts | Should -Be 1
            @($result.Events | Where-Object Type -eq 'IdLE.Step.Retrying').Count | Should -Be 0
            Should -Invoke -ModuleName IdLE.Core -CommandName Start-Sleep -Times 0
        }

        It 'applies RetryProfile to OnFailureSteps' {
            Mock -ModuleName IdLE.Core -CommandName Start-Sleep -MockWith { }

            $failingModuleName = 'IdLE.FailingTest'
            $failingModule = New-Module -Name $failingModuleName -ScriptBlock {
                function Invoke-IdleFailingStep {
                    [CmdletBinding()]
                    param(
                        [Parameter(Mandatory)]
                        [ValidateNotNull()]
                        [object] $Context,

                        [Parameter(Mandatory)]
                        [hashtable] $With,

                        [Parameter(Mandatory)]
                        [ValidateNotNull()]
                        [object] $Step
                    )

                    throw [System.Exception]::new('Intentional failure for test')
                }

                Export-ModuleMember -Function 'Invoke-IdleFailingStep'
            }
            Import-Module -ModuleInfo $failingModule -Force -ErrorAction Stop

            $wfPath = New-IdleTestWorkflowFile -FileName 'onfailure-profile.psd1' -Content @'
@{
  Name           = 'Test Workflow'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{ Name = 'FailingStep'; Type = 'Test.IdLE.Step.Failing' }
  )
  OnFailureSteps = @(
    @{ Name = 'CleanupStep'; Type = 'Test.IdLE.Step.Transient'; RetryProfile = 'Cleanup' }
  )
}
'@

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $providers = @{
                StepRegistry = @{
                    'Test.IdLE.Step.Failing'       = "$failingModuleName\Invoke-IdleFailingStep"
                    'Test.IdLE.Step.Transient' = "$script:RetryProfileTestModuleName\Invoke-IdleRetryProfileTransientStep"
                }
                StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.Failing', 'Test.IdLE.Step.Transient')
            }

            $opts = @{
                RetryProfiles = @{ Cleanup = @{ MaxAttempts = 3; InitialDelayMilliseconds = 100 } }
            }

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers
            $result = Invoke-IdlePlan -Plan $plan -Providers $providers -ExecutionOptions $opts

            $result.Status | Should -Be 'Failed'
            $result.OnFailure.Status | Should -Be 'Completed'
            $result.OnFailure.Steps[0].Attempts | Should -Be 2

            Remove-Module -Name $failingModuleName -Force -ErrorAction SilentlyContinue
        }
    }

    Context 'Attempts in the result' {
        BeforeAll {
            Mock -ModuleName 'IdLE.Core' -CommandName 'Start-Sleep'

            # The step in Steps and the step in OnFailureSteps call the same provider. It fails on every call.
            function New-FailingPlan {
                param([bool] $Transient)

                $provider = [pscustomobject]@{ Calls = 0; Transient = $Transient }
                $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value { @('IdLE.Identity.Disable') }
                $provider | Add-Member -MemberType ScriptMethod -Name DisableIdentity -Value {
                    param($IdentityKey)
                    $this.Calls++
                    $exception = [System.Exception]::new('Failed')
                    if ($this.Transient) { $exception.Data['Idle.IsTransient'] = $true }
                    throw $exception
                }

                $path = New-IdleTestWorkflowFile -FileName 'attempts.psd1' -Content "@{ Name = 'Attempts'; LifecycleEvent = 'Leaver'
                    Steps          = @(
                        @{ Name = 'NotApplicable'; Type = 'IdLE.Step.EmitEvent'; Condition = @{ Exists = 'Request.Intent.Missing' } }
                        @{ Name = 'Step'; Type = 'IdLE.Step.DisableIdentity'; With = @{ IdentityKey = 'user1' } }
                    )
                    OnFailureSteps = @(
                        @{ Name = 'CleanupNotApplicable'; Type = 'IdLE.Step.EmitEvent'; Condition = @{ Exists = 'Request.Intent.Missing' } }
                        @{ Name = 'Cleanup'; Type = 'IdLE.Step.DisableIdentity'; With = @{ IdentityKey = 'user1' } }
                    ) }"
                $plan = New-IdlePlan -WorkflowPath $path -Request (New-IdleRequest -LifecycleEvent 'Leaver') -Providers @{ Identity = $provider }
                @{ Plan = $plan; Provider = $provider }
            }
        }

        It 'is <Attempts> for a step that fails with an error that is <Case>' -ForEach @(
            @{ Case = 'transient'; Transient = $true; Attempts = 3 }
            @{ Case = 'not transient'; Transient = $false; Attempts = 1 }
        ) {
            $run = New-FailingPlan -Transient $Transient

            $result = Invoke-IdlePlan -Plan $run.Plan

            $result.Steps[1].Status | Should -Be 'Failed'
            $result.Steps[1].Attempts | Should -Be $Attempts
            $result.OnFailure.Steps[1].Status | Should -Be 'Failed'
            $result.OnFailure.Steps[1].Attempts | Should -Be $Attempts
            $run.Provider.Calls | Should -Be (2 * $Attempts)
        }

        It 'is 0 for a step that did not run' {
            $run = New-FailingPlan -Transient $false

            # Without the provider, the step fails before its first attempt.
            $result = Invoke-IdlePlan -Plan $run.Plan -Providers @{ Other = $run.Provider }

            $result.Steps[0].Status | Should -Be 'NotApplicable'
            $result.Steps[0].Attempts | Should -Be 0
            $result.Steps[1].Error | Should -BeLike '*ProviderNotSupplied*'
            $result.Steps[1].Attempts | Should -Be 0
            $result.OnFailure.Steps[0].Status | Should -Be 'NotApplicable'
            $result.OnFailure.Steps.Attempts | Should -Be @(0, 0)
            $run.Provider.Calls | Should -Be 0
        }
    }
}
