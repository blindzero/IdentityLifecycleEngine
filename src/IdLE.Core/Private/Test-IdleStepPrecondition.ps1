Set-StrictMode -Version Latest

function Test-IdleStepPrecondition {
    <#
    .SYNOPSIS
    Evaluates the Precondition of a step at execution time.

    .DESCRIPTION
    A precondition that cannot be evaluated (e.g. a missing path) counts as not met. It must not throw: steps
    that already ran would be missing in the execution result.

    .PARAMETER Precondition
    Condition node of the step.

    .PARAMETER Context
    Evaluation context with Plan, Request and State.

    .PARAMETER StepName
    Name of the step, used in the reason.

    .OUTPUTS
    PSCustomObject with Passed and Reason. Reason is set only if the precondition could not be evaluated.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Precondition,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $StepName
    )

    if ($Precondition -isnot [System.Collections.IDictionary]) {
        return [pscustomobject]@{ Passed = $false; Reason = 'Precondition is not a condition node (hashtable).' }
    }

    try {
        $condition = [hashtable]$Precondition
        Assert-IdleConditionPathsResolvable -Condition $condition -Context $Context -StepName $StepName -Source 'Precondition' -ExcludeExistsOperatorPaths
        return [pscustomobject]@{ Passed = [bool](Test-IdleCondition -Condition $condition -Context $Context); Reason = $null }
    }
    catch {
        return [pscustomobject]@{ Passed = $false; Reason = $_.Exception.Message }
    }
}
