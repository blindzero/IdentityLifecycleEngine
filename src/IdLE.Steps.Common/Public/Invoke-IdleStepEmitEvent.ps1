function Invoke-IdleStepEmitEvent {
    <#
    .SYNOPSIS
    Writes an event with your own text.

    .DESCRIPTION
    The step changes nothing in a target system. The event is in the result of the run, and the event sink of the host gets it
    too.

    .PARAMETER With
    Keys of With in the workflow:
    - Message: Text of the event. Default: `Event emitted by step '...'.` with the name of the step.
    - Type: Event type, for example `Contoso.Joiner.Notified`. The prefix `IdLE.` is reserved. `Information`, `Warning`, `Error` and `Custom` are not allowed. Default: `IdLE.Step.EmitEvent.Emitted`.
    - Level: Level of the event.

    .PARAMETER Context
    Execution context created by the engine.

    .PARAMETER Step
    Plan step (Name, Type). The step uses the name and the type for the event.

    .EXAMPLE
    @{
      Name = 'Report joiner'
      Type = 'IdLE.Step.EmitEvent'
      With = @{
        Type    = 'Contoso.Joiner.Completed'
        Message = 'The account of {{Request.Intent.GivenName}} is ready.'
      }
    }

    .OUTPUTS
    None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Context,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable] $With,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Step
    )

    $message = if ($With.ContainsKey('Message')) { [string]$With.Message } else { "Event emitted by step '$([string]$Step.Name)'." }

    $eventType = 'IdLE.Step.EmitEvent.Emitted'
    if ($With.ContainsKey('Type')) {
        $eventType = [string]$With.Type
        # 'IdLE.*' event types are reserved for events emitted by IdLE itself.
        if ($eventType.StartsWith('IdLE.', [System.StringComparison]::OrdinalIgnoreCase)) {
            throw [System.ArgumentException]::new(
                "ReservedNamespace: Event type '$eventType' uses the reserved prefix 'IdLE.'. Workflow-defined event types must not start with 'IdLE.'.",
                'With.Type'
            )
        }
    }

    $Context.EventSink.WriteEvent($eventType, $message, [string]$Step.Name, @{ StepType = [string]$Step.Type }, [string]$With.Level)
}
