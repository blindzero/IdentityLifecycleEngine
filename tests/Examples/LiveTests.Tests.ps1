Set-StrictMode -Version Latest

BeforeDiscovery {
    $liveWorkflows = @(Get-ChildItem -Path (Join-Path -Path $PSScriptRoot -ChildPath '../Live/workflows') -Filter '*.psd1' -File |
            ForEach-Object { @{ FileName = $_.Name } })
}

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule
    Import-IdleTestMailboxModule

    $livePath = Join-Path -Path (Get-RepoRootPath) -ChildPath 'tests/Live'
    $runner = Join-Path -Path $livePath -ChildPath 'Invoke-IdleLiveTest.ps1'
}

# These tests keep the live test material usable. They never connect to a real system.
Describe 'Live test workflows' {
    BeforeAll {
        $capabilities = InModuleScope 'IdLE.Core' { (Get-IdleReservedNamespaces).Capability.Defined }
        $stubProvider = [pscustomobject]@{ Capabilities = $capabilities }
        $stubProvider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value { return $this.Capabilities }
        $stubProviders = @{ Identity = $stubProvider; ExchangeOnline = $stubProvider; DirectorySync = $stubProvider }

        # Only the keys that tests/Live/README.md documents, so a missing key in the documentation fails the test.
        $readme = Get-Content -Path (Join-Path -Path $livePath -ChildPath 'README.md') -Raw
        $documentedKeys = @{}
        foreach ($row in [regex]::Matches($readme, '(?m)^\| `(?<Prefix>[a-z]+)-\*` \| (?<Keys>.+) \|\s*$')) {
            $keys = [regex]::Matches($row.Groups['Keys'].Value, '`(\w+)`') | ForEach-Object { $_.Groups[1].Value }
            $documentedKeys[$row.Groups['Prefix'].Value] = @($keys)
        }
    }

    It '<FileName> is valid and can be planned with the documented request values' -ForEach $liveWorkflows {
        $path = Join-Path -Path $livePath -ChildPath "workflows/$FileName"
        $intent = @{}
        foreach ($key in $documentedKeys[($FileName -split '-')[0]]) { $intent[$key] = "value of $key" }
        $workflow = Test-IdleWorkflow -WorkflowPath $path
        $request = New-IdleTestRequest -LifecycleEvent $workflow.LifecycleEvent -Intent $intent

        $plan = New-IdlePlan -WorkflowPath $path -Request $request -Providers $stubProviders

        @($plan.Steps | Where-Object { $_.Status -ne 'Planned' }) | Should -BeNullOrEmpty
    }

    It '<FileName> is part of the results template' -ForEach $liveWorkflows {
        $template = Get-Content -Path (Join-Path -Path $livePath -ChildPath 'results-template.md') -Raw

        $template.Contains('`{0}`' -f [System.IO.Path]::GetFileNameWithoutExtension($FileName)) | Should -BeTrue
    }
}

Describe 'Invoke-IdleLiveTest.ps1' {
    BeforeAll {
        $workflowPath = New-IdleTestWorkflowFile -BasePath $TestDrive -FileName 'live-sample.psd1' -Content @'
@{
  Name           = 'Live sample'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{ Name = 'Attributes'; Type = 'IdLE.Step.EnsureAttributes'; With = @{ IdentityKey = 'user1'; Attributes = @{ Department = '{{Request.Intent.Department}}' } } }
    @{ Name = 'Emit'; Type = 'IdLE.Step.EmitEvent'; With = @{ Message = 'done' } }
  )
}
'@
        $failurePath = New-IdleTestWorkflowFile -BasePath $TestDrive -FileName 'live-failure.psd1' -Content @'
@{
  Name           = 'Live failure'
  LifecycleEvent = 'Joiner'
  Steps          = @( @{ Name = 'Fail'; Type = 'IdLE.Step.DisableIdentity'; With = @{ IdentityKey = 'missing' } } )
  OnFailureSteps = @( @{ Name = 'ReportFailure'; Type = 'IdLE.Step.EmitEvent'; With = @{ Message = 'OnFailureSteps ran' } } )
}
'@
        $output = Join-Path -Path $TestDrive -ChildPath 'live-output'

        function New-FailingProvider {
            $provider = [pscustomobject]@{ Name = 'Failing' }
            $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value { return @('IdLE.Identity.Disable') }
            $provider | Add-Member -MemberType ScriptMethod -Name DisableIdentity -Value { param($IdentityKey) throw "Identity '$IdentityKey' not found." }
            return $provider
        }
    }

    It 'passes when the second run reports no changes, and writes the outputs' {
        $result = & $runner -WorkflowPath $workflowPath -Intent @{ Department = 'IT' } -Providers @{ Identity = New-IdleMockIdentityProvider } -OutputDirectory $output -Confirm:$false

        $result.Findings | Should -BeNullOrEmpty
        $result.Passed | Should -BeTrue
        $result.Runs[0].Steps[0].Changed | Should -BeTrue
        $result.Runs[1].Steps[0].Changed | Should -BeFalse
        foreach ($name in 'plan', 'events', 'result') {
            Join-Path -Path $output -ChildPath "live-sample-run2-$name.json" | Should -Exist
        }
    }

    It 'reports a step that changes something in the second run' {
        $provider = [pscustomobject]@{ Name = 'NotIdempotent' }
        $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value { return @('IdLE.Identity.Attribute.Ensure') }
        $provider | Add-Member -MemberType ScriptMethod -Name EnsureAttribute -Value { param($IdentityKey, $Name, $Value) return [pscustomobject]@{ Changed = $true } }

        $result = & $runner -WorkflowPath $workflowPath -Intent @{ Department = 'IT' } -Providers @{ Identity = $provider } -OutputDirectory $output -Confirm:$false

        $result.Passed | Should -BeFalse
        $result.Findings | Should -BeLike "Run 2: step 'Attributes'*reported a change."
    }

    It 'reports secret values in the output' {
        $secret = [securestring]::new()
        foreach ($char in 'Top"Secret'.ToCharArray()) { $secret.AppendChar($char) }

        $result = & $runner -WorkflowPath $workflowPath -Intent @{ Department = 'Top"Secret' } -Providers @{ Identity = New-IdleMockIdentityProvider } -OutputDirectory $output -Secret $secret -Confirm:$false

        $result.Passed | Should -BeFalse
        $result.Findings | Should -Contain 'Run 1: the plan output contains a secret value.'
    }

    It 'expects a failed run and OnFailureSteps with -ExpectFailure' {
        $failed = & $runner -WorkflowPath $failurePath -Intent @{} -Providers @{ Identity = New-FailingProvider } -OutputDirectory $output -ExpectFailure -Confirm:$false
        $completed = & $runner -WorkflowPath $workflowPath -Intent @{ Department = 'IT' } -Providers @{ Identity = New-IdleMockIdentityProvider } -OutputDirectory $output -ExpectFailure -Confirm:$false

        $failed.Findings | Should -BeNullOrEmpty
        $failed.Runs.Count | Should -Be 1
        $completed.Passed | Should -BeFalse
    }

    It 'does nothing with -WhatIf' {
        $target = Join-Path -Path $TestDrive -ChildPath 'whatif'

        & $runner -WorkflowPath $workflowPath -Intent @{} -Providers @{} -OutputDirectory $target -WhatIf | Should -BeNullOrEmpty

        $target | Should -Not -Exist
    }
}
