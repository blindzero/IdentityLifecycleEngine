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

    $eventType = if ($With.ContainsKey('Type')) { [string]$With.Type } else { 'IdLE.Step.EmitEvent.Emitted' }

    $Context.EventSink.WriteEvent($eventType, $message, [string]$Step.Name, @{ StepType = [string]$Step.Type }, [string]$With.Level)
}
