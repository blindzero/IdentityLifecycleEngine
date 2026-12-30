Set-StrictMode -Version Latest

BeforeDiscovery {
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\_testHelpers.ps1')
    Import-IdleTestModule

    # $PSScriptRoot = ...\tests\Providers
    # repo root     = parent of ...\tests
    $testsRoot = Split-Path -Path $PSScriptRoot -Parent
    $repoRoot  = Split-Path -Path $testsRoot -Parent

    $capabilitiesContractPath = Join-Path -Path $repoRoot -ChildPath 'tests\ProviderContracts\ProviderCapabilities.Contract.ps1'
    if (-not (Test-Path -LiteralPath $capabilitiesContractPath -PathType Leaf)) {
        throw "Provider capabilities contract not found at: $capabilitiesContractPath"
    }
    . $capabilitiesContractPath

    $computerNameCredentialContractPath = Join-Path -Path $repoRoot -ChildPath 'tests\ProviderContracts\DirectorySyncProviderComputerNameCredential.Contract.ps1'
    if (-not (Test-Path -LiteralPath $computerNameCredentialContractPath -PathType Leaf)) {
        throw "Directory sync provider ComputerName+Credential contract not found at: $computerNameCredentialContractPath"
    }
    . $computerNameCredentialContractPath
}

Describe 'Entra Connect directory sync provider contracts' {
    Invoke-IdleProviderCapabilitiesContractTests -ProviderFactory { New-IdleEntraConnectDirectorySyncProvider }
    Invoke-IdleDirectorySyncProviderComputerNameCredentialContractTests -ProviderFactory { New-IdleEntraConnectDirectorySyncProvider }

    Context 'Directory sync provider methods' {
        BeforeEach {
            $script:Provider = New-IdleEntraConnectDirectorySyncProvider
            $script:ComputerName = 'ad-sync1.corp.local'
            $script:MockCredential = [PSCredential]::new(
                'contoso\syncadmin',
                (ConvertTo-SecureString -String 'P@ssw0rd!' -AsPlainText -Force)
            )
            $script:MockSession = [pscustomobject]@{ Id = 1 }
            $script:Provider | Add-Member -NotePropertyName LastComputerName -NotePropertyValue $null -Force
            $script:Provider | Add-Member -NotePropertyName LastCredential -NotePropertyValue $null -Force
            $script:Provider | Add-Member -NotePropertyName RemovedSession -NotePropertyValue $null -Force

            $script:Provider | Add-Member -MemberType ScriptMethod -Name NewRemoteSession -Value {
                param([string] $ComputerName, [pscredential] $Credential)
                $this.LastComputerName = $ComputerName
                $this.LastCredential = $Credential
                return $script:MockSession
            } -Force

            $script:Provider | Add-Member -MemberType ScriptMethod -Name InvokeRemoteCommand -Value {
                param([object] $Session, [scriptblock] $ScriptBlock, [object[]] $ArgumentList)
                if ("$ScriptBlock" -match 'Start-ADSyncSyncCycle') { return $true }
                return [pscustomobject]@{
                    SyncCycleInProgress       = $false
                    AllowedSyncCycleInterval  = '00:30:00'
                    NextSyncCyclePolicyType   = 'Delta'
                }
            } -Force

            $script:Provider | Add-Member -MemberType ScriptMethod -Name RemoveRemoteSession -Value {
                param([object] $Session)
                $this.RemovedSession = $Session
            } -Force
        }

        It 'Exposes StartSyncCycle method' {
            $script:Provider.PSObject.Methods.Name | Should -Contain 'StartSyncCycle'
        }

        It 'StartSyncCycle accepts PolicyType, ComputerName, and AuthSession parameters' {
            $result = $script:Provider.StartSyncCycle('Delta', $script:ComputerName, $script:MockCredential)

            $result | Should -Not -BeNullOrEmpty
            $result.PSObject.Properties.Name | Should -Contain 'Started'
            $result.PSObject.Properties.Name | Should -Contain 'Message'
            $script:Provider.LastComputerName | Should -Be $script:ComputerName
            $script:Provider.LastCredential | Should -Be $script:MockCredential
            $script:Provider.RemovedSession | Should -Be $script:MockSession
        }

        It 'StartSyncCycle validates PolicyType' {
            { $script:Provider.StartSyncCycle('Invalid', $script:ComputerName, $script:MockCredential) } | Should -Throw
        }

        It 'StartSyncCycle validates ComputerName' {
            { $script:Provider.StartSyncCycle('Delta', '', $script:MockCredential) } | Should -Throw -ErrorId * -ExpectedMessage '*ComputerName*'
        }

        It 'StartSyncCycle validates AuthSession is PSCredential' {
            $badSession = [pscustomobject]@{ Name = 'BadSession' }
            { $script:Provider.StartSyncCycle('Delta', $script:ComputerName, $badSession) } | Should -Throw -ErrorId * -ExpectedMessage '*PSCredential*'
        }

        It 'StartSyncCycle always closes remoting session' {
            $script:Provider | Add-Member -MemberType ScriptMethod -Name InvokeRemoteCommand -Value {
                param([object] $Session, [scriptblock] $ScriptBlock, [object[]] $ArgumentList)
                throw 'remote failure'
            } -Force

            { $script:Provider.StartSyncCycle('Delta', $script:ComputerName, $script:MockCredential) } | Should -Throw
            $script:Provider.RemovedSession | Should -Be $script:MockSession
        }

        It 'Exposes GetSyncCycleState method' {
            $script:Provider.PSObject.Methods.Name | Should -Contain 'GetSyncCycleState'
        }

        It 'GetSyncCycleState accepts ComputerName and AuthSession parameters' {
            $result = $script:Provider.GetSyncCycleState($script:ComputerName, $script:MockCredential)

            $result | Should -Not -BeNullOrEmpty
            $result.PSObject.Properties.Name | Should -Contain 'InProgress'
            $result.PSObject.Properties.Name | Should -Contain 'State'
            $result.PSObject.Properties.Name | Should -Contain 'Details'
            $script:Provider.LastComputerName | Should -Be $script:ComputerName
            $script:Provider.LastCredential | Should -Be $script:MockCredential
            $script:Provider.RemovedSession | Should -Be $script:MockSession
        }

        It 'GetSyncCycleState returns correct InProgress value' {
            $result = $script:Provider.GetSyncCycleState($script:ComputerName, $script:MockCredential)

            $result.InProgress | Should -BeOfType [bool]
        }

        It 'GetSyncCycleState validates ComputerName' {
            { $script:Provider.GetSyncCycleState('', $script:MockCredential) } | Should -Throw -ErrorId * -ExpectedMessage '*ComputerName*'
        }

        It 'GetSyncCycleState validates ComputerName whitespace' {
            { $script:Provider.GetSyncCycleState('   ', $script:MockCredential) } | Should -Throw -ErrorId * -ExpectedMessage '*ComputerName*'
        }

        It 'GetSyncCycleState validates AuthSession is PSCredential' {
            $badSession = [pscustomobject]@{ Name = 'BadSession' }
            { $script:Provider.GetSyncCycleState($script:ComputerName, $badSession) } | Should -Throw -ErrorId * -ExpectedMessage '*PSCredential*'
        }

        It 'GetSyncCycleState always closes remoting session' {
            $script:Provider | Add-Member -MemberType ScriptMethod -Name InvokeRemoteCommand -Value {
                param([object] $Session, [scriptblock] $ScriptBlock, [object[]] $ArgumentList)
                throw 'remote failure'
            } -Force

            { $script:Provider.GetSyncCycleState($script:ComputerName, $script:MockCredential) } | Should -Throw
            $script:Provider.RemovedSession | Should -Be $script:MockSession
        }
    }

    Context 'Scripts on the Entra Connect server (regression)' {
        BeforeAll {
            . (Join-Path -Path $PSScriptRoot -ChildPath '..\_testHelpers.ps1')

            # A module with the name and the commands of the real one. The cycle starts some checks after the command returned.
            $modulePath = Join-Path -Path $TestDrive -ChildPath 'ADSync'
            $null = New-Item -ItemType Directory -Path $modulePath
            Set-Content -Path (Join-Path -Path $modulePath -ChildPath 'ADSync.psm1') -Value @'
$script:States = [System.Collections.Generic.Queue[object]]::new()
$script:Started = 0
function Set-TestSyncState { param([object[]] $State) $script:Started = 0; $script:States.Clear(); foreach ($s in $State) { $script:States.Enqueue($s) } }
function Get-TestSyncStart { $script:Started }
function Start-ADSyncSyncCycle {
    [CmdletBinding()] param($PolicyType)
    # The real command refuses a second cycle.
    if ($script:States.Peek() -eq $true) { throw 'A synchronization is already in progress.' }
    $script:Started++
    [pscustomobject]@{ Result = 'Success' }
}
function Get-ADSyncScheduler {
    [CmdletBinding()] param()
    # The last state stays.
    $state = if ($script:States.Count -gt 1) { $script:States.Dequeue() } else { $script:States.Peek() }
    if ($state -is [bool]) { [pscustomobject]@{ SyncCycleInProgress = $state; NextSyncCyclePolicyType = 'Delta' } } elseif ($state -eq 'nothing') { } else { [pscustomobject]@{ Other = $state } }
}
'@
            $script:OldModulePath = $env:PSModulePath
            $env:PSModulePath = "$TestDrive$([System.IO.Path]::PathSeparator)$env:PSModulePath"
            Import-Module -Name ADSync -Global
            $script:Credential = [pscredential]::new('sync', [securestring]::new())
        }

        AfterAll {
            Remove-Module -Name ADSync -Force
            $env:PSModulePath = $script:OldModulePath
        }

        BeforeEach {
            $script:Provider = New-IdleEntraConnectDirectorySyncProvider
            $script:Provider | Add-Member -MemberType ScriptMethod -Name NewRemoteSession -Value { param($ComputerName, $Credential) 'session' } -Force
            $script:Provider | Add-Member -MemberType ScriptMethod -Name RemoveRemoteSession -Value { param($Session) } -Force
            $script:Provider | Add-Member -MemberType ScriptMethod -Name InvokeRemoteCommand -Value {
                param([object] $Session, [scriptblock] $ScriptBlock, [object[]] $ArgumentList)
                & $ScriptBlock @ArgumentList
            } -Force
        }

        It 'StartSyncCycle returns when the cycle is in progress' {
            Set-TestSyncState -State $false, $false, $true

            $script:Provider.StartSyncCycle('Delta', 'sync01', $script:Credential).Started | Should -BeTrue

            Get-TestSyncStart | Should -Be 1
            $script:Provider.GetSyncCycleState('sync01', $script:Credential).InProgress | Should -BeTrue
        }

        It 'StartSyncCycle fails if another cycle is already in progress, and does not wait for that one' {
            Set-TestSyncState -State $true, $false

            { $script:Provider.StartSyncCycle('Delta', 'sync01', $script:Credential) } | Should -Throw '*Failed to start sync cycle: A synchronization is already in progress*'

            Get-TestSyncStart | Should -Be 0
        }

        It 'StartSyncCycle fails if the cycle does not start in time' {
            Set-TestSyncState -State $false
            $script:Provider.SyncStartTimeoutSeconds = 1

            { $script:Provider.StartSyncCycle('Delta', 'sync01', $script:Credential) } | Should -Throw '*not in progress within 1 seconds*'
        }

        It 'GetSyncCycleState fails if the scheduler returns <Name>' -ForEach @(
            @{ Name = 'nothing'; State = 'nothing' }
            @{ Name = 'an object without SyncCycleInProgress'; State = 'other' }
        ) {
            Set-TestSyncState -State $State

            { $script:Provider.GetSyncCycleState('sync01', $script:Credential) } | Should -Throw '*did not return if a sync cycle is in progress*'
        }

        It 'a workflow that waits does not continue before the end of the cycle' {
            Set-TestSyncState -State $false, $false, $true, $true, $true, $false
            $path = New-IdleTestWorkflowFile -FileName 'sync.psd1' -Content "@{ Name = 'Sync'; LifecycleEvent = 'Joiner'; Steps = @(
                @{ Name = 'Sync'; Type = 'IdLE.Step.TriggerDirectorySync'; With = @{ ComputerName = 'sync01'; PolicyType = 'Delta'; Wait = `$true; PollIntervalSeconds = 1 } }) }"
            $providers = @{ DirectorySync = $script:Provider; AuthSessionBroker = New-IdleAuthSession -DefaultAuthSession $script:Credential -AuthSessionType 'Credential' }

            $result = Invoke-IdlePlan -Plan (New-IdlePlan -WorkflowPath $path -Request (New-IdleRequest -LifecycleEvent 'Joiner') -Providers $providers)

            $result.Steps[0].Error | Should -BeNullOrEmpty
            $result.Status | Should -Be 'Completed'
            @($result.Events | Where-Object { $_.Type -eq 'IdLE.Step.DirectorySync.Polled' } | ForEach-Object { $_.Data.InProgress }) | Should -Be @($true, $true, $false)
        }
    }

    Context 'Provider capability advertisement' {
        BeforeAll {
            $script:Provider = New-IdleEntraConnectDirectorySyncProvider
        }

        It 'Advertises IdLE.DirectorySync.Trigger capability' {
            $caps = $script:Provider.GetCapabilities()
            $caps | Should -Contain 'IdLE.DirectorySync.Trigger'
        }

        It 'Advertises IdLE.DirectorySync.Status capability' {
            $caps = $script:Provider.GetCapabilities()
            $caps | Should -Contain 'IdLE.DirectorySync.Status'
        }

        It 'Advertises exactly 2 capabilities' {
            $caps = $script:Provider.GetCapabilities()
            $caps.Count | Should -Be 2
        }
    }
}
