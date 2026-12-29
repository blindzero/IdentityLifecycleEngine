function Get-IdleExchangeOnlineTokenExpiry {
    <#
    .SYNOPSIS
    Reads the time when an access token expires, or returns $null if the token does not contain it.

    .DESCRIPTION
    Get-ConnectionInformation returns the year 9999 for a connection with an access token. So the provider reads
    the claim exp itself. It uses the value only to close old connections, never to accept a token.

    .PARAMETER AccessToken
    Access token of the auth session.
    #>
    [CmdletBinding()]
    [OutputType([datetimeoffset])]
    param(
        [Parameter(Mandatory)]
        [string] $AccessToken
    )

    $parts = $AccessToken.Split('.')
    if ($parts.Count -ne 3) {
        return $null
    }

    try {
        $payload = $parts[1].Replace('-', '+').Replace('_', '/')
        $payload = $payload.PadRight([int][math]::Ceiling($payload.Length / 4) * 4, '=')
        $claims = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($payload)) | ConvertFrom-Json -ErrorAction Stop
        return [datetimeoffset]::FromUnixTimeSeconds([long]$claims.exp)
    }
    catch {
        # No details: the message could contain a part of the token.
        Write-Verbose 'The access token has no readable expiry time.'
        return $null
    }
}
