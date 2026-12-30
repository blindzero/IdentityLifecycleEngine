function Invoke-IdleStepTriggerDirectorySync {
    <#
    .SYNOPSIS
    Starts a directory synchronization and can wait until it ends.

    .DESCRIPTION
    With `Wait = $true`, the step fails if the synchronization does not end in time. Later steps can then use the synchronized
    accounts.

    .PARAMETER With
    Keys of With in the workflow:
    - ComputerName: Server that runs the synchronization. The provider page says if it is required.
    - PolicyType: Type of the synchronization, for example `Delta`. The provider page lists the types and says if the key is required.
    - Wait: `$true`: the step ends when the synchronization ends.
    - TimeoutSeconds: Maximum time to wait, in seconds. Greater than 0.
    - PollIntervalSeconds: Time between two checks, in seconds. Greater than 0.

    .PARAMETER Context
    Execution context created by the engine.

    .PARAMETER Provider
    Provider handle created by the engine (see docs/extend/steps.md).

    .PARAMETER Step
    Plan step (Name, Type). The step uses the name for events.

    .EXAMPLE
    @{
      Name = 'Synchronize to Entra ID'
      Type = 'IdLE.Step.TriggerDirectorySync'
      With = @{
        ComputerName = 'sync01.example.com'
        PolicyType   = 'Delta'
        Wait         = $true
      }
    }

    .OUTPUTS
    System.Collections.Hashtable (Changed)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Context,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable] $With,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Provider,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Step
    )

    # Provider contract: StartSyncCycle(PolicyType, ComputerName) returns an object with Started,
    # GetSyncCycleState(ComputerName) returns an object with InProgress and State.
    $policyType = if ($With.ContainsKey('PolicyType')) { [string]$With.PolicyType } else { $null }
    $computerName = if ($With.ContainsKey('ComputerName')) { [string]$With.ComputerName } else { $null }

    # Defaults come from the step metadata (Wait = $false, TimeoutSeconds = 600, PollIntervalSeconds = 10).
    $wait = [bool]$With.Wait
    $timeoutSeconds = [int]$With.TimeoutSeconds
    $pollIntervalSeconds = [int]$With.PollIntervalSeconds

    # Validate timeout and poll interval
    if ($timeoutSeconds -le 0) {
        throw "TriggerDirectorySync: With.TimeoutSeconds must be greater than 0. Got: $timeoutSeconds"
    }
    if ($pollIntervalSeconds -le 0) {
        throw "TriggerDirectorySync: With.PollIntervalSeconds must be greater than 0. Got: $pollIntervalSeconds"
    }

    $stepName = [string]$Step.Name

    try {
        # Trigger sync cycle
        $policyTypeText = [string]$policyType
        $triggerMessage = if ([string]::IsNullOrWhiteSpace($policyTypeText)) {
            'Triggering directory sync cycle'
        }
        else {
            "Triggering $policyTypeText sync cycle"
        }

        $Context.EventSink.WriteEvent('IdLE.Step.DirectorySync.Triggered', $triggerMessage, $stepName, @{
                PolicyType = $policyType
                ComputerName = $computerName
            })

        # The provider can wait until the cycle has started. This time counts for TimeoutSeconds.
        $startTime = [datetime]::UtcNow
        $startResult = $Provider.Invoke('StartSyncCycle', @($policyType, $computerName))

        $changed = $false
        if ($null -ne $startResult -and ($startResult.PSObject.Properties.Name -contains 'Started')) {
            $changed = [bool]$startResult.Started
        }

        # If wait is requested, poll until complete or timeout
        if ($wait) {
            $Context.EventSink.WriteEvent('IdLE.Step.DirectorySync.Waiting', "Waiting for sync cycle to complete (timeout: ${timeoutSeconds}s)", $stepName, @{
                    TimeoutSeconds = $timeoutSeconds
                    PollIntervalSeconds = $pollIntervalSeconds
                })

            $attempt = 0

            while ($true) {
                $attempt++
                $elapsed = ([datetime]::UtcNow - $startTime).TotalSeconds

                if ($elapsed -ge $timeoutSeconds) {
                    # Timeout reached - fail
                    $stateResult = $Provider.Invoke('GetSyncCycleState', @($computerName))

                    $lastState = if ($null -ne $stateResult) { $stateResult.State } else { 'Unknown' }

                    $Context.EventSink.WriteEvent('IdLE.Step.DirectorySync.Failed', "Sync cycle wait timeout after ${timeoutSeconds}s", $stepName, @{
                            TimeoutSeconds = $timeoutSeconds
                            ElapsedSeconds = [int]$elapsed
                            LastKnownState = $lastState
                        }, 'Error')

                    throw "TriggerDirectorySync: Timeout waiting for sync cycle to complete after ${timeoutSeconds}s. Last known state: $lastState"
                }

                # Poll state
                $stateResult = $Provider.Invoke('GetSyncCycleState', @($computerName))

                $inProgress = $true
                if ($null -ne $stateResult -and ($stateResult.PSObject.Properties.Name -contains 'InProgress')) {
                    $inProgress = [bool]$stateResult.InProgress
                }

                $currentState = if ($null -ne $stateResult) { $stateResult.State } else { 'Unknown' }

                $Context.EventSink.WriteEvent('IdLE.Step.DirectorySync.Polled', "Poll attempt $attempt - State: $currentState", $stepName, @{
                        Attempt = $attempt
                        State = $currentState
                        InProgress = $inProgress
                        ElapsedSeconds = [int]$elapsed
                    })

                if (-not $inProgress) {
                    # Sync cycle completed
                    $Context.EventSink.WriteEvent('IdLE.Step.DirectorySync.Completed', "Sync cycle completed", $stepName, @{
                            Attempts = $attempt
                            ElapsedSeconds = [int]$elapsed
                        })
                    break
                }

                # Wait before next poll
                Start-Sleep -Seconds $pollIntervalSeconds
            }
        }
        else {
            # Not waiting - sync triggered successfully
            $Context.EventSink.WriteEvent('IdLE.Step.DirectorySync.Completed', "Sync cycle triggered (not waiting)", $stepName, @{
                    PolicyType = $policyType
                })
        }

        return @{ Changed = $changed }
    }
    catch {
        $Context.EventSink.WriteEvent('IdLE.Step.DirectorySync.Failed', "Failed to trigger or wait for sync cycle: $_", $stepName, @{
                Error = $_.Exception.Message
            }, 'Error')
        throw
    }
}
