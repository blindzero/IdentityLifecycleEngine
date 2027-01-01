Set-StrictMode -Version Latest

BeforeDiscovery {
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\_testHelpers.ps1')
    Import-IdleTestModule

    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    foreach ($contract in 'ProviderCapabilities', 'DirectorySyncProvider') {
        . (Join-Path -Path $repoRoot -ChildPath "tests/ProviderContracts/$contract.Contract.ps1")
    }
}

Describe 'Entra Connect directory sync provider' {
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
        Set-TestSyncState -State $false, $true
        $script:Connection = $null
        $script:Failure = $null

        # Runs the scripts of the provider here, not on a server.
        Mock -ModuleName 'IdLE.Provider.DirectorySync.EntraConnect' -CommandName Invoke-Command -MockWith {
            $script:Connection = [pscustomobject]@{ ComputerName = $ComputerName; Credential = $Credential }
            if ($null -ne $script:Failure) { throw $script:Failure }
            & $ScriptBlock @ArgumentList
        }

        $script:Provider = New-IdleEntraConnectDirectorySyncProvider
    }

    Invoke-IdleProviderCapabilitiesContractTests -ProviderFactory { New-IdleEntraConnectDirectorySyncProvider }
    Invoke-IdleDirectorySyncProviderContractTests -ProviderFactory { New-IdleEntraConnectDirectorySyncProvider }

    It 'advertises its capabilities' {
        $script:Provider.GetCapabilities() | Should -Be @('IdLE.DirectorySync.Trigger', 'IdLE.DirectorySync.Status')
    }

    It 'connects to the server with the credential of the auth session: <Name>' -ForEach @(
        @{ Name = 'StartSyncCycle'; Action = { $script:Provider.StartSyncCycle('Delta', 'sync01', $script:Credential) } }
        @{ Name = 'GetSyncCycleState'; Action = { $script:Provider.GetSyncCycleState('sync01', $script:Credential) } }
    ) {
        $null = & $Action

        @($script:Connection.ComputerName) | Should -Be @('sync01')
        $script:Connection.Credential | Should -Be $script:Credential
        Should -Invoke -ModuleName 'IdLE.Provider.DirectorySync.EntraConnect' -CommandName Invoke-Command -Times 1 -Exactly
    }

    It 'rejects <Name> and does not connect' -ForEach @(
        @{ Name = 'an unknown PolicyType'; Action = { $script:Provider.StartSyncCycle('Invalid', 'sync01', $script:Credential) }; Message = '*PolicyType*' }
        @{ Name = 'an empty ComputerName (start)'; Action = { $script:Provider.StartSyncCycle('Delta', '', $script:Credential) }; Message = '*ComputerName*' }
        @{ Name = 'an empty ComputerName (state)'; Action = { $script:Provider.GetSyncCycleState('', $script:Credential) }; Message = '*ComputerName*' }
        @{ Name = 'a blank ComputerName'; Action = { $script:Provider.GetSyncCycleState('   ', $script:Credential) }; Message = '*ComputerName*' }
        @{ Name = 'an auth session without a credential (start)'; Action = { $script:Provider.StartSyncCycle('Delta', 'sync01', 'token') }; Message = '*must be a `[PSCredential`]*System.String*' }
        @{ Name = 'an auth session without a credential (state)'; Action = { $script:Provider.GetSyncCycleState('sync01', [pscustomobject]@{ Name = 'x' }) }; Message = '*must be a `[PSCredential`]*' }
    ) {
        { & $Action } | Should -Throw -ExpectedMessage $Message

        $script:Connection | Should -BeNullOrEmpty
    }

    It 'reports <Name>' -ForEach @(
        @{ Name = 'a server that cannot be reached'; Failure = { [System.Management.Automation.Remoting.PSRemotingTransportException]::new('The client cannot connect.') }; Message = "*Failed to {0}: Failed to establish PSRemoting session to 'sync01': The client cannot connect.*" }
        @{ Name = 'missing rights'; Failure = { 'Access is denied.' }; Message = '*Failed to {0}. Missing privileges or elevation.*Access is denied.*' }
        @{ Name = 'another error'; Failure = { 'remote failure' }; Message = '*Failed to {0}: remote failure*' }
    ) {
        $script:Failure = & $Failure

        { $script:Provider.StartSyncCycle('Delta', 'sync01', $script:Credential) } | Should -Throw ($Message -f 'start sync cycle')
        { $script:Provider.GetSyncCycleState('sync01', $script:Credential) } | Should -Throw ($Message -f 'get sync cycle state')
    }

    It 'StartSyncCycle returns when the cycle is in progress' {
        Set-TestSyncState -State $false, $false, $true

        $script:Provider.StartSyncCycle('Delta', 'sync01', $script:Credential).Started | Should -BeTrue

        Get-TestSyncStart | Should -Be 1
        $script:Provider.GetSyncCycleState('sync01', $script:Credential).InProgress | Should -BeTrue
    }

    It 'StartSyncCycle fails if another cycle is already in progress, and does not wait for that one' {
        Set-TestSyncState -State $true, $false

        { $script:Provider.StartSyncCycle('Delta', 'sync01', $script:Credential) } | Should -Throw '*Failed to start sync cycle*already in progress*'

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
