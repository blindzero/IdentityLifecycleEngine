Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule

    # Runs a complete workflow with the real provider. Only the adapter, the access to the target system, is replaced.
    function Invoke-CreateIdentityWorkflow {
        param([string] $ProviderName, [string] $Attributes, [switch] $Exists)

        $adapter = [pscustomobject]@{ Exists = [bool]$Exists; Password = $null }
        $adapter | Add-Member -MemberType ScriptMethod -Name GetUserByUpn -Value {
            param($Upn, $AccessToken)
            if ($this.Exists) { @{ id = [guid]::NewGuid().ToString(); ObjectGuid = [guid]::NewGuid(); userPrincipalName = $Upn } }
        }

        $adapter | Add-Member -MemberType ScriptMethod -Name GetUserByMail -Value { param($Mail, $AccessToken) $null }

        if ($ProviderName -eq 'AD') {
            $adapter | Add-Member -MemberType ScriptMethod -Name NewUser -Value {
                param($IdentityKey, $Attributes, $Enabled)
                $user = [pscustomobject]@{ ObjectGuid = [guid]::NewGuid() }
                if (-not $Attributes.ContainsKey('AccountPasswordAsPlainText')) {
                    $this.Password = 'Generated-1-Password'
                    $secure = ConvertTo-SecureString -String $this.Password -AsPlainText -Force
                    $user | Add-Member -MemberType NoteProperty -Name '_GeneratedPasswordInfo' -Value ([pscustomobject]@{
                            PlainText = $this.Password; ProtectedString = ConvertFrom-SecureString -SecureString $secure; UsedPolicy = 'Fallback'
                        })
                }
                $user
            }
            $provider = New-IdleADIdentityProvider -Adapter $adapter -WarningAction SilentlyContinue
            # With a session, the provider creates its own adapter for the credential.
            $broker = [pscustomobject]@{}
            $broker | Add-Member -MemberType ScriptMethod -Name AcquireAuthSession -Value { param($Name, $Options) $null }
        }
        else {
            $adapter | Add-Member -MemberType ScriptMethod -Name CreateUser -Value {
                param($Payload, $AccessToken)
                $this.Password = $Payload.passwordProfile.password
            }
            $provider = New-IdleEntraIDIdentityProvider -Adapter $adapter
            $broker = New-IdleAuthSession -DefaultAuthSession 'token' -AuthSessionType 'OAuth'
        }

        $workflow = New-IdleTestWorkflowFile -FileName 'create.psd1' -Content "@{ Name = 'Create'; LifecycleEvent = 'Joiner'; Steps = @(
            @{ Name = 'Create'; Type = 'IdLE.Step.CreateIdentity'; With = @{ IdentityKey = 'mpower@contoso.com'; Attributes = @{ $Attributes } } }) }"
        $providers = @{ Identity = $provider; AuthSessionBroker = $broker }
        $plan = New-IdlePlan -WorkflowPath $workflow -Request (New-IdleRequest -LifecycleEvent 'Joiner') -Providers $providers

        $sink = [pscustomobject]@{ Events = [System.Collections.Generic.List[object]]::new() }
        $sink | Add-Member -MemberType ScriptMethod -Name WriteEvent -Value { param($Event) $this.Events.Add($Event) }

        $result = Invoke-IdlePlan -Plan $plan -EventSink $sink
        $result.Status | Should -Be 'Completed' -Because $result.Steps[0].Error
        return @{ Step = $result.Steps[0]; Result = $result; Sink = $sink; Password = $adapter.Password }
    }
}

Describe 'Invoke-IdleStepCreateIdentity (built-in step)' {
    Context 'Provider <ProviderName>' -ForEach @(
        @{ ProviderName = 'AD'; OwnPassword = "AccountPasswordAsPlainText = 'Own-1-Password'" }
        @{ ProviderName = 'EntraID'; OwnPassword = "PasswordProfile = @{ password = 'Own-1-Password' }" }
    ) {
        It 'returns a generated password only as a protected string' {
            $run = Invoke-CreateIdentityWorkflow -ProviderName $ProviderName

            $run.Step.Changed | Should -BeTrue
            $run.Step.Data.PasswordGenerated | Should -BeTrue
            $run.Step.Data.Keys | Should -Not -Contain 'GeneratedAccountPasswordPlainText'
            $password = ConvertTo-SecureString -String $run.Step.Data.GeneratedAccountPasswordProtected
            ConvertFrom-SecureString -SecureString $password -AsPlainText | Should -Be $run.Password
        }

        It 'also returns the plain text with AllowPlainTextPasswordOutput' {
            $run = Invoke-CreateIdentityWorkflow -ProviderName $ProviderName -Attributes 'AllowPlainTextPasswordOutput = $true'

            $run.Password | Should -Not -BeNullOrEmpty
            $run.Step.Data.GeneratedAccountPasswordPlainText | Should -Be $run.Password
        }

        It 'does not write the password to the events' {
            $run = Invoke-CreateIdentityWorkflow -ProviderName $ProviderName -Attributes 'AllowPlainTextPasswordOutput = $true'

            $run.Sink.Events.Count | Should -BeGreaterThan 0
            foreach ($events in $run.Result.Events, $run.Sink.Events) {
                $text = $events | ConvertTo-Json -Depth 10
                $text | Should -Not -Match ([regex]::Escape($run.Password))
                $text | Should -Not -Match ([regex]::Escape($run.Step.Data.GeneratedAccountPasswordProtected))
            }
        }

        It 'returns no data if the workflow sets the password' {
            $run = Invoke-CreateIdentityWorkflow -ProviderName $ProviderName -Attributes $OwnPassword

            $run.Step.Changed | Should -BeTrue
            $run.Step.Data | Should -BeNullOrEmpty
        }

        It 'returns no data if the account already exists' {
            $run = Invoke-CreateIdentityWorkflow -ProviderName $ProviderName -Exists

            $run.Step.Changed | Should -BeFalse
            $run.Step.Data | Should -BeNullOrEmpty
        }
    }
}
