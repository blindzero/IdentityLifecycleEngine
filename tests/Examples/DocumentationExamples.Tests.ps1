Set-StrictMode -Version Latest

BeforeDiscovery {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    $page = Get-Content -Path (Join-Path -Path $repoRoot -ChildPath 'docs/use/workflows/conditions.md') -Raw

    # Rows of the tables "Operators" and "Groups": | `Name` | `@{ ... }` | ...
    $conditionRows = @([regex]::Matches($page, '(?m)^\| `(\w+)` \| `(@\{.+?\})` \|') | ForEach-Object {
            @{ Name = $_.Groups[1].Value; Example = $_.Groups[2].Value }
        })
}

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule

    function Get-DocumentationExample {
        param([string] $Page)

        $text = (Get-Content -Path (Join-Path -Path (Get-RepoRootPath) -ChildPath $Page) -Raw) -replace "`r`n", "`n"
        [regex]::Matches($text, '(?ms)^ *```powershell\n(.*?)^ *```') | ForEach-Object { $_.Groups[1].Value }
    }

    # A workflow with one step per condition. Condition is the text after "Condition = ".
    function New-ConditionWorkflow {
        param([string] $Condition)

        New-IdleTestWorkflowFile -FileName 'condition.psd1' -Content @"
@{
  Name           = 'Condition'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{ Name = 'Step'; Type = 'IdLE.Step.EmitEvent'; With = @{ Message = 'x' }; Condition = $Condition }
  )
}
"@
    }
}

Describe 'docs/use/workflows/conditions.md' {
    BeforeAll {
        $script:Examples = @(Get-DocumentationExample -Page 'docs/use/workflows/conditions.md')
        $script:Intent = @{ Region = 'EU'; Manager = 'anna'; Roles = @('Sales'); Title = 'Sales Manager' }
        $script:ExpectedStatus = @{
            Equals = 'Planned'; NotEquals = 'Planned'; In = 'Planned'; Exists = 'Planned'
            Contains = 'Planned'; NotContains = 'NotApplicable'; Like = 'Planned'; NotLike = 'NotApplicable'
            All = 'Planned'; Any = 'Planned'; None = 'NotApplicable'
        }
    }

    It 'has one example for every operator and group' -ForEach @(@{ Names = @($conditionRows.Name) }) {
        $Names | Sort-Object | Should -Be ($script:ExpectedStatus.Keys | Sort-Object)
    }

    It 'the example for <Name> gives the documented result' -ForEach $conditionRows {
        $request = New-IdleRequest -LifecycleEvent 'Joiner' -Intent $script:Intent

        $plan = New-IdlePlan -WorkflowPath (New-ConditionWorkflow -Condition $Example) -Request $request

        $plan.Steps[0].Status | Should -Be $script:ExpectedStatus[$Name]
    }

    It 'the complete example gives <Status> for <Case>' -ForEach @(
        @{ Case = 'a manager'; Intent = @{ Manager = 'anna' }; Status = 'Planned' }
        @{ Case = 'an external manager'; Intent = @{ Manager = 'ext-anna' }; Status = 'NotApplicable' }
        @{ Case = 'no manager'; Intent = @{}; Status = 'NotApplicable' }
    ) {
        $workflow = @($script:Examples | Where-Object { $_.StartsWith('@{') })
        $workflow.Count | Should -Be 1

        $path = New-IdleTestWorkflowFile -FileName 'example.psd1' -Content $workflow[0]
        $plan = New-IdlePlan -WorkflowPath $path -Request (New-IdleRequest -LifecycleEvent 'Joiner' -Intent $Intent)

        $plan.Steps.Status | Should -Be @('Planned', $Status)
    }
}

Describe 'docs/use/how-to/skip-step-for-protected-accounts.md' {
    It 'gives <Status> for a member of <Group>' -ForEach @(
        @{ Group = 'CN=Protected-Accounts,OU=Groups,DC=example,DC=com'; Status = 'NotApplicable' }
        @{ Group = 'CN=Sales,OU=Groups,DC=example,DC=com'; Status = 'Planned' }
    ) {
        $workflow, $plan, $check, $groups = Get-DocumentationExample -Page 'docs/use/how-to/skip-step-for-protected-accounts.md'
        $providers = @{
            Identity = New-IdleMockIdentityProvider -InitialStore @{
                breakglass = @{ IdentityKey = 'breakglass'; Enabled = $true; Attributes = @{}; Entitlements = @(@{ Kind = 'Group'; Id = $Group }) }
            }
        }
        # Used by the examples, which run in this scope.
        $null = $providers

        Push-Location -Path $TestDrive
        try {
            Set-Content -Path './leaver.psd1' -Value $workflow
            . ([scriptblock]::Create($plan))

            (. ([scriptblock]::Create($check))).Status | Should -Be $Status
            . ([scriptblock]::Create($groups)) | Should -Be $Group
        }
        finally {
            Pop-Location
        }
    }
}

Describe 'docs/use/plan-export.md and docs/use/how-to/run-only-an-approved-plan.md' {
    BeforeAll {
        $workflow = @(Get-DocumentationExample -Page 'docs/use/walkthrough/01-workflow-definition.md')[0]
        $createPlan, $exportPlan, $showExport = Get-DocumentationExample -Page 'docs/use/plan-export.md'
        $addEnvironment, $newPlan, $compare, $run = Get-DocumentationExample -Page 'docs/use/how-to/run-only-an-approved-plan.md'
    }

    It 'gives "<Expected>" for <Case>' -ForEach @(
        @{ Case = 'an equal plan'; Surname = 'Power'; Tenant = 'tenant-1'; Expected = 'Completed' }
        @{ Case = 'another request value'; Surname = 'Other'; Tenant = 'tenant-1'; Expected = 'The plan differs from the approved plan. Approve it again.' }
        @{ Case = 'another environment'; Surname = 'Power'; Tenant = 'tenant-2'; Expected = 'The providers are not connected to the approved environment.' }
        @{ Case = 'an unknown environment'; Surname = 'Power'; Tenant = ''; Expected = 'The providers are not connected to the approved environment.' }
    ) {
        # The examples run in this scope and use these variables.
        $providers = @{ Identity = New-IdleMockIdentityProvider }
        $environment = 'tenant-1'
        $null = $providers, $environment

        Push-Location -Path $TestDrive
        try {
            Set-Content -Path './joiner.psd1' -Value $workflow
            . ([scriptblock]::Create($createPlan))
            # A text that looks like a date must not change in the approved file.
            $request.Intent.Start = '2027-01-01T00:00:00.000Z'
            $plan = New-IdlePlan -WorkflowPath './joiner.psd1' -Request $request -Providers $providers
            . ([scriptblock]::Create($exportPlan))
            (. ([scriptblock]::Create($showExport))).status | Should -Be @('Planned', 'Planned')
            . ([scriptblock]::Create($addEnvironment))
            $null = New-Item -ItemType Directory -Path './approved' -Force
            Copy-Item -Path './artifacts/plan.json' -Destination './approved/plan.json'

            $request.Intent.Surname = $Surname
            $environment = $Tenant
            $actual = try {
                . ([scriptblock]::Create($newPlan))
                . ([scriptblock]::Create($compare))
                . ([scriptblock]::Create($run))
                $result.Status
            }
            catch {
                $_.Exception.Message
            }

            $actual | Should -Be $Expected
        }
        finally {
            Pop-Location
        }
    }
}
