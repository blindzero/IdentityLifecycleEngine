function Resolve-IdleStepRetryParameters {
    <#
    .SYNOPSIS
    Returns the retry parameters of a step.

    .DESCRIPTION
    Uses the RetryProfile of the step, then DefaultRetryProfile of the host, then the defaults of the engine.

    .PARAMETER Step
    Step of the plan.

    .PARAMETER ExecutionOptions
    Execution options of the host, already checked by Assert-IdleExecutionOptions.

    .OUTPUTS
    Hashtable with the parameters of Invoke-IdleWithRetry.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Step,

        [Parameter()]
        [AllowNull()]
        [hashtable] $ExecutionOptions
    )

    if ($null -eq $ExecutionOptions) {
        return Resolve-IdleRetryProfile
    }

    $retryProfiles = $ExecutionOptions['RetryProfiles']
    $name = [string](Get-IdlePropertyValue -Object $Step -Name 'RetryProfile')

    if (-not [string]::IsNullOrWhiteSpace($name)) {
        $stepName = [string](Get-IdlePropertyValue -Object $Step -Name 'Name')
        if ($null -eq $retryProfiles) {
            throw [System.ArgumentException]::new(
                "Step '$stepName' references RetryProfile '$name' but ExecutionOptions.RetryProfiles is not configured.",
                'ExecutionOptions'
            )
        }
        if (-not $retryProfiles.Contains($name)) {
            throw [System.ArgumentException]::new(
                "Step '$stepName' references unknown RetryProfile '$name'. Available profiles: $(@($retryProfiles.PSBase.Keys | Sort-Object) -join ', ')",
                'ExecutionOptions'
            )
        }
    }
    else {
        $name = [string]$ExecutionOptions['DefaultRetryProfile']
    }

    if ($null -eq $retryProfiles -or [string]::IsNullOrWhiteSpace($name)) {
        return Resolve-IdleRetryProfile
    }
    return Resolve-IdleRetryProfile -RetryProfile $retryProfiles[$name] -Name $name
}
