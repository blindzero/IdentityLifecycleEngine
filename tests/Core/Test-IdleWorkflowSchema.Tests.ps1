Set-StrictMode -Version Latest

BeforeDiscovery {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule
}

Describe 'Workflow schema validation - Condition/Precondition DSL parity' {
    InModuleScope 'IdLE.Core' {
        It 'rejects invalid Condition DSL nodes at definition validation time' {
            $workflow = @{
                Name           = 'Condition Validation'
                LifecycleEvent = 'Joiner'
                Steps          = @(
                    @{
                        Name      = 'InvalidCondition'
                        Type      = 'Test.IdLE.Step.Noop'
                        Condition = @{ Foo = @{ Path = 'Plan.LifecycleEvent'; Value = 'Joiner' } }
                    }
                )
            }

            $errors = Test-IdleWorkflowSchema -Workflow $workflow
            @($errors | Where-Object { $_ -like "*Steps``[0``].Condition*invalid condition schema*" }).Count | Should -BeGreaterThan 0
        }

        It 'rejects invalid Condition DSL nodes in OnFailureSteps at definition validation time' {
            $workflow = @{
                Name           = 'Condition Validation'
                LifecycleEvent = 'Joiner'
                Steps          = @(
                    @{ Name = 'Primary'; Type = 'Test.IdLE.Step.Noop' }
                )
                OnFailureSteps = @(
                    @{
                        Name      = 'InvalidOnFailureCondition'
                        Type      = 'Test.IdLE.Step.Noop'
                        Condition = @{ Foo = @{ Path = 'Plan.LifecycleEvent'; Value = 'Joiner' } }
                    }
                )
            }

            $errors = Test-IdleWorkflowSchema -Workflow $workflow
            @($errors | Where-Object { $_ -like "*OnFailureSteps``[0``].Condition*invalid condition schema*" }).Count | Should -BeGreaterThan 0
        }

        It 'rejects invalid Precondition DSL node at definition validation time' {
            $workflow = @{
                Name           = 'Precondition Validation'
                LifecycleEvent = 'Joiner'
                Steps          = @(
                    @{
                        Name         = 'InvalidPrecondition'
                        Type         = 'Test.IdLE.Step.Noop'
                        Precondition = @{ Foo = @{ Path = 'Plan.LifecycleEvent'; Value = 'Joiner' } }
                    }
                )
            }

            $errors = Test-IdleWorkflowSchema -Workflow $workflow
            @($errors | Where-Object { $_ -like "*Steps``[0``].Precondition*invalid condition schema*" }).Count | Should -BeGreaterThan 0
        }

        It 'accepts valid precondition using the same condition DSL' {
            $workflow = @{
                Name           = 'Precondition Validation'
                LifecycleEvent = 'Joiner'
                Steps          = @(
                    @{
                        Name         = 'ValidPrecondition'
                        Type         = 'Test.IdLE.Step.Noop'
                        Condition    = @{ Equals = @{ Path = 'Plan.LifecycleEvent'; Value = 'Joiner' } }
                        Precondition = @{
                            All = @(
                                @{ Exists = @{ Path = 'Request.IdentityKeys.EmployeeId' } }
                                @{ In = @{ Path = 'Plan.LifecycleEvent'; Values = @('Joiner', 'Mover') } }
                            )
                        }
                    }
                )
            }

            $errors = Test-IdleWorkflowSchema -Workflow $workflow
            @($errors).Count | Should -Be 0
        }
    }
}

Describe 'Workflow schema validation - ContextResolvers' {
    InModuleScope 'IdLE.Core' {
        It 'rejects root-level Provider key in a resolver entry (must use With.Provider)' {
            $workflow = @{
                Name             = 'Root Provider Rejected'
                LifecycleEvent   = 'Joiner'
                ContextResolvers = @(
                    @{
                        Capability = 'IdLE.Entitlement.List'
                        Provider   = 'Identity'
                        With       = @{ IdentityKey = 'user1' }
                    }
                )
                Steps            = @(
                    @{ Name = 'Step1'; Type = 'Test.IdLE.Step.Noop' }
                )
            }

            $errors = Test-IdleWorkflowSchema -Workflow $workflow
            @($errors | Where-Object { $_ -like "*Unknown key*Provider*" }).Count | Should -BeGreaterThan 0
        }

        It 'rejects With.Provider as empty string' {
            $workflow = @{
                Name             = 'With.Provider Empty'
                LifecycleEvent   = 'Joiner'
                ContextResolvers = @(
                    @{
                        Capability = 'IdLE.Entitlement.List'
                        With       = @{ IdentityKey = 'user1'; Provider = '' }
                    }
                )
                Steps            = @(
                    @{ Name = 'Step1'; Type = 'Test.IdLE.Step.Noop' }
                )
            }

            $errors = Test-IdleWorkflowSchema -Workflow $workflow
            @($errors | Where-Object { $_ -like "*With.Provider*must not be an empty string*" }).Count | Should -BeGreaterThan 0
        }

        It 'rejects With.AuthSessionOptions as a non-hashtable' {
            $workflow = @{
                Name             = 'With.AuthSessionOptions Invalid'
                LifecycleEvent   = 'Joiner'
                ContextResolvers = @(
                    @{
                        Capability = 'IdLE.Entitlement.List'
                        With       = @{ IdentityKey = 'user1'; AuthSessionName = 'Tier0'; AuthSessionOptions = 'not-a-hashtable' }
                    }
                )
                Steps            = @(
                    @{ Name = 'Step1'; Type = 'Test.IdLE.Step.Noop' }
                )
            }

            $errors = Test-IdleWorkflowSchema -Workflow $workflow
            @($errors | Where-Object { $_ -like "*With.AuthSessionOptions*must be a hashtable*" }).Count | Should -BeGreaterThan 0
        }

        It 'accepts a valid resolver with With.Provider and With.AuthSessionOptions' {
            $workflow = @{
                Name             = 'Valid Resolver With.Provider'
                LifecycleEvent   = 'Joiner'
                ContextResolvers = @(
                    @{
                        Capability = 'IdLE.Entitlement.List'
                        With       = @{
                            IdentityKey        = 'user1'
                            Provider           = 'Identity'
                            AuthSessionName    = 'Tier0'
                            AuthSessionOptions = @{ Role = 'Tier0' }
                        }
                    }
                )
                Steps            = @(
                    @{ Name = 'Step1'; Type = 'Test.IdLE.Step.Noop' }
                )
            }

            $errors = Test-IdleWorkflowSchema -Workflow $workflow
            @($errors).Count | Should -Be 0
        }
    }

    Context 'Error collection' {
        It 'reports all structural errors of a workflow at once' {
            InModuleScope 'IdLE.Core' {
                $workflow = @{
                    Name             = ''
                    LifecycleEvent   = ''
                    Steps            = @(
                        'no hashtable'
                        @{ Name = ''; Type = 'T'; With = 'x'; Condition = 'x'; RetryProfile = ' ' }
                        @{ Name = 'A'; Type = 'T'; RetryProfile = 'a b'; Precondition = 'x'; PreconditionEvent = 'x' }
                        @{ Name = 'A'; Type = 'T'; PreconditionEvent = @{ Type = 'IdLE.X'; Level = 'Loud'; Data = 'x' } }
                    )
                    ContextResolvers = @{ Capability = 'x' }
                }

                $errors = @(Test-IdleWorkflowSchema -Workflow $workflow) -join "`n"

                foreach ($expected in @(
                        "root key 'Name'", "root key 'LifecycleEvent'", 'Steps`[0`]*must be a hashtable', '.Name', '.With', '.Condition'
                        'must not be an empty string', 'Must match pattern', '.Precondition', '.PreconditionEvent', 'uses the reserved prefix'
                        'PreconditionEvent.Level', 'PreconditionEvent.Message', 'PreconditionEvent.Data', "'ContextResolvers' must be an array"
                    )) {
                    $errors | Should -BeLike "*$expected*"
                }
            }
        }

        It 'reports missing Steps' {
            InModuleScope 'IdLE.Core' {
                @(Test-IdleWorkflowSchema -Workflow @{ Name = 'x'; LifecycleEvent = 'Joiner' }) -join ' ' | Should -BeLike "*Missing or empty required root key 'Steps'*"
            }
        }
    }
}
