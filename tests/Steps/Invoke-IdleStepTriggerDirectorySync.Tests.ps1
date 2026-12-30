Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule
}

Describe 'Invoke-IdleStepTriggerDirectorySync (DirectorySync step)' {
    BeforeEach {
        # Polling must not wait in real time.
        Mock -ModuleName 'IdLE.Steps.DirectorySync' -CommandName Start-Sleep

        # Mock directory sync provider
        $script:MockProvider = [pscustomobject]@{
            PSTypeName = 'Mock.DirectorySyncProvider'
            Name       = 'MockDirectorySyncProvider'
            PollCount  = 0
            LastPolicyType = $null
            LastComputerName = $null
        }

        $script:MockProvider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value {
            return @('IdLE.DirectorySync.Trigger', 'IdLE.DirectorySync.Status')
        } -Force

        $script:MockProvider | Add-Member -MemberType ScriptMethod -Name StartSyncCycle -Value {
            param(
                [Parameter(Mandatory)]
                [string] $PolicyType,

                [Parameter(Mandatory)]
                [string] $ComputerName,

                [Parameter(Mandatory)]
                [object] $AuthSession
            )

            $this.LastPolicyType = $PolicyType
            $this.LastComputerName = $ComputerName

            return [pscustomobject]@{
                Started = $true
                Message = "Sync cycle triggered with PolicyType: $PolicyType"
            }
        } -Force

        $script:MockProvider | Add-Member -MemberType ScriptMethod -Name GetSyncCycleState -Value {
            param(
                [Parameter(Mandatory)]
                [string] $ComputerName,

                [Parameter(Mandatory)]
                [object] $AuthSession
            )

            $this.LastComputerName = $ComputerName

            # Increment poll count and determine state
            $this.PollCount++

            $inProgress = $this.PollCount -le 1
            $state = if ($inProgress) { 'InProgress' } else { 'Idle' }

            return [pscustomobject]@{
                InProgress = $inProgress
                State      = $state
                Details    = @{}
            }
        } -Force

        # Mock auth session
        $script:MockAuthSession = [pscustomobject]@{ Name = 'MockAuthSession' }

        # Mock context
        $script:Context = [pscustomobject]@{
            PSTypeName = 'IdLE.ExecutionContext'
            Plan       = $null
            Providers  = @{ DirectorySync = $script:MockProvider }
        }

        # Add EventSink as a ScriptMethod
        $script:Context | Add-Member -NotePropertyName 'EventSink' -NotePropertyValue ([pscustomobject]@{})
        $script:Context.EventSink | Add-Member -MemberType ScriptMethod -Name WriteEvent -Value {
            param($Type, $Message, $StepName, $Data)
            # No-op for most tests
        } -Force

        $script:Context | Add-Member -MemberType ScriptMethod -Name AcquireAuthSession -Value {
            param(
                [Parameter(Mandatory)]
                [string] $Name,

                [Parameter()]
                [AllowNull()]
                [hashtable] $Options
            )

            return $script:MockAuthSession
        } -Force

        $script:StepTemplate = [pscustomobject]@{
            Name = 'Trigger sync'
            Type = 'IdLE.Step.TriggerDirectorySync'
            With = @{
                AuthSessionName = 'EntraConnect'
                ComputerName    = 'ad-sync1.corp.local'
                PolicyType      = 'Delta'
                Provider        = 'DirectorySync'
            }
        }

        $script:SetPermissiveStartSyncCycle = {
            $script:MockProvider | Add-Member -MemberType ScriptMethod -Name StartSyncCycle -Value {
                param([AllowNull()][object] $PolicyType, [AllowNull()][object] $ComputerName, [object] $AuthSession)
                return [pscustomobject]@{ Started = $true }
            } -Force
        }
    }

    Context 'Input validation' {
        It 'accepts a missing With (all inputs are optional)' {
            $step = [pscustomobject]@{
                Name = 'Trigger sync'
                Type = 'IdLE.Step.TriggerDirectorySync'
            }
            & $script:SetPermissiveStartSyncCycle

            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
        }

        It 'passes With.PolicyType = Initial through to the provider path' {
            $step = $script:StepTemplate
            $step.With.PolicyType = 'Initial'

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
        }

        It 'throws error when provider rejects invalid With.PolicyType value' {
            $step = $script:StepTemplate
            $step.With.PolicyType = 'Invalid'
            $script:MockProvider | Add-Member -MemberType ScriptMethod -Name StartSyncCycle -Value {
                param(
                    [Parameter(Mandatory)]
                    [ValidateSet('Delta', 'Initial')]
                    [string] $PolicyType,
                    [Parameter(Mandatory)]
                    [string] $ComputerName,
                    [Parameter(Mandatory)]
                    [object] $AuthSession
                )
                return [pscustomobject]@{ Started = $true }
            } -Force

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            $thrown = $null
            try {
                $null = Invoke-IdleTestStepHandler -Context $script:Context -Step $step
            }
            catch {
                $thrown = $_
            }

            # Assert on exception types instead of the 'Exception calling ...' text: PowerShell localizes it.
            $thrown | Should -Not -BeNullOrEmpty
            $thrown.Exception | Should -BeOfType ([System.Management.Automation.MethodInvocationException])
            $thrown.Exception.InnerException | Should -BeOfType ([System.Management.Automation.ValidationMetadataException])
            $thrown.Exception.Message | Should -Match 'Invalid'
            $thrown.Exception.Message | Should -Not -Match 'TriggerDirectorySync: With.PolicyType'
        }

        It 'does not enforce With.ComputerName whitespace validation at step level' {
            $step = $script:StepTemplate
            $step.With.ComputerName = '   '
            & $script:SetPermissiveStartSyncCycle

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
        }

        It 'rejects non-string PolicyType and ComputerName at plan time (WithKeyTypeMismatch)' {
            $step = $script:StepTemplate
            $step.With.PolicyType = 123

            { Invoke-IdleTestStepHandler -Context $script:Context -Step $step } | Should -Throw '*WithKeyTypeMismatch*With.PolicyType must be a String*'
        }

        It 'throws when TimeoutSeconds is invalid' {
            $step = $script:StepTemplate
            $step.With.TimeoutSeconds = -1

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            { Invoke-IdleTestStepHandler -Context $script:Context -Step $step } | Should -Throw -ErrorId * -ExpectedMessage '*TimeoutSeconds*'
        }

        It 'throws when PollIntervalSeconds is invalid' {
            $step = $script:StepTemplate
            $step.With.PollIntervalSeconds = 0

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            { Invoke-IdleTestStepHandler -Context $script:Context -Step $step } | Should -Throw -ErrorId * -ExpectedMessage '*PollIntervalSeconds*'
        }
    }

    Context 'Trigger without wait' {
        It 'triggers sync cycle and completes immediately' {
            $step = $script:StepTemplate
            $step.With.Wait = $false

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
            $result.Changed | Should -BeTrue
            $result.Error | Should -BeNullOrEmpty
            $script:MockProvider.LastComputerName | Should -Be 'ad-sync1.corp.local'
        }

        It 'defaults to not waiting when Wait is not specified' {
            $step = $script:StepTemplate

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
        }
    }

    Context 'Trigger with wait' {
        It 'triggers and waits for completion' {
            $step = $script:StepTemplate
            $step.With.Wait = $true
            $step.With.PollIntervalSeconds = 1

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $result.Status | Should -Be 'Completed'
            $result.Changed | Should -BeTrue
        }

        It 'throws timeout error when sync does not complete in time' {
            # Mock provider that never completes
            $script:MockProvider | Add-Member -MemberType ScriptMethod -Name GetSyncCycleState -Value {
                param([string] $ComputerName, [object] $AuthSession)
                return [pscustomobject]@{
                    InProgress = $true
                    State      = 'InProgress'
                    Details    = @{}
                }
            } -Force

            $step = $script:StepTemplate
            $step.With.Wait = $true
            $step.With.TimeoutSeconds = 1
            $step.With.PollIntervalSeconds = 1
            $script:Context.EventSink = New-IdleTestEventSink

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            { Invoke-IdleTestStepHandler -Context $script:Context -Step $step } | Should -Throw -ErrorId * -ExpectedMessage '*Timeout*'

            # Before, a timeout wrote this event twice.
            $failed = @($script:Context.EventSink.Events | Where-Object Type -EQ 'IdLE.Step.DirectorySync.Failed')
            $failed.Count | Should -Be 1
            $failed[0].Level | Should -Be 'Error'
            $failed[0].Data.TimeoutSeconds | Should -Be 1
            $failed[0].Data.LastKnownState | Should -Be 'InProgress'
            $failed[0].Data.Error | Should -BeLike '*Timeout*'
        }

        It 'counts the time until the start for TimeoutSeconds' {
            $script:MockProvider | Add-Member -MemberType ScriptMethod -Name StartSyncCycle -Value {
                param($PolicyType, $ComputerName, $AuthSession)
                [System.Threading.Thread]::Sleep(1200)
                [pscustomobject]@{ Started = $true }
            } -Force
            $step = $script:StepTemplate
            $step.With.Wait = $true
            $step.With.TimeoutSeconds = 1

            { Invoke-IdleTestStepHandler -Context $script:Context -Step $step } | Should -Throw -ExpectedMessage '*Timeout*'
        }

        It 'polls provider state multiple times' {
            # Use the provider's PollCount property which is already initialized
            $script:MockProvider.PollCount = 0
            $script:MockProvider | Add-Member -MemberType ScriptMethod -Name GetSyncCycleState -Value {
                param([string] $ComputerName, [object] $AuthSession)
                $this.PollCount++
                $inProgress = $this.PollCount -le 2
                return [pscustomobject]@{
                    InProgress = $inProgress
                    State      = if ($inProgress) { 'InProgress' } else { 'Idle' }
                    Details    = @{}
                }
            } -Force

            $step = $script:StepTemplate
            $step.With.Wait = $true
            $step.With.PollIntervalSeconds = 1

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            $result = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $script:MockProvider.PollCount | Should -BeGreaterThan 1
        }
    }

    Context 'Provider interaction' {
        It 'throws when provider does not implement StartSyncCycle' {
            $badProvider = [pscustomobject]@{ Name = 'BadProvider' }
            $script:Context.Providers['DirectorySync'] = $badProvider

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            { Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate } | Should -Throw -ErrorId * -ExpectedMessage '*StartSyncCycle*'
        }
    }

    Context 'Event emission' {
        It 'emits IdLE.Step.DirectorySync.Triggered event' {
            $capturedEvents = [System.Collections.ArrayList]::new()
            $script:Context.EventSink = [pscustomobject]@{}
            $script:Context.EventSink | Add-Member -MemberType ScriptMethod -Name WriteEvent -Value {
                param($Type, $Message, $StepName, $Data)
                $null = $capturedEvents.Add(@{ Type = $Type; Message = $Message; StepName = $StepName; Data = $Data })
            } -Force

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            $null = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $capturedEvents.Type | Should -Contain 'IdLE.Step.DirectorySync.Triggered'
        }

        It 'emits readable trigger message when With.PolicyType is omitted' {
            $capturedEvents = [System.Collections.ArrayList]::new()
            $script:Context.EventSink = [pscustomobject]@{}
            $script:Context.EventSink | Add-Member -MemberType ScriptMethod -Name WriteEvent -Value {
                param($Type, $Message, $StepName, $Data)
                $null = $capturedEvents.Add(@{ Type = $Type; Message = $Message; StepName = $StepName; Data = $Data })
            } -Force

            $step = $script:StepTemplate
            $step.With.Remove('PolicyType')
            & $script:SetPermissiveStartSyncCycle

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            $null = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $triggerEvent = $capturedEvents | Where-Object { $_.Type -eq 'IdLE.Step.DirectorySync.Triggered' } | Select-Object -First 1
            $triggerEvent.Message | Should -Be 'Triggering directory sync cycle'
        }


        It 'emits IdLE.Step.DirectorySync.Completed event' {
            $capturedEvents = [System.Collections.ArrayList]::new()
            $script:Context.EventSink = [pscustomobject]@{}
            $script:Context.EventSink | Add-Member -MemberType ScriptMethod -Name WriteEvent -Value {
                param($Type, $Message, $StepName, $Data)
                $null = $capturedEvents.Add(@{ Type = $Type; Message = $Message; StepName = $StepName; Data = $Data })
            } -Force

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            $null = Invoke-IdleTestStepHandler -Context $script:Context -Step $script:StepTemplate

            $capturedEvents.Type | Should -Contain 'IdLE.Step.DirectorySync.Completed'
        }

        It 'emits IdLE.Step.DirectorySync.Waiting event when waiting' {
            $capturedEvents = [System.Collections.ArrayList]::new()
            $script:Context.EventSink = [pscustomobject]@{}
            $script:Context.EventSink | Add-Member -MemberType ScriptMethod -Name WriteEvent -Value {
                param($Type, $Message, $StepName, $Data)
                $null = $capturedEvents.Add(@{ Type = $Type; Message = $Message; StepName = $StepName; Data = $Data })
            } -Force

            $step = $script:StepTemplate
            $step.With.Wait = $true
            $step.With.PollIntervalSeconds = 1

            $handler = 'IdLE.Steps.DirectorySync\Invoke-IdleStepTriggerDirectorySync'
            $null = Invoke-IdleTestStepHandler -Context $script:Context -Step $step

            $capturedEvents.Type | Should -Contain 'IdLE.Step.DirectorySync.Waiting'
        }
    }
}
