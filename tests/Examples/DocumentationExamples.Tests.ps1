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

Describe 'docs/use/how-to/stop-until-manual-task-is-done.md' {
    It 'blocks the first run and completes the second' {
        $workflow, $firstRun, $readEvent, $secondRun, $check = Get-DocumentationExample -Page 'docs/use/how-to/stop-until-manual-task-is-done.md'
        # Used by the examples, which run in this scope.
        $providers = @{ Identity = New-IdleMockIdentityProvider }
        $null = $providers

        Push-Location -Path $TestDrive
        try {
            Set-Content -Path './leaver.psd1' -Value $workflow
            . ([scriptblock]::Create($firstRun))
            (. ([scriptblock]::Create($readEvent))).Message | Should -Be 'Wipe the company data on the private devices.'
            . ([scriptblock]::Create($secondRun))

            . ([scriptblock]::Create($check)) | Should -Be @('Blocked', 'Completed')
        }
        finally {
            Pop-Location
        }
    }
}


Describe 'docs/use/workflows/context-resolver.md and docs/use/how-to/find-the-path-of-a-value.md' {
    It 'gives <Status> for Enabled = <Enabled> and the group <Group>' -ForEach @(
        @{ Enabled = $true; Group = 'CN=Sales,OU=Groups,DC=example,DC=com'; Status = 'Planned' }
        @{ Enabled = $false; Group = 'CN=Sales,OU=Groups,DC=example,DC=com'; Status = 'NotApplicable' }
        @{ Enabled = $true; Group = 'CN=Protected-Accounts,OU=Groups,DC=example,DC=com'; Status = 'NotApplicable' }
    ) {
        $workflow = @(Get-DocumentationExample -Page 'docs/use/workflows/context-resolver.md')[0]
        $plan, $showContext, $readValue = Get-DocumentationExample -Page 'docs/use/how-to/find-the-path-of-a-value.md'
        $providers = @{
            Identity = New-IdleMockIdentityProvider -InitialStore @{
                mpower = @{
                    IdentityKey  = 'mpower'
                    Enabled      = $Enabled
                    Attributes   = @{ DisplayName = 'Max Power' }
                    Entitlements = @(@{ Kind = 'Group'; Id = $Group })
                }
            }
        }
        # Used by the examples, which run in this scope.
        $null = $providers

        Push-Location -Path $TestDrive
        try {
            Set-Content -Path './leaver.psd1' -Value $workflow
            . ([scriptblock]::Create($plan))

            $plan.Steps[0].Status | Should -Be $Status
            $context = . ([scriptblock]::Create($showContext)) | ConvertFrom-Json
            $context.Profile.Attributes.DisplayName | Should -Be 'Max Power'
            $context.Entitlements.Id | Should -Be $Group
            . ([scriptblock]::Create($readValue)) | Should -Be 'Max Power'
        }
        finally {
            Pop-Location
        }
    }
}


Describe 'docs/use/workflows/retry.md' {
    It 'uses the profile of the step: <Failures> transient errors give <Status> after <Attempts> attempts' -ForEach @(
        @{ Failures = 0; Status = 'Completed'; Attempts = 1 }
        @{ Failures = 5; Status = 'Completed'; Attempts = 6 }
        @{ Failures = 6; Status = 'Failed'; Attempts = 6 }
    ) {
        Mock -ModuleName 'IdLE.Core' -CommandName 'Start-Sleep'
        $step, $run = Get-DocumentationExample -Page 'docs/use/workflows/retry.md'

        $provider = [pscustomobject]@{ Calls = 0; Failures = $Failures }
        $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value { @('IdLE.Identity.Attribute.Ensure') }
        $provider | Add-Member -MemberType ScriptMethod -Name EnsureAttribute -Value {
            param($IdentityKey, $Name, $Value)
            $this.Calls++
            if ($this.Calls -le $this.Failures) {
                $exception = [System.Exception]::new('Throttled')
                $exception.Data['Idle.IsTransient'] = $true
                throw $exception
            }
            [pscustomobject]@{ Changed = $true }
        }

        $path = New-IdleTestWorkflowFile -FileName 'retry.psd1' -Content "@{ Name = 'Retry'; LifecycleEvent = 'Mover'; Steps = @($step) }"
        $request = New-IdleRequest -LifecycleEvent 'Mover' -IdentityKeys @{ UserPrincipalName = 'mpower@example.com' } -Intent @{ Department = 'IT' }
        # Used by the example, which runs in this scope.
        $plan = New-IdlePlan -WorkflowPath $path -Request $request -Providers @{ Identity = $provider }
        $null = $plan

        $null = . ([scriptblock]::Create($run))

        $result.Status | Should -Be $Status
        $provider.Calls | Should -Be $Attempts
        @($result.Events | Where-Object Type -EQ 'IdLE.Step.Retrying').Count | Should -Be ($Attempts - 1)
        if ($Status -eq 'Completed') {
            $result.Steps[0].Attempts | Should -Be $Attempts
        }
    }
}


Describe 'docs/use/providers.md' {
    BeforeAll {
        # Used by the example, which runs in this scope.
        $password = [securestring]::new()
        $adCredential = [pscredential]::new('ad', $password)
        $tier0Credential = [pscredential]::new('tier0', $password)
        $graphToken = 'token'
        $null = $adCredential, $tier0Credential, $graphToken

        . ([scriptblock]::Create(@(Get-DocumentationExample -Page 'docs/use/providers.md')[0]))
    }

    It 'the broker of the example selects the documented session' {
        $broker.AcquireAuthSession('AD', @{ Actor = 'x' }).UserName | Should -Be 'ad'
        $broker.AcquireAuthSession('AD', @{ Actor = 'x'; Role = 'Tier0' }).UserName | Should -Be 'tier0'
        $broker.AcquireAuthSession('MicrosoftGraph', $null) | Should -Be 'token'
    }

    It 'the broker of the example has no session for <Case>' -ForEach @(
        @{ Case = 'an unknown name'; Name = 'Other'; Options = @{} }
        @{ Case = 'an unknown option'; Name = 'AD'; Options = @{ Role = 'Other' } }
        @{ Case = 'the default'; Name = ''; Options = $null }
    ) {
        { $broker.AcquireAuthSession($Name, $Options) } | Should -Throw -ExpectedMessage '*auth session*'
    }
}

Describe 'docs/use/how-to/use-the-account-of-the-host-process.md' {
    It 'the broker selects the host process, and the step completes' {
        . ([scriptblock]::Create(@(Get-DocumentationExample -Page 'docs/use/how-to/use-the-account-of-the-host-process.md')[0]))
        $workflow = New-IdleTestWorkflowFile -FileName 'account.psd1' -Content "@{ Name = 'Account'; LifecycleEvent = 'Leaver'; Steps = @(
            @{ Name = 'Disable'; Type = 'IdLE.Step.DisableIdentity'; With = @{ IdentityKey = 'mpower'; AuthSessionName = 'AD' } }) }"
        $broker.AcquireAuthSession('AD', $null).AuthSessionType | Should -Be 'HostProcess'
        $providers = @{ Identity = New-IdleMockIdentityProvider; AuthSessionBroker = $broker }

        $plan = New-IdlePlan -WorkflowPath $workflow -Request (New-IdleRequest -LifecycleEvent 'Leaver') -Providers $providers

        (Invoke-IdlePlan -Plan $plan).Status | Should -Be 'Completed'
    }
}


Describe 'docs/use/how-to/read-the-password-of-a-new-account.md' {
    It 'reads the generated password from the result' {
        $adapter = [pscustomobject]@{ Password = $null }
        $adapter | Add-Member -MemberType ScriptMethod -Name GetUserByUpn -Value { param($Upn, $AccessToken) $null }
        $adapter | Add-Member -MemberType ScriptMethod -Name GetUserByMail -Value { param($Mail, $AccessToken) $null }
        $adapter | Add-Member -MemberType ScriptMethod -Name CreateUser -Value {
            param($Payload, $AccessToken)
            $this.Password = $Payload.passwordProfile.password
        }
        $providers = @{
            Identity          = New-IdleEntraIDIdentityProvider -Adapter $adapter
            AuthSessionBroker = New-IdleAuthSession -DefaultAuthSession 'token' -AuthSessionType 'OAuth'
        }
        $request = New-IdleRequest -LifecycleEvent 'Joiner'
        $workflow = New-IdleTestWorkflowFile -FileName 'joiner.psd1' -Content "@{ Name = 'Joiner'; LifecycleEvent = 'Joiner'; Steps = @(
            @{ Name = 'Create'; Type = 'IdLE.Step.CreateIdentity'; With = @{ IdentityKey = 'mpower@contoso.com'; Attributes = @{} } }) }"

        $run, $decrypt, $convert = Get-DocumentationExample -Page 'docs/use/how-to/read-the-password-of-a-new-account.md'
        . ([scriptblock]::Create($run.Replace("'./joiner.psd1'", "'$workflow'")))
        . ([scriptblock]::Create($decrypt))
        . ([scriptblock]::Create($convert))

        $plainText | Should -Not -BeNullOrEmpty
        $plainText | Should -Be $adapter.Password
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
            (. ([scriptblock]::Create($showExport))).status | Should -Be @('Planned', 'NotApplicable', 'Planned')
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

Describe 'docs/use/walkthrough' {
    It 'runs from the first to the fourth page' {
        $pages = '01-workflow-definition', '02-request-creation', '03-plan-creation', '04-invoke-results' | ForEach-Object {
            , @(Get-DocumentationExample -Page "docs/use/walkthrough/$_.md")
        }
        $run = { param([string] $Code) [scriptblock]::Create($Code) }

        Push-Location -Path $TestDrive
        try {
            Set-Content -Path './joiner.psd1' -Value $pages[0][0]
            # The module of the repository is already loaded, and IdLE may not be installed.
            $validation = [scriptblock]::Create(($pages[0][1] -replace '(?m)^Import-Module .*$', ''))
            (. $validation).StepCount | Should -Be 3

            . (& $run $pages[1][0])
            . (& $run $pages[1][1])
            $request.CorrelationId | Should -Not -BeNullOrEmpty

            $createProvider, $buildPlan, $showValues, $buildOtherPlan, $mistake = $pages[2]
            . (& $run $createProvider)
            (. (& $run $buildPlan)).Status | Should -Be @('Planned', 'Planned', 'Planned')
            (. (& $run $showValues)).DisplayName | Should -Be 'Max Power'
            (. (& $run $buildOtherPlan)).Status | Should -Be @('Planned', 'NotApplicable', 'Planned')
            { . (& $run $mistake) } | Should -Throw -ExpectedMessage '*Request.Intent.Department*'

            $execute, $showSteps, $showEvents, $repeat = $pages[3]
            . (& $run $execute) | Should -Be 'Completed'
            (. (& $run $showSteps)).Changed | Should -Be @($true, $true, $false)
            (. (& $run $showEvents)).Message | Should -Contain 'The account of Max is ready.'
            (. (& $run $repeat)).Changed | Should -Be @($false, $false, $false)
        }
        finally {
            Pop-Location
        }
    }
}


Describe 'docs/reference/specs/plan-export.md' {
    It 'shows exactly the output of Export-IdlePlan' {
        $page = (Get-Content -Path (Join-Path -Path (Get-RepoRootPath) -ChildPath 'docs/reference/specs/plan-export.md') -Raw) -replace "`r`n", "`n"
        $example = [regex]::Match($page, '(?s)```json\n(.*?)\n```').Groups[1].Value
        $request = New-IdleRequest -LifecycleEvent 'Leaver' -CorrelationId '123e4567-e89b-12d3-a456-426614174000' -Actor 'HR system' -IdentityKeys @{
            SamAccountName = 'mpower'
        } -Intent @{ UserPrincipalName = 'max.power@contoso.com' }
        $workflow = New-IdleTestWorkflowFile -FileName 'export.psd1' -Content @'
@{
  Name           = 'Leaver'
  LifecycleEvent = 'Leaver'
  Steps          = @(
    @{
      Name = 'Convert to shared mailbox'
      Type = 'IdLE.Step.Mailbox.EnsureType'
      With = @{ IdentityKey = '{{Request.Intent.UserPrincipalName}}'; MailboxType = 'Shared' }
    }
  )
}
'@
        $providers = @{ ExchangeOnline = New-IdleExchangeOnlineProvider -WarningAction SilentlyContinue }

        $json = Export-IdlePlan -Plan (New-IdlePlan -WorkflowPath $workflow -Request $request -Providers $providers)

        # The version of the modules changes with each release.
        $json = [regex]::Replace($json, '"version": "[^"]+"', '"version": "1.0.0"')
        $json | Should -BeExactly $example
    }
}
