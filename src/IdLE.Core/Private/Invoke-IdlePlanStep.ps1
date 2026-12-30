Set-StrictMode -Version Latest

function Invoke-IdlePlanStep {
    <#
    .SYNOPSIS
    Runs one step of a plan, writes its events and returns its result.

    .DESCRIPTION
    Used for Steps and OnFailureSteps. The caller decides with the Status of the result if the next step runs.

    The State of a completed step is added to EvaluationContext.State, so that later steps can read it.

    .PARAMETER Step
    Step of the plan.

    .PARAMETER Index
    Position of the step, for the events.

    .PARAMETER Context
    Execution context.

    .PARAMETER EvaluationContext
    Hashtable with Plan, Request and State, for preconditions and templates.

    .PARAMETER StepRegistry
    Step registry (see Get-IdleStepRegistry).

    .PARAMETER ExecutionOptions
    Execution options of the host.

    .PARAMETER OnFailure
    The step is one of the OnFailureSteps. Only changes the names of the events.

    .OUTPUTS
    PSCustomObject (PSTypeName: IdLE.StepResult)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Step,

        [Parameter(Mandatory)]
        [int] $Index,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Context,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable] $EvaluationContext,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $StepRegistry,

        [Parameter()]
        [AllowNull()]
        [hashtable] $ExecutionOptions,

        [Parameter()]
        [switch] $OnFailure
    )

    $name = [string](Get-IdlePropertyValue -Object $Step -Name 'Name')
    $type = Get-IdlePropertyValue -Object $Step -Name 'Type'
    $label = if ($OnFailure) { "OnFailure step '$name'" } else { "Step '$name'" }
    # The events of a precondition have the same types in both lists.
    $eventTypes = if ($OnFailure) {
        @{
            NotApplicable = 'IdLE.OnFailure.StepNotApplicable'
            Started       = 'IdLE.OnFailure.StepStarted'
            Completed     = 'IdLE.OnFailure.StepCompleted'
            Failed        = 'IdLE.OnFailure.StepFailed'
        }
    }
    else {
        @{
            NotApplicable = 'IdLE.Step.NotApplicable'
            Started       = 'IdLE.Step.Started'
            Completed     = 'IdLE.Step.Completed'
            Failed        = 'IdLE.Step.Failed'
        }
    }

    $writeEvent = {
        param([string] $EventType, [string] $Message, [hashtable] $Data = @{}, [string] $Level = 'Information')
        $Context.EventSink.WriteEvent($EventType, $Message, $name, (@{ StepType = $type; Index = $Index } + $Data), $Level)
    }

    # Result of a step that did not complete.
    $newResult = {
        param([string] $Status, [string] $ErrorMessage, [int] $Attempts = 0, [object] $Source = $null)
        $result = [ordered]@{ PSTypeName = 'IdLE.StepResult'; Name = $name; Type = $type; Status = $Status }
        if ($Status -eq 'Failed') { $result.Error = $ErrorMessage }
        $result.Attempts = $Attempts
        $result.Source = $Source
        [pscustomobject]$result
    }

    # Conditions are evaluated during planning.
    if ([string](Get-IdlePropertyValue -Object $Step -Name 'Status') -eq 'NotApplicable') {
        & $writeEvent $eventTypes.NotApplicable "$label not applicable (condition not met)."
        return & $newResult 'NotApplicable'
    }

    # A precondition that cannot be evaluated counts as not met (fail closed).
    if ($null -ne (Get-IdlePropertyValue -Object $Step -Name 'Precondition')) {
        $check = Test-IdleStepPrecondition -Step $Step -Context $EvaluationContext
        if (-not $check.Passed) {
            $onPreconditionFalse = [string](Get-IdlePropertyValue -Object $Step -Name 'OnPreconditionFalse')
            if ([string]::IsNullOrWhiteSpace($onPreconditionFalse)) { $onPreconditionFalse = 'Blocked' }

            $data = @{ OnPreconditionFalse = $onPreconditionFalse }
            if ($null -ne $check.Reason) { $data.Reason = $check.Reason }
            & $writeEvent 'IdLE.Step.PreconditionFailed' "$label precondition check failed." $data 'Warning'

            $customEvent = Get-IdlePropertyValue -Object $Step -Name 'PreconditionEvent'
            if ($null -ne $customEvent) {
                $Context.EventSink.WriteEvent(
                    [string](Get-IdlePropertyValue -Object $customEvent -Name 'Type'),
                    [string](Get-IdlePropertyValue -Object $customEvent -Name 'Message'),
                    $name,
                    (Get-IdlePropertyValue -Object $customEvent -Name 'Data'),
                    [string](Get-IdlePropertyValue -Object $customEvent -Name 'Level')
                )
            }

            switch ($onPreconditionFalse) {
                'Fail' {
                    $message = "Precondition check failed. $($check.Reason)".TrimEnd()
                    & $writeEvent 'IdLE.Step.Failed' "$label failed (precondition check failed)." @{ Error = $message } 'Error'
                    return & $newResult 'Failed' $message
                }
                'Continue' {
                    return & $newResult 'PreconditionSkipped'
                }
                default {
                    & $writeEvent 'IdLE.Step.Blocked' "$label blocked (precondition check failed)." @{} 'Warning'
                    return & $newResult 'Blocked'
                }
            }
        }
    }

    & $writeEvent $eventTypes.Started "$label started."

    $source = $null
    # Counted by the operation, because a failed step has no retry result. 0: the step failed before its first attempt.
    $counter = @{ Attempts = 0 }
    try {
        $handler = Resolve-IdleStepHandler -StepType ([string]$type) -StepRegistry $StepRegistry
        $source = ConvertTo-IdleSourceInfo -Module $handler.Module

        # With templates that reference State are resolved now that the producing steps have run.
        $effectiveStep = Resolve-IdleDeferredStepWith -Step $Step -Request $EvaluationContext.Request -State $EvaluationContext.State

        # Fail before the first attempt if the handler does not follow the step contract or the provider is not supplied.
        $null = New-IdleStepHandlerArguments -Handler $handler -Step $effectiveStep -Context $Context

        # The arguments are built for every attempt, so that each attempt gets a new provider handle (auth session cache).
        $operation = {
            $counter.Attempts++
            $arguments = New-IdleStepHandlerArguments -Handler $handler -Step $effectiveStep -Context $Context
            & $handler @arguments
        }
        $retryParameters = Resolve-IdleStepRetryParameters -Step $Step -ExecutionOptions $ExecutionOptions
        $retry = Invoke-IdleWithRetry @retryParameters `
            -Operation $operation `
            -EventSink $Context.EventSink `
            -StepName $name `
            -OperationName $(if ($OnFailure) { 'OnFailureStepExecution' } else { 'StepExecution' }) `
            -DeterministicSeed "$($Context.CorrelationId)|$(if ($OnFailure) { 'OnFailure|' })$type|$name|$Index"

        # The engine owns the result shape; handlers report failures by throwing.
        $result = ConvertTo-IdleStepResult `
            -Output $retry.Value `
            -StepName $name `
            -StepType ([string]$type) `
            -Attempts $retry.Attempts `
            -Source $source `
            -StateSchema (Get-IdlePropertyValue -Object $Step -Name 'StateSchema')

        # Snapshot, so that later changes to the handler's objects do not leak into later steps.
        if ($null -ne $result.State) {
            $EvaluationContext.State[$name] = Copy-IdleDataObject -Value $result.State
        }

        & $writeEvent $eventTypes.Completed "$label completed."
        return $result
    }
    catch {
        $message = $_.Exception.Message
        & $writeEvent $eventTypes.Failed "$label failed." @{ Error = $message } 'Error'
        return & $newResult 'Failed' $message $counter.Attempts $source
    }
}
