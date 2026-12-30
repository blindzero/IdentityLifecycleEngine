Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule
}

Describe 'Invoke-IdleStepEnsureAttributes (auth session routing)' {
    BeforeEach {
        $script:State = [pscustomobject]@{
            SessionAcquired    = $false
            AcquiredName       = $null
            AcquiredOptions    = $null
            ReceivedAuthSession = $null
            LegacyCallMade     = $false
        }

        $script:Broker = [pscustomobject]@{
            PSTypeName = 'Tests.AuthSessionBroker'
            State      = $script:State
        }
        $script:Broker | Add-Member -MemberType ScriptMethod -Name AcquireAuthSession -Value {
            param($Name, $Options)
            $this.State.SessionAcquired = $true
            $this.State.AcquiredName = $Name
            $this.State.AcquiredOptions = $Options
            return [PSCredential]::new('tier0admin', (ConvertTo-SecureString 'pass123' -AsPlainText -Force))
        } -Force

        $script:Provider = [pscustomobject]@{
            PSTypeName = 'Tests.MockProvider'
            State      = $script:State
        }
        $script:Provider | Add-Member -MemberType ScriptMethod -Name EnsureAttribute -Value {
            param($IdentityKey, $Name, $Value, $AuthSession)
            $this.State.ReceivedAuthSession = $AuthSession
            return [pscustomobject]@{
                PSTypeName = 'IdLE.ProviderResult'
                Changed    = $true
            }
        } -Force

        $script:Context = [pscustomobject]@{
            PSTypeName = 'IdLE.ExecutionContext'
            Providers  = @{
                Identity          = $script:Provider
                AuthSessionBroker = $script:Broker
            }
        }
        $script:Context | Add-Member -MemberType ScriptMethod -Name AcquireAuthSession -Value {
            param($Name, $Options)
            return $this.Providers.AuthSessionBroker.AcquireAuthSession($Name, $Options)
        } -Force

        $script:Handler = 'IdLE.Steps.Common\Invoke-IdleStepEnsureAttributes'

        $script:StepTemplate = [pscustomobject]@{
            PSTypeName = 'IdLE.Step'
            Name       = 'TestStep'
            Type       = 'IdLE.Step.EnsureAttributes'
            With       = @{
                IdentityKey        = 'testuser'
                Attributes         = @{ Department = 'IT' }
                AuthSessionName    = 'ActiveDirectory'
                AuthSessionOptions = @{ Role = 'Tier0' }
            }
        }
    }

    Context 'Auth session acquisition' {
        It 'acquires auth session when AuthSessionName is present' {
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $result | Should -Not -BeNullOrEmpty
            $result.PSTypeNames | Should -Contain 'IdLE.StepResult'
            $result.Status | Should -Be 'Completed'
            $script:State.SessionAcquired | Should -Be $true
            $script:State.AcquiredName | Should -Be 'ActiveDirectory'
            $script:State.AcquiredOptions.Role | Should -Be 'Tier0'
        }

        It 'does not acquire auth session when AuthSessionName is absent and provider lacks AuthSession parameter' {
            $script:Provider | Add-Member -MemberType ScriptMethod -Name EnsureAttribute -Value {
                param($IdentityKey, $Name, $Value)
                $this.State.LegacyCallMade = $true
                return [pscustomobject]@{
                    PSTypeName = 'IdLE.ProviderResult'
                    Changed    = $true
                }
            } -Force

            $step = $script:StepTemplate
            $step.With.Remove('AuthSessionName')
            $step.With.Remove('AuthSessionOptions')

            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
            $script:State.SessionAcquired | Should -Be $false
        }

        It 'passes auth session to provider when provider supports AuthSession parameter' {
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $result | Should -Not -BeNullOrEmpty
            $result.Status | Should -Be 'Completed'
            $script:State.ReceivedAuthSession | Should -Not -BeNullOrEmpty
            $script:State.ReceivedAuthSession | Should -BeOfType [PSCredential]
            $script:State.ReceivedAuthSession.UserName | Should -Be 'tier0admin'
        }

        It 'falls back to legacy signature when provider lacks AuthSession parameter' {
            $script:Provider | Add-Member -MemberType ScriptMethod -Name EnsureAttribute -Value {
                param($IdentityKey, $Name, $Value)
                $this.State.LegacyCallMade = $true
                return [pscustomobject]@{
                    PSTypeName = 'IdLE.ProviderResult'
                    Changed    = $true
                }
            } -Force

            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $result | Should -Not -BeNullOrEmpty
            $result.Status | Should -Be 'Completed'
            $script:State.LegacyCallMade | Should -Be $true
        }

        It 'throws when AuthSessionOptions is not a hashtable' {
            $step = $script:StepTemplate
            $step.With.AuthSessionOptions = 'invalid-string'

            { Invoke-IdleTestStepHandler -Context $script:Context -Step $step } |
                Should -Throw '*AuthSessionOptions*hashtable*'
        }

        It 'acquires default auth session when AuthSessionName is absent but broker exists' {
            $step = $script:StepTemplate
            $step.With.Remove('AuthSessionName')
            $step.With.Remove('AuthSessionOptions')

            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result | Should -Not -BeNullOrEmpty
            $result.Status | Should -Be 'Completed'
            $script:State.SessionAcquired | Should -Be $true
            $script:State.AcquiredName | Should -Be ''
            $script:State.AcquiredOptions | Should -BeNullOrEmpty
        }

        It 'throws when AuthSessionName is set but no broker is available' {
            $context = [pscustomobject]@{
                PSTypeName = 'IdLE.ExecutionContext'
                Providers  = @{ Identity = $script:Provider }
            }

            { Invoke-IdleTestStepHandler -Context $context -Step $script:StepTemplate } |
                Should -Throw '*AuthSessionName*cannot acquire auth sessions*'
        }
    }
}

Describe 'AuthSessionBroker requirement (Invoke-IdlePlan)' {
    BeforeAll {
        $script:WorkflowPath = New-IdleTestWorkflowFile -FileName 'broker.psd1' -Content @'
@{
  Name           = 'Broker'
  LifecycleEvent = 'Leaver'
  Steps          = @(
    @{ Name = 'Disable'; Type = 'IdLE.Step.DisableIdentity'; With = @{ IdentityKey = 'user1' } }
  )
}
'@
    }

    BeforeEach {
        # Calls has one entry per call: the received session.
        $script:Calls = [System.Collections.Generic.List[object]]::new()
        $script:DirectoryProvider = [pscustomobject]@{ Calls = $script:Calls }
        $script:DirectoryProvider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value { @('IdLE.Identity.Disable') }
        $script:DirectoryProvider | Add-Member -MemberType ScriptMethod -Name DisableIdentity -Value {
            param($IdentityKey, $AuthSession)
            $this.Calls.Add($AuthSession)
            return [pscustomobject]@{ PSTypeName = 'IdLE.ProviderResult'; Changed = $true }
        }
    }

    It 'fails the step without a broker, also if With.AuthSessionName is not set' {
        $providers = @{ Identity = $script:DirectoryProvider }
        $plan = New-IdlePlan -WorkflowPath $script:WorkflowPath -Request (New-IdleRequest -LifecycleEvent 'Leaver') -Providers $providers

        $result = Invoke-IdlePlan -Plan $plan -Providers $providers

        $result.Steps[0].Status | Should -Be 'Failed'
        $result.Steps[0].Error | Should -BeLike '*No AuthSessionBroker configured*'
        $script:Calls.Count | Should -Be 0
    }

    It 'fails the step if the broker returns $null' {
        $broker = [pscustomobject]@{}
        $broker | Add-Member -MemberType ScriptMethod -Name AcquireAuthSession -Value { param($Name, $Options) $null }
        $providers = @{ Identity = $script:DirectoryProvider; AuthSessionBroker = $broker }
        $plan = New-IdlePlan -WorkflowPath $script:WorkflowPath -Request (New-IdleRequest -LifecycleEvent 'Leaver') -Providers $providers

        $result = Invoke-IdlePlan -Plan $plan

        $result.Steps[0].Status | Should -Be 'Failed'
        $result.Steps[0].Error | Should -BeLike '*AuthSessionBroker returned $null*HostProcess*'
        $script:Calls.Count | Should -Be 0
    }

    It 'passes the session type HostProcess of <Case> to the provider' -ForEach @(
        @{ Case = 'New-IdleAuthSession'; Broker = { New-IdleAuthSession -AuthSessionType 'HostProcess' } }
        @{ Case = 'an own broker (hashtable)'; Broker = {
                [pscustomobject]@{} | Add-Member -PassThru -MemberType ScriptMethod -Name AcquireAuthSession -Value { param($Name, $Options) @{ AuthSessionType = 'HostProcess' } }
            }
        }
        @{ Case = 'an own broker (object)'; Broker = {
                [pscustomobject]@{} | Add-Member -PassThru -MemberType ScriptMethod -Name AcquireAuthSession -Value { param($Name, $Options) [pscustomobject]@{ AuthSessionType = 'HostProcess' } }
            }
        }
    ) {
        $providers = @{ Identity = $script:DirectoryProvider; AuthSessionBroker = & $Broker }
        $plan = New-IdlePlan -WorkflowPath $script:WorkflowPath -Request (New-IdleRequest -LifecycleEvent 'Leaver') -Providers $providers

        $result = Invoke-IdlePlan -Plan $plan

        $result.Steps[0].Status | Should -Be 'Completed' -Because $result.Steps[0].Error
        $script:Calls.Count | Should -Be 1
        $script:Calls[0].PSObject.TypeNames | Should -Contain 'IdLE.HostProcessAuthSession'
    }
}

Describe 'AuthSessionOptions without AuthSessionName (New-IdlePlan)' {
    BeforeAll {
        # Before, the options had no effect without a hint, so a step ran with the default session.
        function Get-PlanWarning {
            param([string] $Content)

            $path = New-IdleTestWorkflowFile -BasePath $TestDrive -FileName 'options.psd1' -Content "@{ Name = 'Options'; LifecycleEvent = 'Joiner'; $Content }"
            $providers = @{
                Identity       = New-IdleMockIdentityProvider
                ExchangeOnline = [pscustomobject]@{} | Add-Member -PassThru -MemberType ScriptMethod -Name GetCapabilities -Value { 'IdLE.Mailbox.Info.Read' }
            }
            $output = New-IdlePlan -WorkflowPath $path -Request (New-IdleTestRequest) -Providers $providers 3>&1
            @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] } | ForEach-Object { [string]$_ })
        }

        Import-IdleTestMailboxModule
    }

    It 'warns for <Name>' -ForEach @(
        @{ Name = 'a step'; Label = "Step 'Disable'"; Content = "Steps = @(@{ Name = 'Disable'; Type = 'IdLE.Step.DisableIdentity'; With = @{ IdentityKey = 'user1'; AuthSessionOptions = @{ Role = 'Tier0' } } })" }
        @{ Name = 'a context resolver'; Label = 'ContextResolvers[0]'; Content = "ContextResolvers = @(@{ Capability = 'IdLE.Identity.Read'; With = @{ IdentityKey = 'user1'; AuthSessionOptions = @{ Role = 'Tier0' } } }); Steps = @(@{ Name = 'Report'; Type = 'IdLE.Step.EmitEvent' })" }
    ) {
        $warnings = @(Get-PlanWarning -Content $Content)

        $warnings.Count | Should -Be 1
        $warnings[0] | Should -BeLike ([WildcardPattern]::Escape($Label) + '*AuthSessionOptions*no effect*AuthSessionName*')
    }

    It 'does not warn for <Name>' -ForEach @(
        @{ Name = 'a step with a name'; With = "AuthSessionName = 'AD'; AuthSessionOptions = @{ Role = 'Tier0' }"; Type = 'IdLE.Step.DisableIdentity' }
        @{ Name = 'empty options'; With = 'AuthSessionOptions = @{}'; Type = 'IdLE.Step.DisableIdentity' }
        @{ Name = 'a mailbox step, which gets its name from the provider alias'; With = "AuthSessionOptions = @{ Role = 'Tier0' }"; Type = 'IdLE.Step.Mailbox.GetInfo' }
    ) {
        Get-PlanWarning -Content "Steps = @(@{ Name = 'Step'; Type = '$Type'; With = @{ IdentityKey = 'user1'; $With } })" | Should -BeNullOrEmpty
    }
}
