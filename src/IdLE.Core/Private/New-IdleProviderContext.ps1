function New-IdleProviderContext {
    <#
    .SYNOPSIS
    Creates the object that provider handles use to find a provider and its auth session.

    .DESCRIPTION
    Planning uses it for context resolvers. Execution adds more properties and passes it to the step handlers.

    AcquireAuthSession(Name, Options) asks the AuthSessionBroker of the host. Providers and steps never authenticate
    themselves. The options must be data-only. They always contain CorrelationId and Actor, so that a broker can use them.

    .PARAMETER Providers
    Providers of the host, with the entry AuthSessionBroker.

    .PARAMETER CorrelationId
    Correlation ID of the request.

    .PARAMETER Actor
    Actor of the request.

    .OUTPUTS
    PSCustomObject with Providers, CorrelationId, Actor and AcquireAuthSession.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $Providers,

        [Parameter()]
        [AllowNull()]
        [object] $CorrelationId,

        [Parameter()]
        [AllowNull()]
        [object] $Actor
    )

    $context = [pscustomobject]@{
        Providers     = $Providers
        CorrelationId = $CorrelationId
        Actor         = $Actor
    }

    $context | Add-Member -MemberType ScriptMethod -Name AcquireAuthSession -Value {
        param(
            # An empty name requests the broker's default session (DefaultAuthSession).
            [Parameter(Mandatory)]
            [AllowEmptyString()]
            [string] $Name,

            [Parameter()]
            [AllowNull()]
            [hashtable] $Options
        )

        $broker = Get-IdlePropertyValue -Object $this.Providers -Name 'AuthSessionBroker'
        if ($null -eq $broker) {
            throw [System.InvalidOperationException]::new(
                'No AuthSessionBroker configured. Provide Providers.AuthSessionBroker to acquire auth sessions.'
            )
        }

        if ($null -eq $Options) { $Options = @{} }
        Assert-IdleNoScriptBlockInAuthSessionOptions -InputObject $Options -Path 'AuthSessionOptions'

        # Copy options to avoid mutating caller-owned hashtables.
        $optionsCopy = Copy-IdleDataObject -Value $Options
        foreach ($key in 'CorrelationId', 'Actor') {
            if (-not [string]::IsNullOrEmpty($this.$key)) { $optionsCopy[$key] = $this.$key }
        }

        return Request-IdleAuthSession -Broker $broker -Name $Name -Options $optionsCopy
    }

    return $context
}
