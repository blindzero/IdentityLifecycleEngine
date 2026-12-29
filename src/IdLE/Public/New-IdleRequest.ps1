function New-IdleRequest {
    <#
    .SYNOPSIS
    Creates a lifecycle request object.

    .DESCRIPTION
    The request contains the lifecycle event and the values for a workflow. Conditions and templates read them, for
    example Request.Intent.Department.

    .PARAMETER LifecycleEvent
    Name of the lifecycle event, for example Joiner, Mover or Leaver. It must be the same as in the workflow.

    .PARAMETER CorrelationId
    Identifier of the run, which is also in all events. Without this parameter, IdLE creates a new one.

    .PARAMETER Actor
    Person or system that started the request, for the audit.

    .PARAMETER IdentityKeys
    Hashtable with the keys of the identity, for example EmployeeId or UserPrincipalName.

    .PARAMETER Intent
    Hashtable with the values that the workflow sets or decides on, for example attributes.

    .PARAMETER Context
    Hashtable with other data of the host, only for reading. Context resolvers add their data during planning.

    .EXAMPLE
    New-IdleRequest -LifecycleEvent 'Leaver' -IdentityKeys @{ EmployeeId = '12345' }

    .EXAMPLE
    New-IdleRequest -LifecycleEvent 'Joiner' -Actor 'hr-system' -IdentityKeys @{ EmployeeId = '12345' } -Intent @{
        Department = 'Engineering'
        Title      = 'Engineer'
    }

    .OUTPUTS
    IdleLifecycleRequest
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $LifecycleEvent,

        [Parameter()]
        [string] $CorrelationId,

        [Parameter()]
        [string] $Actor,

        [Parameter()]
        [hashtable] $IdentityKeys = @{},

        [Parameter()]
        [hashtable] $Intent = @{},

        [Parameter()]
        [hashtable] $Context = @{}
    )

    # Use core-exported factory to construct the domain object. Keeps domain model inside IdLE.Core.
    New-IdleRequestObject @PSBoundParameters
}

