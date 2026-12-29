function Request-IdleAuthSession {
    <#
    .SYNOPSIS
    Asks the AuthSessionBroker for an auth session.

    .DESCRIPTION
    Every session request of the engine passes through this function, during planning and during execution.

    The broker decides explicitly which identity is used. A broker that returns $null fails, because a provider
    could otherwise run with an identity that nobody selected. To use the identity of the host process, the broker
    returns a value with AuthSessionType = 'HostProcess'. Providers receive it as an object with the type name
    IdLE.HostProcessAuthSession.

    .PARAMETER Broker
    AuthSessionBroker of the host.

    .PARAMETER Name
    Name of the session. An empty name requests the default session of the broker.

    .PARAMETER Options
    Data-only options that select the session.

    .OUTPUTS
    Auth session of the broker, never $null.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Broker,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Name,

        [Parameter()]
        [AllowNull()]
        [hashtable] $Options
    )

    if ($null -eq $Broker.PSObject.Methods['AcquireAuthSession']) {
        throw [System.InvalidOperationException]::new(
            'AuthSessionBroker must provide an AcquireAuthSession(Name, Options) method.'
        )
    }

    $session = $Broker.AcquireAuthSession($Name, $Options)

    if ($null -eq $session) {
        $label = if ([string]::IsNullOrEmpty($Name)) { 'the default auth session' } else { "auth session '$Name'" }
        throw [System.InvalidOperationException]::new(
            "AuthSessionBroker returned `$null for $label. Return a session, or @{ AuthSessionType = 'HostProcess' } to use the identity of the host process."
        )
    }

    if ([string](Get-IdlePropertyValue -Object $session -Name 'AuthSessionType') -eq 'HostProcess') {
        return New-IdleHostProcessAuthSession
    }

    return $session
}
