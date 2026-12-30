function Resolve-IdleRetryProfile {
    <#
    .SYNOPSIS
    Checks the values of a retry profile and adds the defaults.

    .PARAMETER RetryProfile
    Profile of the host. An empty hashtable returns the defaults.

    .PARAMETER Name
    Name of the profile, for the error messages.

    .OUTPUTS
    Hashtable with the parameters of Invoke-IdleWithRetry.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [System.Collections.IDictionary] $RetryProfile = @{},

        [Parameter()]
        [string] $Name
    )

    $values = @{
        MaxAttempts              = 3
        InitialDelayMilliseconds = 250
        BackoffFactor            = 2.0
        MaxDelayMilliseconds     = 5000
        JitterRatio              = 0.2
    }
    foreach ($key in @($values.Keys)) {
        if ($RetryProfile.Contains($key)) { $values[$key] = $RetryProfile[$key] }
    }

    $isInteger = { param($Value, $Maximum) $Value -is [int] -and $Value -ge 0 -and $Value -le $Maximum }
    $isNumber = { param($Value, $Minimum, $Maximum) ($Value -is [int] -or $Value -is [double]) -and $Value -ge $Minimum -and $Value -le $Maximum }

    $problem = if (-not (& $isInteger $values.MaxAttempts 10)) {
        'MaxAttempts must be an integer between 0 and 10 (inclusive).'
    }
    elseif (-not (& $isInteger $values.InitialDelayMilliseconds 60000)) {
        'InitialDelayMilliseconds must be an integer between 0 and 60000 (inclusive).'
    }
    elseif (-not (& $isNumber $values.BackoffFactor 1 ([double]::MaxValue))) {
        'BackoffFactor must be a number >= 1.0.'
    }
    elseif (-not (& $isInteger $values.MaxDelayMilliseconds 300000)) {
        'MaxDelayMilliseconds must be an integer between 0 and 300000 (inclusive).'
    }
    elseif ($values.MaxDelayMilliseconds -lt $values.InitialDelayMilliseconds) {
        "MaxDelayMilliseconds ($($values.MaxDelayMilliseconds)) must be >= InitialDelayMilliseconds ($($values.InitialDelayMilliseconds))."
    }
    elseif (-not (& $isNumber $values.JitterRatio 0 1)) {
        'JitterRatio must be a number between 0.0 and 1.0 (inclusive).'
    }

    if ($null -ne $problem) {
        throw [System.ArgumentException]::new("RetryProfile '$Name': $problem", 'ExecutionOptions')
    }

    return $values
}
