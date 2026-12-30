# Asserts that ExecutionOptions is valid and rejects ScriptBlocks.
# Validates the structure and constraints for retry profiles.

# Retry parameter limits (hard constraints to prevent misconfiguration)
$script:IDLE_RETRY_MAX_ATTEMPTS_LIMIT = 10
$script:IDLE_RETRY_INITIAL_DELAY_MS_LIMIT = 60000
$script:IDLE_RETRY_MAX_DELAY_MS_LIMIT = 300000

function Assert-IdleRetryParameters {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [int] $MaxAttempts,

        [Parameter(Mandatory)]
        [int] $InitialDelayMilliseconds,

        [Parameter(Mandatory)]
        [double] $BackoffFactor,

        [Parameter(Mandatory)]
        [int] $MaxDelayMilliseconds,

        [Parameter(Mandatory)]
        [double] $JitterRatio,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $SourceName
    )

    if ($MaxAttempts -lt 0 -or $MaxAttempts -gt $script:IDLE_RETRY_MAX_ATTEMPTS_LIMIT) {
        throw [System.ArgumentException]::new(
            "${SourceName}: MaxAttempts must be an integer between 0 and $script:IDLE_RETRY_MAX_ATTEMPTS_LIMIT (inclusive).",
            'MaxAttempts'
        )
    }

    if ($InitialDelayMilliseconds -lt 0 -or $InitialDelayMilliseconds -gt $script:IDLE_RETRY_INITIAL_DELAY_MS_LIMIT) {
        throw [System.ArgumentException]::new(
            "${SourceName}: InitialDelayMilliseconds must be an integer between 0 and $script:IDLE_RETRY_INITIAL_DELAY_MS_LIMIT (inclusive).",
            'InitialDelayMilliseconds'
        )
    }

    if ($BackoffFactor -lt 1.0) {
        throw [System.ArgumentException]::new(
            "${SourceName}: BackoffFactor must be a number >= 1.0.",
            'BackoffFactor'
        )
    }

    if ($MaxDelayMilliseconds -lt 0 -or $MaxDelayMilliseconds -gt $script:IDLE_RETRY_MAX_DELAY_MS_LIMIT) {
        throw [System.ArgumentException]::new(
            "${SourceName}: MaxDelayMilliseconds must be an integer between 0 and $script:IDLE_RETRY_MAX_DELAY_MS_LIMIT (inclusive).",
            'MaxDelayMilliseconds'
        )
    }

    if ($MaxDelayMilliseconds -lt $InitialDelayMilliseconds) {
        throw [System.ArgumentException]::new(
            "${SourceName}: MaxDelayMilliseconds ($MaxDelayMilliseconds) must be >= InitialDelayMilliseconds ($InitialDelayMilliseconds).",
            'MaxDelayMilliseconds'
        )
    }

    if ($JitterRatio -lt 0.0 -or $JitterRatio -gt 1.0) {
        throw [System.ArgumentException]::new(
            "${SourceName}: JitterRatio must be a number between 0.0 and 1.0 (inclusive).",
            'JitterRatio'
        )
    }
}

function Assert-IdleExecutionOptions {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $ExecutionOptions
    )

    if ($null -eq $ExecutionOptions) {
        return
    }

    # ExecutionOptions must be a hashtable or IDictionary
    if ($ExecutionOptions -isnot [System.Collections.IDictionary]) {
        throw [System.ArgumentException]::new(
            'ExecutionOptions must be a hashtable or IDictionary.',
            'ExecutionOptions'
        )
    }

    # Reject ScriptBlocks anywhere in ExecutionOptions
    Assert-IdleNoScriptBlock -InputObject $ExecutionOptions -Path 'ExecutionOptions'

    Write-IdleUnknownOptionWarning -Options $ExecutionOptions -AllowedKeys @('RetryProfiles', 'DefaultRetryProfile') -Source 'ExecutionOptions'

    # Validate RetryProfiles if present
    if ($ExecutionOptions.Contains('RetryProfiles')) {
        $retryProfiles = $ExecutionOptions['RetryProfiles']

        if ($null -ne $retryProfiles -and $retryProfiles -isnot [System.Collections.IDictionary]) {
            throw [System.ArgumentException]::new(
                'ExecutionOptions.RetryProfiles must be a hashtable or IDictionary.',
                'ExecutionOptions'
            )
        }

        if ($null -ne $retryProfiles) {
            foreach ($profileKey in $retryProfiles.PSBase.Keys) {
                # Profile key must match pattern: ^[A-Za-z0-9_.-]{1,64}$
                if ([string]$profileKey -notmatch '^[A-Za-z0-9_.-]{1,64}$') {
                    throw [System.ArgumentException]::new(
                        "RetryProfile key '$profileKey' is invalid. Must match pattern: ^[A-Za-z0-9_.-]{1,64}$",
                        'ExecutionOptions'
                    )
                }

                $profile = $retryProfiles[$profileKey]

                if ($null -eq $profile) {
                    throw [System.ArgumentException]::new(
                        "RetryProfile '$profileKey' is null. Each profile must be a hashtable with retry parameters.",
                        'ExecutionOptions'
                    )
                }

                if ($profile -isnot [System.Collections.IDictionary]) {
                    throw [System.ArgumentException]::new(
                        "RetryProfile '$profileKey' must be a hashtable or IDictionary.",
                        'ExecutionOptions'
                    )
                }

                # Validate individual retry parameters
                Assert-IdleRetryProfile -Profile $profile -ProfileKey $profileKey
            }
        }
    }

    # Validate DefaultRetryProfile if present
    if ($ExecutionOptions.Contains('DefaultRetryProfile')) {
        $defaultProfile = $ExecutionOptions['DefaultRetryProfile']

        if ($null -ne $defaultProfile -and [string]::IsNullOrWhiteSpace([string]$defaultProfile)) {
            throw [System.ArgumentException]::new(
                'ExecutionOptions.DefaultRetryProfile must not be an empty string.',
                'ExecutionOptions'
            )
        }

        # DefaultRetryProfile must reference a valid profile key
        if ($null -ne $defaultProfile) {
            $retryProfiles = $ExecutionOptions['RetryProfiles']
            if ($null -eq $retryProfiles) {
                Write-Warning "ExecutionOptions: DefaultRetryProfile '$defaultProfile' has no effect, because there are no RetryProfiles. The default values are used."
            }
            elseif (-not $retryProfiles.Contains([string]$defaultProfile)) {
                throw [System.ArgumentException]::new(
                    "DefaultRetryProfile '$defaultProfile' references a profile that does not exist in RetryProfiles.",
                    'ExecutionOptions'
                )
            }
        }
    }
}

function Write-IdleUnknownOptionWarning {
    # Only a warning: options with an unknown key were always accepted, so an error could break existing hosts.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary] $Options,

        [Parameter(Mandatory)]
        [string[]] $AllowedKeys,

        [Parameter(Mandatory)]
        [string] $Source
    )

    foreach ($key in $Options.PSBase.Keys) {
        if ($AllowedKeys -notcontains [string]$key) {
            Write-Warning "${Source}: unknown key '$key' has no effect. Supported keys: $($AllowedKeys -join ', ')."
        }
    }
}

function Assert-IdleRetryProfile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Collections.IDictionary] $Profile,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $ProfileKey
    )

    Write-IdleUnknownOptionWarning -Options $Profile -Source "RetryProfile '$ProfileKey'" `
        -AllowedKeys @('MaxAttempts', 'InitialDelayMilliseconds', 'BackoffFactor', 'MaxDelayMilliseconds', 'JitterRatio')

    # Validate MaxAttempts (0..10)
    if ($Profile.Contains('MaxAttempts')) {
        $maxAttempts = $Profile['MaxAttempts']
        if ($maxAttempts -isnot [int] -or $maxAttempts -lt 0 -or $maxAttempts -gt $script:IDLE_RETRY_MAX_ATTEMPTS_LIMIT) {
            throw [System.ArgumentException]::new(
                "RetryProfile '$ProfileKey': MaxAttempts must be an integer between 0 and $script:IDLE_RETRY_MAX_ATTEMPTS_LIMIT (inclusive).",
                'ExecutionOptions'
            )
        }
    }

    # Validate InitialDelayMilliseconds (0..60000)
    if ($Profile.Contains('InitialDelayMilliseconds')) {
        $initialDelay = $Profile['InitialDelayMilliseconds']
        if ($initialDelay -isnot [int] -or $initialDelay -lt 0 -or $initialDelay -gt $script:IDLE_RETRY_INITIAL_DELAY_MS_LIMIT) {
            throw [System.ArgumentException]::new(
                "RetryProfile '$ProfileKey': InitialDelayMilliseconds must be an integer between 0 and $script:IDLE_RETRY_INITIAL_DELAY_MS_LIMIT (inclusive).",
                'ExecutionOptions'
            )
        }
    }

    # Validate BackoffFactor (>= 1.0)
    if ($Profile.Contains('BackoffFactor')) {
        $backoffFactor = $Profile['BackoffFactor']
        # Accept both int and double
        if (($backoffFactor -isnot [double] -and $backoffFactor -isnot [int]) -or ([double]$backoffFactor -lt 1.0)) {
            throw [System.ArgumentException]::new(
                "RetryProfile '$ProfileKey': BackoffFactor must be a number >= 1.0.",
                'ExecutionOptions'
            )
        }
    }

    # Validate MaxDelayMilliseconds (0..300000 and >= InitialDelayMilliseconds)
    if ($Profile.Contains('MaxDelayMilliseconds')) {
        $maxDelay = $Profile['MaxDelayMilliseconds']
        if ($maxDelay -isnot [int] -or $maxDelay -lt 0 -or $maxDelay -gt $script:IDLE_RETRY_MAX_DELAY_MS_LIMIT) {
            throw [System.ArgumentException]::new(
                "RetryProfile '$ProfileKey': MaxDelayMilliseconds must be an integer between 0 and $script:IDLE_RETRY_MAX_DELAY_MS_LIMIT (inclusive).",
                'ExecutionOptions'
            )
        }
    }

    # MaxDelayMilliseconds must be >= InitialDelayMilliseconds, also if one of them has the default of the engine.
    $initialDelay = if ($Profile.Contains('InitialDelayMilliseconds')) { $Profile['InitialDelayMilliseconds'] } else { 250 }
    $maxDelay = if ($Profile.Contains('MaxDelayMilliseconds')) { $Profile['MaxDelayMilliseconds'] } else { 5000 }
    if ($maxDelay -lt $initialDelay) {
        throw [System.ArgumentException]::new(
            "RetryProfile '$ProfileKey': MaxDelayMilliseconds ($maxDelay) must be >= InitialDelayMilliseconds ($initialDelay).",
            'ExecutionOptions'
        )
    }

    # Validate JitterRatio (0.0..1.0)
    if ($Profile.Contains('JitterRatio')) {
        $jitterRatio = $Profile['JitterRatio']
        # Accept both int and double
        if (($jitterRatio -isnot [double] -and $jitterRatio -isnot [int]) -or ([double]$jitterRatio -lt 0.0) -or ([double]$jitterRatio -gt 1.0)) {
            throw [System.ArgumentException]::new(
                "RetryProfile '$ProfileKey': JitterRatio must be a number between 0.0 and 1.0 (inclusive).",
                'ExecutionOptions'
            )
        }
    }
}
