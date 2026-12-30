Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule
    $script:FixturesPath = Join-Path $PSScriptRoot '..' 'fixtures/workflows/preconditions'

    function global:Invoke-IdlePreconditionTestNoopStep {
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

        return $null
    }

    function global:Invoke-IdlePreconditionTestSecondStep {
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

        $Context.EventSink.WriteEvent('SecondStepRan', 'Second step executed', $Step.Name, @{ StepType = $Step.Type })

        return $null
    }

    function global:Invoke-IdlePreconditionTestOnFailureStep {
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

        $Context.EventSink.WriteEvent('OnFailureRan', 'OnFailure step executed', $Step.Name, @{ StepType = $Step.Type })

        return $null
    }
}

AfterAll {
    Remove-Item -Path 'Function:\Invoke-IdlePreconditionTestNoopStep' -ErrorAction SilentlyContinue
    Remove-Item -Path 'Function:\Invoke-IdlePreconditionTestSecondStep' -ErrorAction SilentlyContinue
    Remove-Item -Path 'Function:\Invoke-IdlePreconditionTestOnFailureStep' -ErrorAction SilentlyContinue
}

Describe 'Invoke-IdlePlan - Runtime Preconditions' {

    Context 'Step without preconditions' {
            It 'behaves exactly as before (no preconditions = no change)' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'no-preconditions.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Joiner'
                $plan     = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.NoPrecondition') }
                $providers = @{
                    StepRegistry = @{ 'Test.IdLE.Step.NoPrecondition' = 'Invoke-IdlePreconditionTestNoopStep' }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.NoPrecondition')
                }

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be 'Completed'
                $result.Steps[0].Status | Should -Be 'Completed'
                @($result.Events | Where-Object Type -eq 'IdLE.Step.PreconditionFailed').Count | Should -Be 0
            }
        }

        Context 'Passing preconditions' {
            It 'executes the step when all preconditions pass' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'passing.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Leaver'
                $plan     = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.PassingPrecondition') }
                $providers = @{
                    StepRegistry = @{ 'Test.IdLE.Step.PassingPrecondition' = 'Invoke-IdlePreconditionTestNoopStep' }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.PassingPrecondition')
                }

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be 'Completed'
                $result.Steps[0].Status | Should -Be 'Completed'
                @($result.Events | Where-Object Type -eq 'IdLE.Step.PreconditionFailed').Count | Should -Be 0
            }
        }

        Context 'Failing precondition - Blocked (default)' {
            It 'produces Blocked step result and stops execution when precondition fails' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'blocked.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Leaver'
                $plan     = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.BlockedPrecondition', 'Test.IdLE.Step.SecondStep') }
                $providers = @{
                    StepRegistry = @{
                        'Test.IdLE.Step.BlockedPrecondition' = 'Invoke-IdlePreconditionTestNoopStep'
                        'Test.IdLE.Step.SecondStep'          = 'Invoke-IdlePreconditionTestSecondStep'
                    }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.BlockedPrecondition', 'Test.IdLE.Step.SecondStep')
                }

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be 'Blocked'
                $result.Steps.Count | Should -Be 1
                $result.Steps[0].Name   | Should -Be 'Step1'
                $result.Steps[0].Status | Should -Be 'Blocked'
                $failedEvent = @($result.Events | Where-Object Type -eq 'IdLE.Step.PreconditionFailed')
                $failedEvent.Count | Should -Be 1
                # Reason is only set if the precondition could not be evaluated.
                $failedEvent[0].Data.Contains('Reason') | Should -BeFalse
                @($result.Events | Where-Object Type -eq 'IdLE.Step.Blocked').Count | Should -Be 1
                @($result.Events | Where-Object Type -eq 'SecondStepRan').Count | Should -Be 0
            }

            It 'uses Blocked as the default when OnPreconditionFalse is omitted' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'blocked-default.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Leaver'
                $plan     = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.BlockedDefault') }
                $providers = @{
                    StepRegistry = @{ 'Test.IdLE.Step.BlockedDefault' = 'Invoke-IdlePreconditionTestNoopStep' }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.BlockedDefault')
                }

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be 'Blocked'
                $result.Steps[0].Status | Should -Be 'Blocked'
            }
        }

        Context 'Failing precondition - Fail' {
            It 'produces Failed step result and stops execution when OnPreconditionFalse=Fail' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'fail.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Leaver'
                $plan     = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.FailPrecondition', 'Test.IdLE.Step.SecondStep') }
                $providers = @{
                    StepRegistry = @{
                        'Test.IdLE.Step.FailPrecondition' = 'Invoke-IdlePreconditionTestNoopStep'
                        'Test.IdLE.Step.SecondStep'       = 'Invoke-IdlePreconditionTestSecondStep'
                    }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.FailPrecondition', 'Test.IdLE.Step.SecondStep')
                }

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be 'Failed'
                $result.Steps.Count | Should -Be 1
                $result.Steps[0].Status | Should -Be 'Failed'
                $result.Steps[0].Error  | Should -Not -BeNullOrEmpty
                @($result.Events | Where-Object Type -eq 'IdLE.Step.PreconditionFailed').Count | Should -Be 1
                @($result.Events | Where-Object Type -eq 'IdLE.Step.Failed').Count | Should -Be 1
                @($result.Events | Where-Object Type -eq 'SecondStepRan').Count | Should -Be 0
            }
        }

        Context 'Failing precondition - Continue' {
            It 'emits events, marks step as PreconditionSkipped, and continues execution of subsequent steps' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'continue.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Leaver'
                $plan     = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.ContinuePrecondition', 'Test.IdLE.Step.SecondStep') }
                $providers = @{
                    StepRegistry = @{
                        'Test.IdLE.Step.ContinuePrecondition' = 'Invoke-IdlePreconditionTestNoopStep'
                        'Test.IdLE.Step.SecondStep'           = 'Invoke-IdlePreconditionTestSecondStep'
                    }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.ContinuePrecondition', 'Test.IdLE.Step.SecondStep')
                }

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                # Overall run completes successfully
                $result.Status | Should -Be 'Completed'
                # Step1 is skipped, Step2 runs
                $result.Steps.Count | Should -Be 2
                $result.Steps[0].Name   | Should -Be 'Step1'
                $result.Steps[0].Status | Should -Be 'PreconditionSkipped'
                $result.Steps[1].Name   | Should -Be 'Step2'
                $result.Steps[1].Status | Should -Be 'Completed'
                # Engine event is emitted for observability
                @($result.Events | Where-Object Type -eq 'IdLE.Step.PreconditionFailed').Count | Should -Be 1
                # Subsequent step ran
                @($result.Events | Where-Object Type -eq 'SecondStepRan').Count | Should -Be 1
            }

            It 'emits PreconditionEvent when Continue mode is used' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'continue-event.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Leaver'
                $plan     = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.ContinuePreconditionEvent') }
                $providers = @{
                    StepRegistry = @{ 'Test.IdLE.Step.ContinuePreconditionEvent' = 'Invoke-IdlePreconditionTestNoopStep' }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.ContinuePreconditionEvent')
                }

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be 'Completed'
                $result.Steps[0].Status | Should -Be 'PreconditionSkipped'
                ($result.Events | Where-Object Type -eq 'PolicyAdvisory').Message | Should -Be 'Step skipped due to policy advisory'
            }
        }

        Context 'Blocked does not trigger OnFailureSteps' {
            It 'does not run OnFailureSteps when a step is Blocked' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'blocked-no-onfailure.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Leaver'
                $plan     = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.BlockedNoOnFailure', 'Test.IdLE.Step.OnFailureCleanup') }
                $providers = @{
                    StepRegistry = @{
                        'Test.IdLE.Step.BlockedNoOnFailure' = 'Invoke-IdlePreconditionTestNoopStep'
                        'Test.IdLE.Step.OnFailureCleanup'   = 'Invoke-IdlePreconditionTestOnFailureStep'
                    }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.BlockedNoOnFailure', 'Test.IdLE.Step.OnFailureCleanup')
                }

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be 'Blocked'
                $result.OnFailure.Status | Should -Be 'NotRun'
                @($result.OnFailure.Steps).Count | Should -Be 0
                @($result.Events | Where-Object Type -eq 'OnFailureRan').Count | Should -Be 0
            }

            It 'does run OnFailureSteps when OnPreconditionFalse=Fail' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'fail-runs-onfailure.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Leaver'
                $plan     = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.FailRunsOnFailure', 'Test.IdLE.Step.OnFailureCleanup') }
                $providers = @{
                    StepRegistry = @{
                        'Test.IdLE.Step.FailRunsOnFailure' = 'Invoke-IdlePreconditionTestNoopStep'
                        'Test.IdLE.Step.OnFailureCleanup'  = 'Invoke-IdlePreconditionTestOnFailureStep'
                    }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.FailRunsOnFailure', 'Test.IdLE.Step.OnFailureCleanup')
                }

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be 'Failed'
                $result.OnFailure.Status | Should -Be 'Completed'
                @($result.Events | Where-Object Type -eq 'OnFailureRan').Count | Should -Be 1
            }
        }

        Context 'PreconditionEvent emission' {
            It 'emits configured PreconditionEvent when precondition fails' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'event.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Leaver'
                $plan     = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.PreconditionEvent') }
                $providers = @{
                    StepRegistry = @{ 'Test.IdLE.Step.PreconditionEvent' = 'Invoke-IdlePreconditionTestNoopStep' }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.PreconditionEvent')
                }

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be 'Blocked'

                # IdLE.Step.PreconditionFailed must be emitted
                $pcFailedEvent = $result.Events | Where-Object Type -eq 'IdLE.Step.PreconditionFailed'
                $pcFailedEvent | Should -Not -BeNullOrEmpty

                # Configured PreconditionEvent should also be emitted with the declared Type/Message
                $customEvent = $result.Events | Where-Object Type -eq 'ManualActionRequired'
                $customEvent | Should -Not -BeNullOrEmpty
                $customEvent.Message | Should -Be 'Perform Intune wipe before proceeding'
                $customEvent.Data['Reason'] | Should -Be 'BYOD wipe not confirmed'
            }
        }

        Context 'Invalid precondition schema at planning time' {
            It 'throws when a precondition node has an invalid schema' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'invalid-schema.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Joiner'
                $providers = @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.InvalidPreconditionSchema') }

                { New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers } | Should -Throw
            }

            It 'throws when OnPreconditionFalse has an invalid value' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'invalid-onpreconditionfalse.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Joiner'
                $providers = @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.InvalidOPF') }

                { New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers } | Should -Throw
            }

            It 'throws when PreconditionEvent is missing required Type' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'invalid-event-type.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Joiner'
                $providers = @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.InvalidPCEvt') }

                { New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers } | Should -Throw
            }

            It 'accepts Precondition as a single condition object' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'invalid-single-hashtable.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Joiner'
                $providers = @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.InvalidPCSingleHt') }

                { New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers } | Should -Not -Throw
            }
        }

        Context 'OnFailureSteps with preconditions' {
            It 'evaluates preconditions on OnFailureSteps: Blocked skips the step but continues remaining OnFailure steps' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'onfailure-blocked-precondition.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Leaver'
                $plan     = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.FailRunsOnFailure', 'Test.IdLE.Step.OnFailureCleanup') }
                $providers = @{
                    StepRegistry = @{
                        'Test.IdLE.Step.FailRunsOnFailure' = 'Invoke-IdlePreconditionTestNoopStep'
                        'Test.IdLE.Step.OnFailureCleanup'  = 'Invoke-IdlePreconditionTestOnFailureStep'
                    }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.FailRunsOnFailure', 'Test.IdLE.Step.OnFailureCleanup')
                }

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be 'Failed'
                # OnFailure cleanup step was blocked by its precondition (Leaver != Joiner)
                $result.OnFailure.Steps.Count | Should -Be 1
                $result.OnFailure.Steps[0].Status | Should -Be 'Blocked'
                @($result.Events | Where-Object Type -eq 'IdLE.Step.PreconditionFailed').Count | Should -Be 2
                @($result.Events | Where-Object Type -eq 'OnFailureRan').Count | Should -Be 0
            }

            It 'evaluates preconditions on OnFailureSteps: Continue skips the step but continues remaining OnFailure steps' {
                $wfPath   = Join-Path -Path $script:FixturesPath -ChildPath 'onfailure-continue-precondition.psd1'
                $req      = New-IdleRequest -LifecycleEvent 'Leaver'
                $plan     = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{ StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.FailRunsOnFailure', 'Test.IdLE.Step.OnFailureCleanup') }
                $providers = @{
                    StepRegistry = @{
                        'Test.IdLE.Step.FailRunsOnFailure' = 'Invoke-IdlePreconditionTestNoopStep'
                        'Test.IdLE.Step.OnFailureCleanup'  = 'Invoke-IdlePreconditionTestOnFailureStep'
                    }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.FailRunsOnFailure', 'Test.IdLE.Step.OnFailureCleanup')
                }

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be 'Failed'
                # OnFailure cleanup step was skipped via Continue
                $result.OnFailure.Steps.Count | Should -Be 1
                $result.OnFailure.Steps[0].Status | Should -Be 'PreconditionSkipped'
                @($result.Events | Where-Object Type -eq 'IdLE.Step.PreconditionFailed').Count | Should -Be 2
                @($result.Events | Where-Object Type -eq 'OnFailureRan').Count | Should -Be 0
            }

            It 'continues after a skipped and a failed OnFailure step and reports both' {
                $wfPath = New-IdleTestWorkflowFile -BasePath $TestDrive -FileName 'onfailure-mixed.psd1' -Content @'
@{
  Name           = 'OnFailure mixed'
  LifecycleEvent = 'Leaver'
  Steps          = @(
    @{ Name = 'Fail'; Type = 'IdLE.Step.EmitEvent'; Precondition = @{ Equals = @{ Path = 'Request.LifecycleEvent'; Value = 'Joiner' } }; OnPreconditionFalse = 'Fail' }
  )
  OnFailureSteps = @(
    @{ Name = 'NotApplicable'; Type = 'IdLE.Step.EmitEvent'; Condition = @{ Equals = @{ Path = 'Request.LifecycleEvent'; Value = 'Joiner' } } }
    @{
      Name                = 'PreconditionFails'
      Type                = 'IdLE.Step.EmitEvent'
      Precondition        = @{ Equals = @{ Path = 'Request.LifecycleEvent'; Value = 'Joiner' } }
      OnPreconditionFalse = 'Fail'
      PreconditionEvent   = @{ Type = 'ManualActionRequired'; Message = 'Check the account'; Data = @{ Reason = 'test' } }
    }
    @{ Name = 'Runs'; Type = 'IdLE.Step.EmitEvent'; With = @{ Message = 'cleanup' } }
  )
}
'@
                $plan = New-IdlePlan -WorkflowPath $wfPath -Request (New-IdleRequest -LifecycleEvent 'Leaver') -Providers @{}

                $result = Invoke-IdlePlan -Plan $plan

                $result.Status | Should -Be 'Failed'
                $result.OnFailure.Status | Should -Be 'PartiallyFailed'
                $result.OnFailure.Steps.Status | Should -Be @('NotApplicable', 'Failed', 'Completed')
                ($result.Events | Where-Object Type -eq 'IdLE.OnFailure.StepNotApplicable').StepName | Should -Be 'NotApplicable'
                $customEvent = $result.Events | Where-Object Type -eq 'ManualActionRequired'
                $customEvent.StepName | Should -Be 'PreconditionFails'
                $customEvent.Data.Reason | Should -Be 'test'
            }
        }

        Context 'Unresolvable precondition path at execution time' {
            It 'does not lose the results of earlier steps: <Policy> results in <StepStatus>' -ForEach @(
                @{ Policy = 'Blocked'; PlanStatus = 'Blocked'; StepStatus = 'Blocked' }
                @{ Policy = 'Fail'; PlanStatus = 'Failed'; StepStatus = 'Failed' }
                @{ Policy = 'Continue'; PlanStatus = 'Completed'; StepStatus = 'PreconditionSkipped' }
            ) {
                $wfPath = Join-Path -Path $script:FixturesPath -ChildPath 'missing-context-at-invoke.psd1'
                $providers = @{
                    StepRegistry = @{
                        'Test.IdLE.Step.First'                  = 'Invoke-IdlePreconditionTestNoopStep'
                        'Test.IdLE.Step.MissingContextAtInvoke' = 'Invoke-IdlePreconditionTestSecondStep'
                    }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.First', 'Test.IdLE.Step.MissingContextAtInvoke')
                }

                # Planning succeeds with a soft warning for the missing Request.Context path.
                $plan = New-IdlePlan -WorkflowPath $wfPath -Request (New-IdleRequest -LifecycleEvent 'Leaver') -Providers $providers -WarningAction SilentlyContinue
                @($plan.Warnings).Count | Should -BeGreaterThan 0
                $plan.Steps[1].OnPreconditionFalse = $Policy

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be $PlanStatus
                $result.Steps[0].Status | Should -Be 'Completed'
                $result.Steps[1].Status | Should -Be $StepStatus
                @($result.Events | Where-Object Type -eq 'SecondStepRan').Count | Should -Be 0

                $failedEvent = @($result.Events | Where-Object Type -eq 'IdLE.Step.PreconditionFailed')
                $failedEvent.Count | Should -Be 1
                $failedEvent[0].Data.Reason | Should -BeLike '*Request.Context.NA*'
                if ($Policy -eq 'Fail') {
                    $result.Steps[1].Error | Should -BeLike 'Precondition check failed.*Request.Context.NA*'
                }
            }

            It 'does not end the run for an OnFailure step and runs the next one' {
                $wfPath = Join-Path -Path $script:FixturesPath -ChildPath 'onfailure-missing-context.psd1'
                $providers = @{
                    StepRegistry = @{
                        'Test.IdLE.Step.Main'      = 'Invoke-IdlePreconditionTestNoopStep'
                        'Test.IdLE.Step.OnFailure' = 'Invoke-IdlePreconditionTestOnFailureStep'
                    }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.Main', 'Test.IdLE.Step.OnFailure')
                }

                $plan = New-IdlePlan -WorkflowPath $wfPath -Request (New-IdleRequest -LifecycleEvent 'Leaver') -Providers $providers -WarningAction SilentlyContinue
                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be 'Failed'
                @($result.OnFailure.Steps).Status | Should -Be @('Failed', 'Completed')
                $result.OnFailure.Steps[0].Error | Should -BeLike 'Precondition check failed.*Request.Context.NA*'
                @($result.Events | Where-Object Type -eq 'OnFailureRan').StepName | Should -Be 'Second'
            }
        }

        Context 'Types of request values (regression)' {
            It 'compares a value of the type <Name> in a Precondition like in a Condition' -ForEach @(
                @{ Name = 'enum'; Value = [System.DayOfWeek]::Monday; Text = 'Monday' }
                @{ Name = 'TimeSpan'; Value = [timespan]::FromHours(2); Text = '02:00:00' }
                @{ Name = 'DateTimeOffset'; Value = [datetimeoffset]::new(2026, 2, 1, 8, 0, 0, [timespan]::Zero); Text = '02/01/2026 08:00:00 +00:00' }
                @{ Name = 'Int16'; Value = [int16]5; Text = '5' }
                @{ Name = 'Boolean'; Value = $true; Text = 'True' }
            ) {
                $wfPath = New-IdleTestWorkflowFile -BasePath $TestDrive -FileName "type-$Name.psd1" -Content @"
@{
    Name           = 'Types'
    LifecycleEvent = 'Joiner'
    Steps          = @(
        @{
            Name         = 'Report'
            Type         = 'IdLE.Step.EmitEvent'
            Condition    = @{ Equals = @{ Path = 'Request.Intent.Value'; Value = '$Text' } }
            Precondition = @{ Equals = @{ Path = 'Request.Intent.Value'; Value = '$Text' } }
        }
    )
}
"@
                $plan = New-IdlePlan -WorkflowPath $wfPath -Request (New-IdleTestRequest -Intent @{ Value = $Value }) -Providers @{}

                $plan.Steps[0].Status | Should -Be 'Planned'
                (Invoke-IdlePlan -Plan $plan).Status | Should -Be 'Completed'
            }
        }

        Context 'Request.Context.Current alias cleanup on Fail/Blocked' {
            It 'removes Context.Current after precondition failure with OnPreconditionFalse=Blocked' {
                $wfPath = Join-Path -Path $script:FixturesPath -ChildPath 'current-cleanup-blocked.psd1'

                $req = New-IdleTestRequest -LifecycleEvent 'Joiner' -IdentityKeys @{ Id = 'user1' }

                $provider = New-IdleMockIdentityProvider -InitialStore @{
                    'user1' = @{
                        IdentityKey  = 'user1'
                        Enabled      = $true
                        Attributes   = @{}
                        Entitlements = @(@{ Kind = 'Group'; Id = 'g1' })
                    }
                }

                $providers = @{
                    Identity     = $provider
                    StepRegistry = @{ 'Test.IdLE.Step.CurrentCleanupTest' = 'Invoke-IdlePreconditionTestNoopStep' }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.CurrentCleanupTest') -Providers @{ 'Test.IdLE.Step.CurrentCleanupTest' = 'Identity' }
                }

                $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be 'Blocked'
                # Current alias must be cleaned up even when precondition blocks the step.
                $plan.Request.Context.Contains('Current') | Should -BeFalse
            }

            It 'removes Context.Current after precondition failure with OnPreconditionFalse=Fail' {
                $wfPath = Join-Path -Path $script:FixturesPath -ChildPath 'current-cleanup-fail.psd1'

                $req = New-IdleTestRequest -LifecycleEvent 'Joiner' -IdentityKeys @{ Id = 'user1' }

                $provider = New-IdleMockIdentityProvider -InitialStore @{
                    'user1' = @{
                        IdentityKey  = 'user1'
                        Enabled      = $true
                        Attributes   = @{}
                        Entitlements = @(@{ Kind = 'Group'; Id = 'g1' })
                    }
                }

                $providers = @{
                    Identity     = $provider
                    StepRegistry = @{ 'Test.IdLE.Step.CurrentCleanupTest' = 'Invoke-IdlePreconditionTestNoopStep' }
                    StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.CurrentCleanupTest') -Providers @{ 'Test.IdLE.Step.CurrentCleanupTest' = 'Identity' }
                }

                $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers

                $result = Invoke-IdlePlan -Plan $plan -Providers $providers

                $result.Status | Should -Be 'Failed'
                # Current alias must be cleaned up even when precondition causes a failure.
                $plan.Request.Context.Contains('Current') | Should -BeFalse
            }
        }
}

