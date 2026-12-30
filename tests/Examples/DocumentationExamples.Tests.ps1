Set-StrictMode -Version Latest

BeforeDiscovery {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    $page = (Get-Content -Path (Join-Path -Path $repoRoot -ChildPath 'docs/use/workflows/conditions.md') -Raw) -replace "`r`n", "`n"

    # Names in the tables "Operators" and "Condition groups".
    $operators = @([regex]::Matches($page, '(?m)^\| `(\w+)` \| `(?:Path)`') | ForEach-Object { $_.Groups[1].Value })
    $groups = @([regex]::Matches($page, '(?m)^\| `(All|Any|None)` \|') | ForEach-Object { $_.Groups[1].Value })

    # Examples with the result in the comment: "# True: the region is EU", then the condition.
    $conditions = @([regex]::Matches($page, '(?m)^# (True|False): ([^\n]+)\n(@\{.*(?:\n[ }].*)*)') | ForEach-Object {
            @{
                Name      = [regex]::Match($_.Groups[3].Value, '^@\{\s*(\w+)').Groups[1].Value
                Expected  = $_.Groups[1].Value
                Reason    = $_.Groups[2].Value
                Condition = $_.Groups[3].Value
            }
        })

    # Table "Patterns": | `*` | Any text | `Sales*` | `Sales Manager` | `Head of Sales` |
    $patterns = @([regex]::Matches($page, '(?m)^\| `[^`]+` \| [^|`]+ \| `([^`]+)` \| `([^`]+)` \| `([^`]+)` \|$') | ForEach-Object {
            @{ Pattern = $_.Groups[1].Value; Match = $_.Groups[2].Value; NoMatch = $_.Groups[3].Value }
        })
}

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule

    function Get-DocumentationExample {
        param([string] $Page)

        $text = (Get-Content -Path (Join-Path -Path (Get-RepoRootPath) -ChildPath $Page) -Raw) -replace "`r`n", "`n"
        [regex]::Matches($text, '(?ms)^ *```powershell[^\n]*\n(.*?)^ *```') | ForEach-Object { $_.Groups[1].Value }
    }

    # Text of an output without the differences that do not matter: colors, spaces at the end and empty lines around it.
    function ConvertTo-ComparableText {
        param([object[]] $InputObject)

        $text = if ($InputObject.Count -eq 1 -and $InputObject[0] -is [string]) { $InputObject[0] } else { $InputObject | Out-String -Width 200 }
        $lines = ($text -replace "`r`n", "`n" -replace '\x1b\[[0-9;]*m', '') -split "`n" | ForEach-Object { $_.TrimEnd() }
        ($lines -join "`n").Trim("`n")
    }

    # The blocks with the language text, without the indentation in a list.
    function Get-DocumentationOutput {
        param([string] $Page)

        $text = (Get-Content -Path (Join-Path -Path (Get-RepoRootPath) -ChildPath $Page) -Raw) -replace "`r`n", "`n"
        [regex]::Matches($text, '(?ms)^( *)```text\n(.*?)^ *```') | ForEach-Object {
            ConvertTo-ComparableText -InputObject ($_.Groups[2].Value -replace "(?m)^$($_.Groups[1].Value)", '')
        }
    }

    # Runs the pages in one scope, as a reader does. Returns the output of each command that has a block with an output.
    function Invoke-DocumentationPage {
        param([string[]] $Page)

        foreach ($currentPage in $Page) {
            $text = (Get-Content -Path (Join-Path -Path (Get-RepoRootPath) -ChildPath $currentPage) -Raw) -replace "`r`n", "`n"
            # Text between a command and its output is allowed, a heading is not.
            $blocks = [regex]::Matches($text, '(?ms)^```powershell(?: title="(?<file>[^"]+)")?\n(?<code>.*?)^```(?:\n(?:(?!#|```)[^\n]*\n)*?```text\n(?<output>.*?)^```)?')
            foreach ($block in $blocks) {
                if ($block.Groups['file'].Success) {
                    Set-Content -Path "./$($block.Groups['file'].Value)" -Value $block.Groups['code'].Value
                    continue
                }

                # The module of the repository is already loaded, and IdLE may not be installed.
                $code = $block.Groups['code'].Value -replace '(?m)^Import-Module .*$', ''
                $actual = @(try { . ([scriptblock]::Create($code)) } catch { $_.Exception.Message })

                [pscustomobject]@{
                    Page      = $currentPage
                    Code      = $code
                    HasOutput = $block.Groups['output'].Success
                    Expected  = if ($block.Groups['output'].Success) { ConvertTo-ComparableText -InputObject $block.Groups['output'].Value }
                    Actual    = if ($actual.Count -gt 0) { ConvertTo-ComparableText -InputObject $actual }
                }
            }
        }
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
        # The first example is the Intent for the other examples.
        $script:Intent = . ([scriptblock]::Create($script:Examples[0]))
    }

    It 'has one example for every operator and condition group' -ForEach @(@{ Names = @($operators) + @($groups); Examples = @($conditions.Name) }) {
        $Names.Count | Should -Be 11
        $Examples | Should -Be $Names
    }

    It 'the example for <Name> is <Expected>: <Reason>' -ForEach $conditions {
        $request = New-IdleRequest -LifecycleEvent 'Joiner' -Intent $script:Intent

        $plan = New-IdlePlan -WorkflowPath (New-ConditionWorkflow -Condition $Condition) -Request $request

        $plan.Steps[0].Status | Should -Be $(if ($Expected -eq 'True') { 'Planned' } else { 'NotApplicable' })
    }

    It 'has examples for the patterns' -ForEach @(@{ Count = $patterns.Count }) {
        $Count | Should -Be 4
    }

    It 'the pattern <Pattern> matches <Match>, but not <NoMatch>' -ForEach $patterns {
        $workflow = New-ConditionWorkflow -Condition "@{ Like = @{ Path = 'Request.Intent.Text'; Pattern = '$Pattern' } }"
        $status = foreach ($text in $Match, $NoMatch) {
            (New-IdlePlan -WorkflowPath $workflow -Request (New-IdleRequest -LifecycleEvent 'Joiner' -Intent @{ Text = $text })).Steps[0].Status
        }

        $status | Should -Be @('Planned', 'NotApplicable')
    }

    It 'the complete example gives <Status> for <Case>' -ForEach @(
        @{ Case = 'a manager'; Intent = @{ Manager = 'anna' }; Status = 'Planned' }
        @{ Case = 'an external manager'; Intent = @{ Manager = 'ext-anna' }; Status = 'NotApplicable' }
        @{ Case = 'no manager'; Intent = @{}; Status = 'NotApplicable' }
    ) {
        $workflow = @($script:Examples | Where-Object { $_ -match '(?m)^  LifecycleEvent' })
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

            $actual = . ([scriptblock]::Create($check))
            $actual.Status | Should -Be $Status
            if ($Status -eq 'NotApplicable') {
                ConvertTo-ComparableText -InputObject $actual | Should -BeExactly (Get-DocumentationOutput -Page 'docs/use/how-to/skip-step-for-protected-accounts.md')
            }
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
            $firstStatus = . ([scriptblock]::Create($firstRun))
            $manualTask = . ([scriptblock]::Create($readEvent))
            . ([scriptblock]::Create($secondRun))
            $secondStatus = . ([scriptblock]::Create($check))

            $actual = $firstStatus, $manualTask, $secondStatus | ForEach-Object { ConvertTo-ComparableText -InputObject $_ }
            $actual | Should -BeExactly @(Get-DocumentationOutput -Page 'docs/use/how-to/stop-until-manual-task-is-done.md')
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
            . ([scriptblock]::Create($readValue)) | Should -Be (Get-DocumentationOutput -Page 'docs/use/how-to/find-the-path-of-a-value.md')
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
        $result.Steps[0].Attempts | Should -Be $Attempts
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

        $script:Steps, $createBroker, $null = Get-DocumentationExample -Page 'docs/use/providers.md'
        . ([scriptblock]::Create($createBroker))
    }

    It 'the broker of the example selects the documented session' {
        $broker.AcquireAuthSession('AD', @{ Actor = 'x' }).UserName | Should -Be 'ad'
        $broker.AcquireAuthSession('AD', @{ Actor = 'x'; Role = 'Tier0' }).UserName | Should -Be 'tier0'
        $broker.AcquireAuthSession('MicrosoftGraph', $null) | Should -Be 'token'
    }

    It 'the steps of the example select the documented session' {
        $workflow = New-IdleTestWorkflowFile -FileName 'providers.psd1' -Content "@{ Name = 'Providers'; LifecycleEvent = 'Mover'; Steps = @(`n$script:Steps`n) }"

        $actual = foreach ($step in (Import-PowerShellDataFile -Path $workflow).Steps) {
            $session = $broker.AcquireAuthSession($step.With.AuthSessionName, $step.With['AuthSessionOptions'])
            "$($step.With.Provider): $(if ($session -is [pscredential]) { $session.UserName } else { $session })"
        }

        $actual | Should -Be @('AD: ad', 'AD: tier0', 'Entra: token')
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
        # Used by the examples, which run in this scope.
        $null = $providers
        $workflow, $run, $decrypt, $convert = Get-DocumentationExample -Page 'docs/use/how-to/read-the-password-of-a-new-account.md'

        Push-Location -Path $TestDrive
        try {
            Set-Content -Path './create-account.psd1' -Value $workflow
            . ([scriptblock]::Create($run))
            . ([scriptblock]::Create($decrypt))
            . ([scriptblock]::Create($convert))
        }
        finally {
            Pop-Location
        }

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
            $shownSteps = @(. ([scriptblock]::Create($showExport)))
            $exportOutput = @(($shownSteps[0..2] | Out-String -Width 200), $shownSteps[3]) | ForEach-Object { ConvertTo-ComparableText -InputObject $_ }
            $exportOutput -join "`n`n" | Should -BeExactly (Get-DocumentationOutput -Page 'docs/use/plan-export.md')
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

Describe 'Tutorials with the mock provider' {
    It '<Name>: the output of every command is the output on the page' -ForEach @(
        @{ Name = 'Quick start'; Outputs = 3; Pages = @('docs/use/quickstart.md') }
        @{
            Name    = 'Walkthrough'
            Outputs = 11
            Pages   = @(
                'docs/use/walkthrough/01-workflow-definition.md'
                'docs/use/walkthrough/02-request-creation.md'
                'docs/use/walkthrough/03-plan-creation.md'
                'docs/use/walkthrough/04-invoke-results.md'
            )
        }
    ) {
        $folder = New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid()))
        Push-Location -Path $folder
        try {
            $commands = @(Invoke-DocumentationPage -Page $Pages)
        }
        finally {
            Pop-Location
        }

        @($commands | Where-Object HasOutput).Count | Should -Be $Outputs
        foreach ($command in $commands) {
            # A command without a block must not have an output that the reader does not expect.
            $command.Actual | Should -BeExactly $command.Expected -Because "this is the output of '$($command.Code.Trim())' in $($command.Page)"
        }
    }
}

Describe 'Tutorials with a real provider: <Page>' -ForEach @(
    @{ Page = 'docs/use/walkthrough/05-active-directory.md'; Provider = 'New-IdleADIdentityProvider' }
    @{ Page = 'docs/use/walkthrough/06-entra-id.md'; Provider = 'New-IdleEntraIDIdentityProvider' }
) {
    It 'the script plans and executes the workflow of the first page' {
        $entitlement, $script, $null = Get-DocumentationExample -Page $Page
        $workflow = @(Get-DocumentationExample -Page 'docs/use/walkthrough/01-workflow-definition.md')[0]
        $adapted = $workflow -replace "Entitlement = @\{ Kind = 'Group'; Id = 'Sales' \}", $entitlement.Trim()
        $adapted | Should -Not -Be $workflow
        $workflowName = [regex]::Match($script, "-WorkflowPath '\./([^']+)'").Groups[1].Value

        # The mock provider replaces the real one, and nobody can answer the question.
        $script = $script -replace '(?m)^Import-Module .*$', '' -replace $Provider, 'New-IdleMockIdentityProvider'
        $script = $script -replace "\(Read-Host '[^']+'\)", "'y'" -replace '\| Out-Host', '| Out-Null'
        $secret = [securestring]::new()
        $secret.AppendChar('x')
        $parameters = @{ UserPrincipalName = 'max.power@example.com'; GivenName = 'Max'; Surname = 'Power'; Department = 'Sales' }
        if ($script -match '\$AccessToken') { $parameters.AccessToken = $secret }
        else { $parameters.Credential = [pscredential]::new('admin', $secret) }

        $folder = New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid()))
        Push-Location -Path $folder
        try {
            Set-Content -Path "./$workflowName" -Value $adapted
            $result = & ([scriptblock]::Create($script)) @parameters
        }
        finally {
            Pop-Location
        }

        $result.Status | Should -Be 'Completed'
        $result.Steps.Changed | Should -Be @($true, $true, $false)
    }
}

Describe 'docs/use/walkthrough/06-entra-id.md' {
    It 'the provider reads the access token from the password of the credential' {
        $token = [securestring]::new()
        'token'.ToCharArray() | ForEach-Object { $token.AppendChar($_) }
        $broker = New-IdleAuthSession -DefaultAuthSession ([pscredential]::new('AccessToken', $token)) -AuthSessionType 'OAuth'

        $adapter = [pscustomobject]@{ AccessToken = $null }
        $adapter | Add-Member -MemberType ScriptMethod -Name GetUserByUpn -Value {
            param($Upn, $AccessToken)
            $this.AccessToken = $AccessToken
            @{ id = '11111111-2222-3333-4444-555555555555'; userPrincipalName = $Upn; accountEnabled = $true }
        }

        $null = (New-IdleEntraIDIdentityProvider -Adapter $adapter).GetIdentity('max.power@example.com', $broker.AcquireAuthSession('', $null))

        $adapter.AccessToken | Should -Be 'token'
    }
}

Describe 'docs/use/how-to/set-an-automatic-reply-from-a-file.md' {
    It 'puts the text of the file with the inserted name into the plan' {
        $page = 'docs/use/how-to/set-an-automatic-reply-from-a-file.md'
        $workflow, $createRequest, $createPlan, $check = Get-DocumentationExample -Page $page
        $text = (Get-Content -Path (Join-Path -Path (Get-RepoRootPath) -ChildPath $page) -Raw) -replace "`r`n", "`n"
        $html = [regex]::Match($text, '(?ms)^   ```html\n(.*?)^   ```').Groups[1].Value -replace '(?m)^   ', ''
        $providers = @{ ExchangeOnline = New-IdleExchangeOnlineProvider -WarningAction SilentlyContinue }
        $null = $providers

        Push-Location -Path $TestDrive
        try {
            Set-Content -Path './reply.html' -Value $html -NoNewline
            Set-Content -Path './leaver.psd1' -Value $workflow
            . ([scriptblock]::Create($createRequest))
            . ([scriptblock]::Create($createPlan))
            $actual = . ([scriptblock]::Create($check))
        }
        finally {
            Pop-Location
        }

        ConvertTo-ComparableText -InputObject $actual | Should -BeExactly (Get-DocumentationOutput -Page $page)
    }

    It 'IdLE does not replace a template in a text from the request' {
        $workflow = New-IdleTestWorkflowFile -FileName 'reply.psd1' -Content "@{ Name = 'Reply'; LifecycleEvent = 'Leaver'; Steps = @(
            @{ Name = 'Reply'; Type = 'IdLE.Step.EmitEvent'; With = @{ Message = '{{Request.Intent.Text}}' } }) }"
        $request = New-IdleRequest -LifecycleEvent 'Leaver' -Intent @{ Name = 'Anna'; Text = 'Ask {{Request.Intent.Name}}' }

        (New-IdlePlan -WorkflowPath $workflow -Request $request).Steps[0].With.Message | Should -BeExactly 'Ask {{Request.Intent.Name}}'
    }
}

Describe 'docs/use/how-to/get-an-access-token-for-entra-id.md' {
    BeforeAll {
        # The commands of Microsoft are replaced: they need a tenant.
        function Invoke-MgGraphRequest { param($Method, $Uri, $OutputType) }
        $script:Examples = @(Get-DocumentationExample -Page 'docs/use/how-to/get-an-access-token-for-entra-id.md')
        $script:CreateBroker = $script:Examples[-1]
    }

    It 'option 1 reads the token from the header, and the broker returns it' {
        Mock -CommandName 'Invoke-MgGraphRequest' -MockWith {
            $response = [System.Net.Http.HttpResponseMessage]::new()
            $response.RequestMessage = [System.Net.Http.HttpRequestMessage]::new()
            $response.RequestMessage.Headers.Authorization = [System.Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', 'user-token')
            $response
        }

        . ([scriptblock]::Create(($script:Examples | Where-Object { $_ -match 'Invoke-MgGraphRequest' })))
        . ([scriptblock]::Create($script:CreateBroker))

        $broker.AcquireAuthSession('', $null).GetNetworkCredential().Password | Should -Be 'user-token'
    }

    It 'option 2 requests the token with the secret of the app' {
        Mock -CommandName 'Get-Credential' -MockWith {
            $secret = [securestring]::new()
            $secret.AppendChar('x')
            [pscredential]::new('client', $secret)
        }
        Mock -CommandName 'Invoke-RestMethod' -MockWith { [pscustomobject]@{ access_token = "$($Body.client_id)-$($Body.client_secret)-$($Body.grant_type)" } }

        . ([scriptblock]::Create(($script:Examples | Where-Object { $_ -match 'oauth2' })))
        . ([scriptblock]::Create($script:CreateBroker))

        $broker.AcquireAuthSession('', $null).GetNetworkCredential().Password | Should -Be 'client-x-client_credentials'
    }
}

Describe 'docs/reference/providers/provider-ad.md' {
    It 'lists all attributes of EnsureAttributes with their LDAP names' {
        $text = Get-Content -Path (Join-Path -Path (Get-RepoRootPath) -ChildPath 'docs/reference/providers/provider-ad.md') -Raw
        $documented = @([regex]::Matches($text, '(?m)^\| `(\w+)` \| `(\w+)` \|') | ForEach-Object { "$($_.Groups[1].Value) = $($_.Groups[2].Value)" })

        $expected = InModuleScope 'IdLE.Provider.AD' {
            foreach ($name in (Get-IdleADAttributeContract -Operation 'EnsureAttributes').Keys | Where-Object { $_ -ne 'OtherAttributes' }) {
                "$name = $(Get-IdleADAttributeLDAPField -AttributeName $name)"
            }
        }

        $documented | Sort-Object | Should -BeExactly ($expected | Sort-Object)
    }
}

Describe 'docs/use/installation.md' {
    It 'shows all commands of the module' {
        # The test helpers load some modules of the package a second time, so this needs a clean session.
        $manifest = Join-Path -Path (Get-RepoRootPath) -ChildPath 'src/IdLE/IdLE.psd1'
        $result = Invoke-IdleIsolatedPwsh -Script "Import-Module '$manifest'; Get-Command -Module IdLE | Select-Object Name | Out-String -Width 120"

        ConvertTo-ComparableText -InputObject $result.StdOut | Should -BeExactly (Get-DocumentationOutput -Page 'docs/use/installation.md')
    }
}

Describe 'docs/reference/plan-export-format.md' {
    It 'shows exactly the output of Export-IdlePlan' {
        $page = (Get-Content -Path (Join-Path -Path (Get-RepoRootPath) -ChildPath 'docs/reference/plan-export-format.md') -Raw) -replace "`r`n", "`n"
        $example = [regex]::Match($page, '(?s)```json\n(.*?)\n```').Groups[1].Value
        $request = New-IdleRequest -LifecycleEvent 'Leaver' -CorrelationId '123e4567-e89b-12d3-a456-426614174000' -Actor 'HR system' -IdentityKeys @{
            SamAccountName = 'mpower'
        } -Intent @{ UserPrincipalName = 'max.power@example.com' }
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
