function ConvertTo-IdleExchangeOnlineSession {
    <#
    .SYNOPSIS
    Reads the values for Connect-ExchangeOnline from an auth session.

    .DESCRIPTION
    Returns $null for the session type HostProcess: the provider then uses the connection that the host opened.
    Every other form that has no token, or no organization and no user, fails. The provider must not use the
    connection of the host if the broker did not select it.

    .PARAMETER AuthSession
    Auth session of the broker. $null is only for direct calls of the provider: the engine rejects a broker that
    returns $null.

    .OUTPUTS
    Hashtable with AccessToken and Organization or UserPrincipalName, or $null.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $AuthSession
    )

    if ($null -eq $AuthSession -or $AuthSession.PSObject.TypeNames -contains 'IdLE.HostProcessAuthSession') {
        return $null
    }

    $expected = "Expected: an object with AccessToken (or the method GetAccessToken()) and Organization or UserPrincipalName, or the session type 'HostProcess'."

    $token = $null
    if ($null -ne $AuthSession.PSObject.Properties['AccessToken']) {
        $token = [string]$AuthSession.AccessToken
    }
    elseif ($null -ne $AuthSession.PSObject.Methods['GetAccessToken']) {
        $token = [string]$AuthSession.GetAccessToken()
    }

    if ([string]::IsNullOrWhiteSpace($token)) {
        throw "Exchange Online: the auth session has no access token. $expected"
    }

    $session = @{ AccessToken = $token }

    # Connect-ExchangeOnline needs one of them for a token.
    foreach ($name in 'Organization', 'UserPrincipalName') {
        $property = $AuthSession.PSObject.Properties[$name]
        if ($null -ne $property -and -not [string]::IsNullOrWhiteSpace([string]$property.Value)) {
            $session[$name] = [string]$property.Value
        }
    }

    if ($session.Count -lt 2) {
        throw "Exchange Online: the auth session has an access token, but no Organization or UserPrincipalName. $expected"
    }

    return $session
}
