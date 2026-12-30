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
        <#
        .SYNOPSIS
        Advertises the capabilities provided by this provider instance.

        .DESCRIPTION
        Capabilities are stable string identifiers used by IdLE to validate that
        a workflow plan can be executed with the available providers.
        #>

        return @(
            'IdLE.DirectorySync.Trigger'
            'IdLE.DirectorySync.Status'
        )
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name NewRemoteSession -Value {
        param(
            [Parameter(Mandatory)]
            [string] $ComputerName,

            [Parameter(Mandatory)]
            [pscredential] $Credential
        )

        try {
            return New-PSSession -ComputerName $ComputerName -Credential $Credential -ErrorAction Stop
        }
        catch {
            throw "Failed to establish PSRemoting session to '$ComputerName': $($_.Exception.Message)"
        }
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name InvokeRemoteCommand -Value {
        param(
            [Parameter(Mandatory)]
            [object] $Session,

            [Parameter(Mandatory)]
            [scriptblock] $ScriptBlock,

            [Parameter()]
            [AllowNull()]
            [object[]] $ArgumentList
        )

        if ($null -eq $ArgumentList -or $ArgumentList.Count -eq 0) {
            return Invoke-Command -Session $Session -ScriptBlock $ScriptBlock -ErrorAction Stop
        }

        return Invoke-Command -Session $Session -ScriptBlock $ScriptBlock -ArgumentList $ArgumentList -ErrorAction Stop
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name RemoveRemoteSession -Value {
        param(
            [Parameter(Mandatory)]
            [AllowNull()]
            [object] $Session
        )

        if ($null -ne $Session) {
            try {
                Remove-PSSession -Session $Session -ErrorAction Stop
            }
            catch {
                Write-Warning "Failed to remove PSRemoting session: $($_.Exception.Message)"
            }
        }
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name StartSyncCycle -Value {
        <#
        .SYNOPSIS
        Triggers an Entra Connect sync cycle.

        .DESCRIPTION
        Triggers a sync cycle via Start-ADSyncSyncCycle on the remote Entra Connect server, and returns when it is
        in progress. Fails if it does not start within SyncStartTimeoutSeconds.

        .PARAMETER PolicyType
        The sync policy type: 'Delta' or 'Initial'.

        .PARAMETER ComputerName
        Target Entra Connect server hostname for PSRemoting.

        .PARAMETER AuthSession
        Credential ([PSCredential]) provided by the host's AuthSessionBroker.

        .OUTPUTS
        PSCustomObject with properties:
        - Started (bool): indicates whether the sync cycle was triggered
        - Message (string, optional): additional information
        #>
        param(
            [Parameter(Mandatory)]
            [ValidateSet('Delta', 'Initial', IgnoreCase = $true)]
            [string] $PolicyType,

            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
            [string] $ComputerName,

            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object] $AuthSession
        )

        if ($AuthSession -isnot [pscredential]) {
            $actualType = $AuthSession.GetType().FullName
            throw "AuthSession must be a [PSCredential] for PSRemoting session creation. Received: [$actualType]"
        }

        $remoteSession = $null
        try {
            $remoteSession = $this.NewRemoteSession($ComputerName, $AuthSession)

            # Start-ADSyncSyncCycle returns some seconds before the cycle starts. Without this check, a caller that waits
            # for the end would see "not in progress" at once, and take this as the end.
            # A cycle imports, synchronizes and exports for every connector, so it takes longer than one interval of the loop.
            # The script runs on the server, which can have Windows PowerShell 5.1.
            $syncScript = {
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
            $isRunning = $this.InvokeRemoteCommand($remoteSession, $syncScript, @($PolicyType, $this.SyncStartTimeoutSeconds))
            if ($isRunning -isnot [bool] -or -not $isRunning) {
                throw "The sync cycle on '$ComputerName' was triggered, but was not in progress within $($this.SyncStartTimeoutSeconds) seconds."
            }

            return [pscustomobject]@{
                Started = $true
                Message = "Sync cycle triggered with PolicyType: $PolicyType on $ComputerName"
            }
        }
        catch {
            # Check for common privilege/elevation errors
            $errorMessage = $_.Exception.Message

            if ($errorMessage -match 'access.*denied|permission|privilege|elevation|administrator|unauthorized') {
                throw "Failed to start sync cycle. Missing privileges or elevation. " + `
                    "The AuthSession must provide an elevated execution context. Original error: $errorMessage"
            }

            throw "Failed to start sync cycle: $errorMessage"
        }
        finally {
            $this.RemoveRemoteSession($remoteSession)
        }
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name GetSyncCycleState -Value {
        <#
        .SYNOPSIS
        Retrieves the current state of Entra Connect sync cycles.

        .DESCRIPTION
        Queries the sync scheduler state via Get-ADSyncScheduler to determine if a
        sync cycle is currently in progress.

        .PARAMETER ComputerName
        Target Entra Connect server hostname for PSRemoting.

        .PARAMETER AuthSession
        Credential ([PSCredential]) provided by the host's AuthSessionBroker.

        .OUTPUTS
        PSCustomObject with properties:
        - InProgress (bool): indicates whether a sync cycle is currently running
        - State (string): 'InProgress' or 'Idle'
        - Details (hashtable, optional): additional state information
        #>
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
            [string] $ComputerName,

            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object] $AuthSession
        )

        if ($AuthSession -isnot [pscredential]) {
            $actualType = $AuthSession.GetType().FullName
            throw "AuthSession must be a [PSCredential] for PSRemoting session creation. Received: [$actualType]"
        }

        $remoteSession = $null
        try {
            $remoteSession = $this.NewRemoteSession($ComputerName, $AuthSession)

            $schedulerScript = {
                Import-Module -Name ADSync -ErrorAction Stop
                Get-ADSyncScheduler -ErrorAction Stop
            }
            $scheduler = $this.InvokeRemoteCommand($remoteSession, $schedulerScript, @())

            # Determine if sync is in progress
            # Get-ADSyncScheduler returns an object with SyncCycleInProgress property
            # Without this information, the cycle can still be in progress. A caller must not take it as the end.
            if ($null -eq $scheduler -or $scheduler.PSObject.Properties.Name -notcontains 'SyncCycleInProgress') {
                throw "The scheduler on '$ComputerName' did not return if a sync cycle is in progress."
            }

            $inProgress = [bool]$scheduler.SyncCycleInProgress
            $state = if ($inProgress) { 'InProgress' } else { 'Idle' }

            # Additional details
            $details = @{}
            foreach ($name in 'AllowedSyncCycleInterval', 'NextSyncCyclePolicyType') {
                if ($scheduler.PSObject.Properties.Name -contains $name) { $details[$name] = $scheduler.$name }
            }

            return [pscustomobject]@{
                InProgress = $inProgress
                State      = $state
                Details    = $details
            }
        }
        catch {
            $errorMessage = $_.Exception.Message

            if ($errorMessage -match 'access.*denied|permission|privilege|elevation|administrator|unauthorized') {
                throw "Failed to get sync cycle state. Missing privileges or elevation. " + `
                    "The AuthSession must provide an elevated execution context. Original error: $errorMessage"
            }

            throw "Failed to get sync cycle state: $errorMessage"
        }
        finally {
            $this.RemoveRemoteSession($remoteSession)
        }
    } -Force

    return $provider
}
