Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule

    # Create a dedicated, ephemeral test module that exports the step handlers.
    # This avoids global scope pollution while ensuring the engine can resolve
    # handler names deterministically via module-qualified command names.
    $script:RetryTestModuleName = 'IdLE.RetryTest'
    $script:RetryTestModule = New-Module -Name $script:RetryTestModuleName -ScriptBlock {
        Set-StrictMode -Version Latest

        $script:TransientCallCount = 0

        function Invoke-IdleRetryTestTransientStep {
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

            $script:TransientCallCount++

            if ($script:TransientCallCount -eq 1) {
                $ex = [System.Exception]::new('Transient failure (simulated)')
                $ex.Data['Idle.IsTransient'] = $true
                throw $ex
            }

            return $null
        }

        function Invoke-IdleRetryTestNonTransientStep {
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

            throw [System.Exception]::new('Non-transient failure (simulated)')
        }

        function Reset-IdleRetryTestState {
            [CmdletBinding()]
            param()

            $script:TransientCallCount = 0
        }

        function Get-IdleRetryTestTransientCallCount {
            [CmdletBinding()]
            param()

            return [int]$script:TransientCallCount
        }

        Export-ModuleMember -Function @(
            'Invoke-IdleRetryTestTransientStep',
            'Invoke-IdleRetryTestNonTransientStep',
            'Reset-IdleRetryTestState',
            'Get-IdleRetryTestTransientCallCount'
        )
    }

    Import-Module -ModuleInfo $script:RetryTestModule -Force -ErrorAction Stop
}

AfterAll {
    # Remove the ephemeral module.
    Remove-Module -Name $script:RetryTestModuleName -Force -ErrorAction SilentlyContinue
}

Describe 'Invoke-IdlePlan - safe retries for transient failures (fail-fast)' {
    Context 'Transient errors' {
        BeforeEach {
            & "$script:RetryTestModuleName\Reset-IdleRetryTestState"
        }

        It 'retries a step when the error is explicitly marked transient and then succeeds' {
            Mock -ModuleName IdLE.Core -CommandName Start-Sleep -MockWith { }

            $wfPath = New-IdleTestWorkflowFile -FileName 'retry-transient.psd1' -Content @'
@{
  Name           = 'Retry Transient Demo'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{ Name = 'TransientStep'; Type = 'Test.IdLE.Step.Transient' }
  )
}
'@

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $providers = @{
                StepRegistry = @{
                    'Test.IdLE.Step.Transient' = "$script:RetryTestModuleName\Invoke-IdleRetryTestTransientStep"
                }
                StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.Transient')
            }

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers

            $result = Invoke-IdlePlan -Plan $plan -Providers $providers

            $result.Status | Should -Be 'Completed'
            $result.Steps[0].Status | Should -Be 'Completed'

            @($result.Events | Where-Object Type -eq 'IdLE.Step.Retrying').Count | Should -Be 1
            Should -Invoke -ModuleName IdLE.Core -CommandName Start-Sleep -Times 1 -Exactly

            (& "$script:RetryTestModuleName\Get-IdleRetryTestTransientCallCount") | Should -Be 2
        }
    }

    Context 'Non-transient errors' {
        BeforeEach {
            & "$script:RetryTestModuleName\Reset-IdleRetryTestState"
        }

        It 'fails fast and does not retry when the error is not marked transient' {
            Mock -ModuleName IdLE.Core -CommandName Start-Sleep -MockWith { }

            $wfPath = New-IdleTestWorkflowFile -FileName 'retry-nontransient.psd1' -Content @'
@{
  Name           = 'Retry Non-Transient Demo'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{ Name = 'NonTransientStep'; Type = 'Test.IdLE.Step.NonTransient' }
  )
}
'@

            $req = New-IdleTestRequest -LifecycleEvent 'Joiner'

            $providers = @{
                StepRegistry = @{
                    'Test.IdLE.Step.NonTransient' = "$script:RetryTestModuleName\Invoke-IdleRetryTestNonTransientStep"
                }
                StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.NonTransient')
            }

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers

            $result = Invoke-IdlePlan -Plan $plan -Providers $providers

            $result.Status | Should -Be 'Failed'
            @($result.Events | Where-Object Type -eq 'IdLE.Step.Retrying').Count | Should -Be 0
            Should -Invoke -ModuleName IdLE.Core -CommandName Start-Sleep -Times 0
        }
    }
}


Describe 'Get-IdleDeterministicJitter' {
    # The values are from the implementation before the change for PowerShell 7.0.
    It 'returns always the same value for the seed <Seed>' -ForEach @(
        @{ Seed = 'seed-1'; Expected = 0.188498642803152 }
        @{ Seed = 'seed-2'; Expected = 0.005617429380117978 }
    ) {
        InModuleScope -ModuleName 'IdLE.Core' -Parameters @{ Seed = $Seed } {
            param($Seed)
            Get-IdleDeterministicJitter -JitterRatio 0.2 -Seed $Seed
        } | Should -Be $Expected
    }
}
