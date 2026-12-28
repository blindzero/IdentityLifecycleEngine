function Test-IdleWorkflow {
    <#
    .SYNOPSIS
    Validates an IdLE workflow definition file.

    .DESCRIPTION
    Loads and strictly validates a workflow definition (PSD1): its structure and the With keys of all steps in Steps and
    OnFailureSteps. Unknown and missing With keys are errors, including nested keys. All findings are reported in one
    exception.

    The check is static. It does not check With values and does not resolve templates; New-IdlePlan does this for a
    concrete request. Step types without loaded metadata (for example from a step pack that is not imported) write a
    warning, and their With keys are not checked.

    .PARAMETER WorkflowPath
    Path to the workflow definition file (PSD1).

    .PARAMETER Request
    Optional lifecycle request for validating compatibility (LifecycleEvent match).

    .EXAMPLE
    Test-IdleWorkflow -WorkflowPath ./workflows/joiner.psd1 -Request $request

    .EXAMPLE
    Import-Module IdLE, Contoso.IdLE.Steps
    Test-IdleWorkflow -WorkflowPath ./workflows/joiner.psd1

    Imports a custom step pack first, so that the With keys of its steps are checked too.

    .OUTPUTS
    System.Object
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $WorkflowPath,

        [Parameter()]
        [AllowNull()]
        [object] $Request
    )

    # Delegate validation to IdLE.Core to keep the meta module thin and stable.
    $wf = Test-IdleWorkflowDefinitionObject -WorkflowPath $WorkflowPath -Request $Request -IncludeStepInputs

    # Test-* cmdlets typically return a small report object instead of the full definition.
    return [pscustomobject]@{
        IsValid        = $true
        WorkflowName   = $wf.Name
        LifecycleEvent = $wf.LifecycleEvent
        StepCount      = @($wf.Steps).Count
    }
}
