Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule
}

Describe 'Export-IdlePlan' {
    Context 'JSON contract export' {
        It 'exports a stable, canonical JSON representation of a plan' {
            $cid = '11111111-1111-1111-1111-111111111111'

            $wfPath = New-IdleTestWorkflowFile -FileName 'joiner-export.psd1' -Content @'
@{
  Name           = 'Joiner - Export Fixture'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{
      Name = 'Ensure Mailbox'
      Type = 'Test.IdLE.Step.EnsureMailbox'
      With = @{
        mailboxType = 'User'
      }
    }
  )
}
'@

            $req = New-IdleTestRequest `
              -LifecycleEvent 'Joiner' `
              -CorrelationId $cid `
              -IdentityKeys ([ordered]@{ userId = 'jdoe' }) `
              -Intent ([ordered]@{ department = 'IT' })

            $providers = @{
                Dummy        = $true
                StepRegistry = @{ 'Test.IdLE.Step.EnsureMailbox' = 'Invoke-IdleTestNoopStep' }
                StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.EnsureMailbox')
            }

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers

            $expectedPath = Join-Path $PSScriptRoot '..' 'fixtures/plan-export/expected/plan-export.json'
            $expectedJson = Get-Content -Path $expectedPath -Raw -Encoding utf8

            $actualJson = $plan | Export-IdlePlan

            $actualJson | Should -Not -Match "`r" -Because 'the contract requires LF on every platform'
            $actualJson.TrimEnd() |
                Should -Be (($expectedJson -replace "`r`n", "`n").TrimEnd())
        }
    }

    Context 'File output (-Path)' {
        It 'writes the JSON artifact to disk (TestDrive) using UTF-8 without BOM' {
            $cid = '11111111-1111-1111-1111-111111111111'

            $wfPath = New-IdleTestWorkflowFile -FileName 'joiner-export-empty.psd1' -Content @'
@{
  Name           = 'Joiner - Export Fixture Empty'
  LifecycleEvent = 'Joiner'
  Steps          = @()
}
'@

            $req = New-IdleTestRequest `
              -LifecycleEvent 'Joiner' `
              -CorrelationId $cid `
              -IdentityKeys ([ordered]@{ userId = 'jdoe' })

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{ Dummy = $true }

            $outFile = Join-Path $TestDrive 'plan.json'

            $null = $plan | Export-IdlePlan -Path $outFile

            Test-Path -LiteralPath $outFile | Should -BeTrue

            $content = Get-Content -Path $outFile -Raw -Encoding utf8
            $content | Should -Not -BeNullOrEmpty
        }

        Context 'after Set-Location' {
            BeforeAll {
                $workflow = New-IdleTestWorkflowFile -FileName 'export-path.psd1' -Content "@{ Name = 'Path'; LifecycleEvent = 'Joiner'; Steps = @() }"
                $script:PathPlan = New-IdlePlan -WorkflowPath $workflow -Request (New-IdleRequest -LifecycleEvent 'Joiner')
            }

            BeforeEach {
                # Set-Location does not change the start folder of the process, which .NET uses for relative paths.
                $script:ProcessFolder = (New-Item -ItemType Directory -Path (Join-Path $TestDrive 'process') -Force).FullName
                $script:Location = (New-Item -ItemType Directory -Path (Join-Path $TestDrive 'location [1]/sub') -Force).Parent.FullName
                $script:PreviousFolder = [System.Environment]::CurrentDirectory
                [System.Environment]::CurrentDirectory = $script:ProcessFolder
                Push-Location -LiteralPath $script:Location
            }

            AfterEach {
                Pop-Location
                [System.Environment]::CurrentDirectory = $script:PreviousFolder
                Remove-Item -LiteralPath $script:ProcessFolder, $script:Location -Recurse -Force
            }

            It 'writes <Path> relative to the current location' -ForEach @(
                @{ Path = 'plan.json' }
                @{ Path = './plan.json' }
                @{ Path = './sub/plan.json' }
                @{ Path = './sub/../plan.json' }
            ) {
                Export-IdlePlan -Plan $script:PathPlan -Path $Path

                Test-Path -LiteralPath (Join-Path $script:Location $Path) | Should -BeTrue
                Get-ChildItem -LiteralPath $script:ProcessFolder | Should -BeNullOrEmpty
            }

            It 'names the full path if the folder does not exist' {
                { Export-IdlePlan -Plan $script:PathPlan -Path './missing/plan.json' } |
                    Should -Throw -ExpectedMessage "*output directory does not exist*$([WildcardPattern]::Escape((Join-Path $script:Location 'missing')))*"
            }

            It 'fails for a path that is not in the file system' {
                { Export-IdlePlan -Plan $script:PathPlan -Path 'Env:/plan.json' } | Should -Throw -ExpectedMessage '*not in the file system*'
                Get-ChildItem -LiteralPath $script:ProcessFolder | Should -BeNullOrEmpty
            }
        }
    }

    Context 'Planning warnings export' {
        It 'includes planning warnings in exported plan for CI checks' {
            $cid = '22222222-2222-2222-2222-222222222222'

            $wfPath = New-IdleTestWorkflowFile -FileName 'joiner-export-warning.psd1' -Content @'
@{
  Name           = 'Joiner - Export Warning Fixture'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{
      Name         = 'Check Context'
      Type         = 'Test.IdLE.Step.EnsureMailbox'
      Precondition = @{ Exists = 'Request.Context.OffboardingDate' }
      With         = @{ mailboxType = 'User' }
    }
  )
}
'@

            $req = New-IdleTestRequest `
              -LifecycleEvent 'Joiner' `
              -CorrelationId $cid `
              -IdentityKeys ([ordered]@{ userId = 'jdoe' }) `
              -Intent ([ordered]@{ department = 'IT' })

            $providers = @{
                Dummy        = $true
                StepRegistry = @{ 'Test.IdLE.Step.EnsureMailbox' = 'Invoke-IdleTestNoopStep' }
                StepMetadata = New-IdleTestStepMetadata -StepTypes @('Test.IdLE.Step.EnsureMailbox')
            }

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers $providers

            @($plan.Warnings).Count | Should -BeGreaterThan 0
            @($plan.Steps[0].Warnings).Count | Should -BeGreaterThan 0
            $plan.Steps[0].Warnings[0].Code | Should -Be 'PreconditionContextPathUnresolvedAtPlan'

            $json = $plan | Export-IdlePlan | ConvertFrom-Json
            @($json.plan.warnings).Count | Should -BeGreaterThan 0
            $json.plan.warnings[0].code | Should -Be 'PreconditionContextPathUnresolvedAtPlan'
            $json.plan.warnings[0].step | Should -Be 'Check Context'

            $json.plan.steps[0].warnings | Should -Not -BeNullOrEmpty
            ($json.plan.steps[0].warnings | Measure-Object).Count | Should -BeGreaterThan 0
            $json.plan.steps[0].warnings[0].code | Should -Be 'PreconditionContextPathUnresolvedAtPlan'
        }
    }
    Context 'Contract invariants' {
        It 'always includes schemaVersion 2.0' {
            $cid = '11111111-1111-1111-1111-111111111111'

            $wfPath = New-IdleTestWorkflowFile -FileName 'joiner-export-empty.psd1' -Content @'
@{
  Name           = 'Joiner - Export Fixture Empty'
  LifecycleEvent = 'Joiner'
  Steps          = @()
}
'@

            $req = New-IdleTestRequest `
              -LifecycleEvent 'Joiner' `
              -CorrelationId $cid `
              -IdentityKeys ([ordered]@{ userId = 'jdoe' })

            $plan = New-IdlePlan -WorkflowPath $wfPath -Request $req -Providers @{ Dummy = $true }

            $json = $plan | Export-IdlePlan | ConvertFrom-Json

            $json.schemaVersion | Should -Be '2.0'
        }
    }

    Context 'Review content' {
        BeforeAll {
            $reviewWorkflow = New-IdleTestWorkflowFile -BasePath $TestDrive -FileName 'export-review.psd1' -Content @'
@{
  Name           = 'Export Review'
  LifecycleEvent = 'Leaver'
  Steps          = @(
    @{
      Name         = 'Prune groups'
      Type         = 'IdLE.Step.PruneEntitlements'
      RetryProfile = 'Slow'
      Condition    = @{ Equals = @{ Path = 'Request.Intent.Prune'; Value = $true } }
      With         = @{ IdentityKey = 'user1'; Kind = 'Group'; Keep = @(); KeepPattern = @('CN=Keep-*') }
    }
    @{
      Name                = 'Notify'
      Type                = 'IdLE.Step.EmitEvent'
      Precondition        = @{ Exists = 'Request.Intent.Prune' }
      OnPreconditionFalse = 'Continue'
      PreconditionEvent   = @{ Type = 'Contoso.Hint'; Message = 'Skipped'; Data = @{ token = 'secret-value'; hint = 'x' } }
      With                = @{ Message = 'done' }
    }
    @{ Name = 'Default precondition'; Type = 'IdLE.Step.EmitEvent'; Precondition = @{ Exists = 'Request.Intent.Prune' }; With = @{ Message = 'done' } }
  )
  OnFailureSteps = @(
    @{ Name = 'Alert'; Type = 'IdLE.Step.EmitEvent'; With = @{ Message = 'failed' } }
  )
}
'@
            $provider = [pscustomobject]@{ Name = 'Stub' }
            $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value {
                return @('IdLE.Entitlement.List', 'IdLE.Entitlement.Revoke', 'IdLE.Entitlement.Prune')
            }

            function Get-ReviewExport {
                param([bool] $Prune = $true)

                $request = New-IdleTestRequest -LifecycleEvent 'Leaver' -CorrelationId 'c1' -Intent @{ Prune = $Prune; Single = @('a'); Empty = @() }
                $plan = New-IdlePlan -WorkflowPath $reviewWorkflow -Request $request -Providers @{ Identity = $provider }
                return $plan | Export-IdlePlan
            }
        }

        It 'contains the workflow name, provider alias and retry profile' {
            $export = Get-ReviewExport | ConvertFrom-Json

            $export.plan.workflowName | Should -Be 'Export Review'
            $export.plan.steps[0].provider | Should -Be 'Identity'
            $export.plan.steps[1].provider | Should -BeNullOrEmpty
            $export.plan.steps[0].retryProfile | Should -Be 'Slow'
        }

        It 'shows whether a step is applicable' {
            (Get-ReviewExport -Prune $true | ConvertFrom-Json).plan.steps[0].status | Should -Be 'Planned'
            (Get-ReviewExport -Prune $false | ConvertFrom-Json).plan.steps[0].status | Should -Be 'NotApplicable'
        }

        It 'exports conditions and preconditions as declared' {
            $steps = (Get-ReviewExport | ConvertFrom-Json).plan.steps

            $steps[0].condition.type | Should -Be 'when'
            $steps[0].condition.expression.Equals.Path | Should -Be 'Request.Intent.Prune'
            $steps[0].condition.expression.Equals.Value | Should -BeTrue
            $steps[0].precondition | Should -BeNullOrEmpty
            $steps[1].condition.type | Should -Be 'always'
            $steps[1].precondition.expression.Exists | Should -Be 'Request.Intent.Prune'
            $steps[1].precondition.onFalse | Should -Be 'Continue'
            $steps[1].precondition.event.Message | Should -Be 'Skipped'
            $steps[2].precondition.onFalse | Should -Be 'Blocked'
        }

        It 'exports OnFailureSteps in the same shape as Steps' {
            $plan = (Get-ReviewExport | ConvertFrom-Json).plan

            @($plan.onFailureSteps).Count | Should -Be 1
            $plan.onFailureSteps[0].id | Should -Be 'onfailure-01'
            $plan.onFailureSteps[0].name | Should -Be 'Alert'
            $plan.onFailureSteps[0].PSObject.Properties.Name | Should -Be $plan.steps[0].PSObject.Properties.Name
        }

        It 'keeps empty and single-element arrays' {
            $export = Get-ReviewExport

            $export | Should -Match '"Keep": \[\]'
            $export | Should -Match '"Empty": \[\]'
            $export | Should -Match '"Single": \[\s+"a"\s+\]'
        }

        It 'redacts secrets in the new fields' {
            $export = Get-ReviewExport

            $export | Should -Not -Match 'secret-value'
            ($export | ConvertFrom-Json).plan.steps[1].precondition.event.Data.token | Should -Be '[REDACTED]'
        }

        It 'exports the steps of a generic plan object with <Name>' -ForEach @(
            @{ Name = 'Steps' }
            @{ Name = 'Items' }
            @{ Name = 'PlanSteps' }
            @{ Name = 'Entries' }
        ) {
            $genericPlan = [pscustomobject]@{ Id = 'p1'; $Name = @([pscustomobject]@{ Name = 'A'; Type = 'Test.IdLE.Step.A'; Target = 'Directory' }) }

            $export = Export-IdlePlan -Plan $genericPlan | ConvertFrom-Json

            $export.plan.steps[0].name | Should -Be 'A'
            $export.plan.steps[0].provider | Should -Be 'Directory'
        }

        It 'orders providers by the ordinal value of the alias' {
            $source = @{ Module = 'M'; Version = '1.0.0' }
            $genericPlan = [pscustomobject]@{ Id = 'p1'; ProviderSources = [ordered]@{ b = $source; a = $source; B2 = $source; 'A-1' = $source } }

            $export = Export-IdlePlan -Plan $genericPlan | ConvertFrom-Json

            $export.plan.providers.alias | Should -BeExactly @('A-1', 'B2', 'a', 'b')
        }

        It 'produces identical JSON in different processes' {
            # Hashtable enumeration order is random per process, so this cannot be tested in one process.
            $manifest = Get-IdleModuleManifestPath
            $script = @"
Import-Module '$manifest'
`$intent = @{}
foreach (`$key in 'Zeta', 'Alpha', 'Mail', 'Department', 'Title', 'Office', 'Manager', 'Phone') { `$intent[`$key] = @{ B = 1; A = 2; C = @{ Y = 1; X = 2 } } }
`$request = New-IdleRequest -LifecycleEvent 'Leaver' -CorrelationId 'c1' -Intent (`$intent + @{ Prune = `$false })
`$provider = [pscustomobject]@{}
`$provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value { 'IdLE.Entitlement.List', 'IdLE.Entitlement.Revoke', 'IdLE.Entitlement.Prune' }
New-IdlePlan -WorkflowPath '$reviewWorkflow' -Request `$request -Providers @{ Identity = `$provider } | Export-IdlePlan
"@
            $results = @(1..3 | ForEach-Object { Invoke-IdleIsolatedPwsh -Script $script })

            $results[0].ExitCode | Should -Be 0 -Because $results[0].StdErr
            $results[0].StdOut | Should -Match 'Zeta'
            @($results.StdOut | Select-Object -Unique).Count | Should -Be 1
        }
    }
}
