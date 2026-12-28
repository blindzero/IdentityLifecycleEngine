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

    It 'the example for optional values plans with Intent.Region = <Region>' -ForEach @(
        @{ Region = 'EU'; Status = 'Planned' }
        @{ Region = 'US'; Status = 'NotApplicable' }
        @{ Region = $null; Status = 'NotApplicable' }
    ) {
        $condition = @($script:Examples | Where-Object { $_.StartsWith('Condition = ') })
        $condition.Count | Should -Be 1
        $intent = if ($null -eq $Region) { @{} } else { @{ Region = $Region } }

        $workflow = New-ConditionWorkflow -Condition ($condition[0] -replace '^Condition = ', '')
        $plan = New-IdlePlan -WorkflowPath $workflow -Request (New-IdleRequest -LifecycleEvent 'Joiner' -Intent $intent)

        $plan.Steps[0].Status | Should -Be $Status
    }

    It 'the complete example gives <Status> for <Case>' -ForEach @(
        @{ Case = 'an employee with a manager'; Intent = @{ DisplayName = 'Max Power'; Manager = 'anna' }; Status = 'Planned' }
        @{ Case = 'an external person'; Intent = @{ DisplayName = 'Max Power (External)'; Manager = 'anna' }; Status = 'NotApplicable' }
        @{ Case = 'a request without a manager'; Intent = @{ DisplayName = 'Max Power' }; Status = 'NotApplicable' }
    ) {
        $workflow = @($script:Examples | Where-Object { $_.StartsWith('@{') })
        $workflow.Count | Should -Be 1

        $path = New-IdleTestWorkflowFile -FileName 'example.psd1' -Content $workflow[0]
        $plan = New-IdlePlan -WorkflowPath $path -Request (New-IdleRequest -LifecycleEvent 'Joiner' -Intent $Intent)

        $plan.Steps.Status | Should -Be @('Planned', $Status)
    }
}

Describe 'docs/use/workflows/skip-step-for-protected-accounts.md' {
    It 'gives <Status> for a member of <Group>' -ForEach @(
        @{ Group = 'CN=Protected-Accounts,OU=Groups,DC=example,DC=com'; Status = 'NotApplicable' }
        @{ Group = 'CN=Sales,OU=Groups,DC=example,DC=com'; Status = 'Planned' }
    ) {
        $workflow, $plan, $check, $groups = Get-DocumentationExample -Page 'docs/use/workflows/skip-step-for-protected-accounts.md'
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
