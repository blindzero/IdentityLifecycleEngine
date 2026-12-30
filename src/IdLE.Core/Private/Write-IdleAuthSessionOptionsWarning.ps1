Set-StrictMode -Version Latest

function Write-IdleAuthSessionOptionsWarning {
    <#
    .SYNOPSIS
    Warns if With.AuthSessionOptions has no effect, because With.AuthSessionName is missing.

    .DESCRIPTION
    Without a name, the broker returns its default session. The step or context resolver then runs with another
    identity than its options suggest.

    .PARAMETER With
    With of a step or context resolver, with resolved templates and defaults.

    .PARAMETER Source
    Start of the message, for example "Step 'Disable account'".
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Collections.IDictionary] $With,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Source
    )

    $options = $With['AuthSessionOptions']
    if ($options -is [System.Collections.IDictionary] -and $options.PSBase.Count -gt 0 -and [string]::IsNullOrWhiteSpace([string]$With['AuthSessionName'])) {
        Write-Warning "${Source}: With.AuthSessionOptions has no effect without With.AuthSessionName. The default auth session is used."
    }
}
