# Re-export authentication session broker functionality from IdLE.Core.
# This wrapper is necessary because PowerShell's Export-ModuleMember can only export
# functions defined in the current module's scope. The wrapper creates the function
# in IdLE's scope, allowing it to be exported.
#
# The function is named New-IdleAuthSession to provide a clean public API name,
# while the Core implementation remains as New-IdleAuthSessionBroker.

function New-IdleAuthSession {
    <#
    .SYNOPSIS
    Creates a broker that selects the auth session for each step.

    .DESCRIPTION
    Pass the broker in -Providers with the key AuthSessionBroker. A step selects its session with With.AuthSessionName
    and With.AuthSessionOptions, so the workflow contains no secrets.

    .PARAMETER SessionMap
    Hashtable that maps a selection to a session. The key is a hashtable with AuthSessionName, options, or both. The value
    is the session, or a hashtable with AuthSessionType and Credential.

    .PARAMETER DefaultAuthSession
    Session for steps that select no session, and for selections that are not in -SessionMap.

    .PARAMETER AuthSessionType
    Type of the sessions. Without this parameter, each value needs its own AuthSessionType.

    Valid values:
    - Credential: PSCredential, for example for Active Directory and Entra Connect
    - OAuth: access token, for example for Microsoft Graph
    - PSRemoting: session for PowerShell remoting
    - HostProcess: the identity of the host process. This type has no value.

    .EXAMPLE
    # One credential for all steps
    $authSessionBroker = New-IdleAuthSession -DefaultAuthSession $credential -AuthSessionType 'Credential'

    .EXAMPLE
    # Different types of sessions. Exchange Online also needs the organization or the user of the token.
    $exoSession = [pscustomobject]@{ AccessToken = $token; Organization = 'example.onmicrosoft.com' }
    $authSessionBroker = New-IdleAuthSession -SessionMap @{
        @{ AuthSessionName = 'AD' } = @{ AuthSessionType = 'Credential'; Credential = $adCred }
        @{ AuthSessionName = 'EXO' } = @{ AuthSessionType = 'OAuth'; Credential = $exoSession }
    }

    .EXAMPLE
    # Active Directory with the account of the host process, Entra ID with a token
    $authSessionBroker = New-IdleAuthSession -SessionMap @{
        @{ AuthSessionName = 'AD' } = @{ AuthSessionType = 'HostProcess' }
        @{ AuthSessionName = 'MicrosoftGraph' } = @{ AuthSessionType = 'OAuth'; Credential = $token }
    }

    .OUTPUTS
    PSCustomObject with the method AcquireAuthSession
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [AllowEmptyCollection()]
        [hashtable] $SessionMap,

        [Parameter()]
        [AllowNull()]
        [object] $DefaultAuthSession,

        [Parameter()]
        [ValidateSet('OAuth', 'PSRemoting', 'Credential', 'HostProcess')]
        [string] $AuthSessionType
    )

    # Delegate to IdLE.Core implementation.
    $params = @{}
    if ($PSBoundParameters.ContainsKey('SessionMap')) {
        $params['SessionMap'] = $SessionMap
    }
    if ($PSBoundParameters.ContainsKey('DefaultAuthSession')) {
        $params['DefaultAuthSession'] = $DefaultAuthSession
    }
    if ($PSBoundParameters.ContainsKey('AuthSessionType')) {
        $params['AuthSessionType'] = $AuthSessionType
    }

    return IdLE.Core\New-IdleAuthSessionBroker @params
}

