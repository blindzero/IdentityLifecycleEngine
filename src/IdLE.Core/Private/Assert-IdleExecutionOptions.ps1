function Assert-IdleExecutionOptions {
    <#
    .SYNOPSIS
    Checks the execution options of the host before the first step runs.

    .DESCRIPTION
    Wrong values are errors. Unknown keys are only a warning: they were always accepted, so an error could break existing
    hosts.

    .PARAMETER ExecutionOptions
    Hashtable with RetryProfiles and DefaultRetryProfile, both optional.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [hashtable] $ExecutionOptions
    )

    if ($null -eq $ExecutionOptions) {
        return
    }

    $newError = { param([string] $Message) [System.ArgumentException]::new($Message, 'ExecutionOptions') }
    $warnUnknownKeys = {
        param([System.Collections.IDictionary] $Options, [string[]] $AllowedKeys, [string] $Source)
        foreach ($key in $Options.PSBase.Keys) {
            if ($AllowedKeys -notcontains [string]$key) {
                Write-Warning "${Source}: unknown key '$key' has no effect. Supported keys: $($AllowedKeys -join ', ')."
            }
        }
    }

    Assert-IdleNoScriptBlock -InputObject $ExecutionOptions -Path 'ExecutionOptions'
    & $warnUnknownKeys $ExecutionOptions @('RetryProfiles', 'DefaultRetryProfile') 'ExecutionOptions'

    $retryProfiles = $ExecutionOptions['RetryProfiles']
    if ($null -ne $retryProfiles) {
        if ($retryProfiles -isnot [System.Collections.IDictionary]) {
            throw (& $newError 'ExecutionOptions.RetryProfiles must be a hashtable or IDictionary.')
        }

        foreach ($name in $retryProfiles.PSBase.Keys) {
            if ([string]$name -notmatch '^[A-Za-z0-9_.-]{1,64}$') {
                throw (& $newError "RetryProfile key '$name' is invalid. Must match pattern: ^[A-Za-z0-9_.-]{1,64}$")
            }
            if ($null -eq $retryProfiles[$name]) {
                throw (& $newError "RetryProfile '$name' is null. Each profile must be a hashtable with retry parameters.")
            }
            if ($retryProfiles[$name] -isnot [System.Collections.IDictionary]) {
                throw (& $newError "RetryProfile '$name' must be a hashtable or IDictionary.")
            }

            $values = Resolve-IdleRetryProfile -RetryProfile $retryProfiles[$name] -Name $name
            & $warnUnknownKeys $retryProfiles[$name] @($values.Keys | Sort-Object) "RetryProfile '$name'"
        }
    }

    $defaultProfile = $ExecutionOptions['DefaultRetryProfile']
    if ($null -eq $defaultProfile) {
        return
    }
    if ([string]::IsNullOrWhiteSpace([string]$defaultProfile)) {
        throw (& $newError 'ExecutionOptions.DefaultRetryProfile must not be an empty string.')
    }
    if ($null -eq $retryProfiles) {
        Write-Warning "ExecutionOptions: DefaultRetryProfile '$defaultProfile' has no effect, because there are no RetryProfiles. The default values are used."
    }
    elseif (-not $retryProfiles.Contains([string]$defaultProfile)) {
        throw (& $newError "DefaultRetryProfile '$defaultProfile' references a profile that does not exist in RetryProfiles.")
    }
}
