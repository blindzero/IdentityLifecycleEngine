function New-IdleEntraConnectDirectorySyncProvider {
    <#
    .SYNOPSIS
    Creates an Entra Connect directory sync provider for IdLE.

    .DESCRIPTION
    This provider triggers and monitors Entra ID Connect (ADSync) sync cycles on an
    on-premises server via remote execution.

    The provider uses a credential AuthSession provided by the host and establishes
    a PSRemoting session to the target Entra Connect server internally.

    No interactive prompts are made; elevation and authentication are the host's responsibility
    via the AuthSessionBroker.

    .OUTPUTS
    PSCustomObject
    Provider instance with methods: GetCapabilities(), StartSyncCycle(PolicyType, ComputerName, AuthSession), GetSyncCycleState(ComputerName, AuthSession)

    .EXAMPLE
    $provider = New-IdleEntraConnectDirectorySyncProvider
    $provider.GetCapabilities()
    # Returns: @('IdLE.DirectorySync.Trigger', 'IdLE.DirectorySync.Status')

    .EXAMPLE
    # With a credential from AuthSessionBroker (AuthSessionType='Credential')
    $credential = Get-Credential
    $provider = New-IdleEntraConnectDirectorySyncProvider
    $result = $provider.StartSyncCycle('Delta', 'ad-sync1.corp.local', $credential)
    #>
    [CmdletBinding()]
    param()

    $provider = [pscustomobject]@{
        PSTypeName              = 'IdLE.Provider.EntraConnectDirectorySync'
        Name                    = 'EntraConnectDirectorySyncProvider'
        # Maximum time until a triggered cycle must be in progress
        SyncStartTimeoutSeconds = 60
    }

    $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value {
        return @(
            'IdLE.DirectorySync.Trigger'
            'IdLE.DirectorySync.Status'
        )
    }

    # Starts a cycle and returns when it is in progress.
    $provider | Add-Member -MemberType ScriptMethod -Name StartSyncCycle -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateSet('Delta', 'Initial')]
            [string] $PolicyType,

            [Parameter(Mandatory)]
            [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
            [string] $ComputerName,

            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object] $AuthSession
        )

        # Start-ADSyncSyncCycle returns some seconds before the cycle starts. Without this check, a caller that waits
        # for the end would see "not in progress" at once, and take this as the end.
        # A cycle imports, synchronizes and exports for every connector, so it takes longer than one interval of the loop.
        $startScript = {
            param([string] $RemotePolicyType, [int] $StartTimeoutSeconds)
            Import-Module -Name ADSync -ErrorAction Stop
            $null = Start-ADSyncSyncCycle -PolicyType $RemotePolicyType -ErrorAction Stop
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            while ($true) {
                if ((Get-ADSyncScheduler -ErrorAction Stop).SyncCycleInProgress) { return $true }
                if ($watch.Elapsed.TotalSeconds -ge $StartTimeoutSeconds) { return $false }
                Start-Sleep -Milliseconds 500
            }
        }
        $timeout = $this.SyncStartTimeoutSeconds
        $isRunning = Invoke-IdleEntraConnectCommand -ComputerName $ComputerName -AuthSession $AuthSession -Action 'start sync cycle' -ScriptBlock $startScript -ArgumentList $PolicyType, $timeout
        if ($isRunning -isnot [bool] -or -not $isRunning) {
            throw "The sync cycle on '$ComputerName' was triggered, but was not in progress within $timeout seconds."
        }

        return [pscustomobject]@{
            Started = $true
            Message = "Sync cycle triggered with PolicyType: $PolicyType on $ComputerName"
        }
    }

    $provider | Add-Member -MemberType ScriptMethod -Name GetSyncCycleState -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
            [string] $ComputerName,

            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object] $AuthSession
        )

        $scheduler = Invoke-IdleEntraConnectCommand -ComputerName $ComputerName -AuthSession $AuthSession -Action 'get sync cycle state' -ScriptBlock {
            Import-Module -Name ADSync -ErrorAction Stop
            Get-ADSyncScheduler -ErrorAction Stop
        }

        # Without this information, the cycle can still be in progress. A caller must not take it as the end.
        if ($null -eq $scheduler -or $scheduler.PSObject.Properties.Name -notcontains 'SyncCycleInProgress') {
            throw "The scheduler on '$ComputerName' did not return if a sync cycle is in progress."
        }

        $details = @{}
        foreach ($name in 'AllowedSyncCycleInterval', 'NextSyncCyclePolicyType') {
            if ($scheduler.PSObject.Properties.Name -contains $name) { $details[$name] = $scheduler.$name }
        }

        return [pscustomobject]@{
            InProgress = [bool]$scheduler.SyncCycleInProgress
            State      = if ($scheduler.SyncCycleInProgress) { 'InProgress' } else { 'Idle' }
            Details    = $details
        }
    }

    return $provider
}
