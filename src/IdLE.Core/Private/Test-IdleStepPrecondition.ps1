Set-StrictMode -Version Latest

function Test-IdleStepPrecondition {
    <#
    .SYNOPSIS
    Evaluates the Precondition of a step at execution time.

    .DESCRIPTION
    A precondition that cannot be evaluated (e.g. a missing path) counts as not met. It must not throw: steps
    that already ran would be missing in the execution result.

    During the evaluation, Request.Context.Current is the context of the provider and the auth session of the step
    (With.Provider, and With.AuthSessionName or 'Default'). If the host has set Current itself, it is not changed.

    .PARAMETER Step
    Plan step with Name, With and Precondition.

    .PARAMETER Context
    Evaluation context with Plan, Request and State.

    .OUTPUTS
    PSCustomObject with Passed and Reason. Reason is set only if the precondition could not be evaluated.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Step,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Context
    )

    $precondition = Get-IdlePropertyValue -Object $Step -Name 'Precondition'
    if ($precondition -isnot [System.Collections.IDictionary]) {
        return [pscustomobject]@{ Passed = $false; Reason = 'Precondition is not a condition node (hashtable).' }
    }

    $requestContext = Get-IdlePropertyValue -Object (Get-IdlePropertyValue -Object $Context -Name 'Request') -Name 'Context'
    $setsCurrent = $requestContext -is [System.Collections.IDictionary] -and -not $requestContext.Contains('Current')

    try {
        if ($setsCurrent) {
            $with = Get-IdlePropertyValue -Object $Step -Name 'With'
            $alias = [string](Get-IdlePropertyValue -Object $with -Name 'Provider')
            $sessionName = [string](Get-IdlePropertyValue -Object $with -Name 'AuthSessionName')
            if ([string]::IsNullOrWhiteSpace($sessionName)) { $sessionName = 'Default' }

            $current = $null
            if (-not [string]::IsNullOrWhiteSpace($alias)) {
                $current = $requestContext
                foreach ($key in 'Providers', $alias, $sessionName) {
                    $current = Get-IdlePropertyValue -Object $current -Name $key
                }
            }
            $requestContext['Current'] = $current
        }

        $condition = [hashtable]$precondition
        $stepName = [string](Get-IdlePropertyValue -Object $Step -Name 'Name')
        Assert-IdleConditionPathsResolvable -Condition $condition -Context $Context -StepName $stepName -Source 'Precondition' -ExcludeExistsOperatorPaths
        return [pscustomobject]@{ Passed = [bool](Test-IdleCondition -Condition $condition -Context $Context); Reason = $null }
    }
    catch {
        return [pscustomobject]@{ Passed = $false; Reason = $_.Exception.Message }
    }
    finally {
        if ($setsCurrent) { $requestContext.Remove('Current') }
    }
}
