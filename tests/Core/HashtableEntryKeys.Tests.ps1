Set-StrictMode -Version Latest

BeforeDiscovery {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule
}

# For a hashtable with an entry named Keys, $hashtable.Keys returns the value of this entry and not the list of the keys.
# Functions that read data of a request or workflow must use $hashtable.PSBase.Keys.
Describe 'Data with an entry named Keys (regression)' {
    InModuleScope 'IdLE.Core' {
        It 'finds a ScriptBlock in another entry' {
            { Assert-IdleNoScriptBlock -InputObject @{ Keys = 'a'; Other = { 'code' } } -Path 'Intent' } | Should -Throw '*Intent.Other*'
        }

        It 'finds a credential in another entry' {
            $credential = [pscredential]::new('user', (ConvertTo-SecureString -String 'x' -AsPlainText -Force))

            { Assert-IdleNoCredentialObject -InputObject @{ Keys = 'a'; Other = $credential } -Path 'State' } | Should -Throw '*State.Other*'
        }

        It 'keeps and redacts the other entries: <Name>' -ForEach @(
            @{ Name = 'copy'; Action = { param($Value) Copy-IdleDataObject -Value $Value }; Token = 'abc' }
            @{ Name = 'redacted copy'; Action = { param($Value) Copy-IdleRedactedObject -Value $Value }; Token = '[REDACTED]' }
            @{ Name = 'templates'; Action = { param($Value) Resolve-IdleWorkflowTemplates -Value $Value -Request ([pscustomobject]@{}) -StepName 'Step' }; Token = 'abc' }
        ) {
            $result = & $Action @{ Keys = 'a'; Token = 'abc' }

            @($result.PSBase.Keys | Sort-Object) | Should -Be @('Keys', 'Token')
            $result['Keys'] | Should -Be 'a'
            $result['Token'] | Should -Be $Token
        }

        It 'reports it as an unknown key of a condition: <Name>' -ForEach @(
            @{ Name = 'node'; Condition = @{ Equals = @{ Path = 'a'; Value = 1 }; Keys = 'Equals' } }
            @{ Name = 'operator'; Condition = @{ Equals = @{ Path = 'a'; Value = 1; Keys = 'Path' } } }
        ) {
            $errors = Test-IdleConditionSchema -Condition $Condition

            $errors.Count | Should -Be 1
            $errors[0] | Should -BeLike "*Unknown key 'Keys'*"
        }

        It 'accepts it as the name of a retry profile, and checks the other profiles' {
            { Assert-IdleExecutionOptions -ExecutionOptions @{ RetryProfiles = @{ Keys = @{ MaxAttempts = 2 } } } } | Should -Not -Throw
            { Assert-IdleExecutionOptions -ExecutionOptions @{ RetryProfiles = @{ Keys = @{ MaxAttempts = 2 }; Slow = @{ MaxAttempts = 99 } } } } | Should -Throw "*'Slow'*"
        }

        It 'reports it as an unknown key of a workflow, a step and a context resolver' {
            $workflow = @{ Name = 'W'; LifecycleEvent = 'Joiner'; Keys = 1; Steps = @(@{ Name = 'A'; Type = 'T'; Keys = 1 }); ContextResolvers = @(@{ Capability = 'C'; Keys = 1 }) }

            $errors = @(Test-IdleWorkflowSchema -Workflow $workflow)

            @($errors | Where-Object { $_ -like "Unknown*key 'Keys'*" }).Count | Should -Be 3
        }
    }
}
