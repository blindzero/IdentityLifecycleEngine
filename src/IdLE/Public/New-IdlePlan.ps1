function New-IdlePlan {
    <#
    .SYNOPSIS
    Creates a plan from a lifecycle request and a workflow.

    .DESCRIPTION
    Checks the workflow, runs its context resolvers, evaluates the conditions and resolves the templates. The plan
    contains the steps with their values. Planning changes nothing in a target system.

    Planning fails with an error if the workflow is not valid, a value is missing or no provider supports a step.

    .PARAMETER WorkflowPath
    Path to the workflow file (.psd1).

    .PARAMETER Request
    The request from New-IdleRequest.

    .PARAMETER Providers
    Hashtable that maps each provider alias to its provider. The key AuthSessionBroker contains the broker for auth
    sessions. The plan keeps the map for Invoke-IdlePlan.

    .EXAMPLE
    $plan = New-IdlePlan -WorkflowPath ./workflows/joiner.psd1 -Request $request -Providers $providers

    .OUTPUTS
    System.Object
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $WorkflowPath,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Request,

        [Parameter()]
        [AllowNull()]
        [object] $Providers
    )

    # Keep meta module thin: delegate planning to IdLE.Core.
    return New-IdlePlanObject -WorkflowPath $WorkflowPath -Request $Request -Providers $Providers
}

