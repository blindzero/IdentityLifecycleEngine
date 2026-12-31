function New-IdleEntraIDAdapter {
    <#
    .SYNOPSIS
    Creates the adapter that sends requests to Microsoft Graph.

    .DESCRIPTION
    - Connect(AuthSession) returns the adapter for the access token of an auth session. Every public method of the
      provider calls it once and uses the result for all requests.
    - Invoke(Method, Path, Body, AllowNotFound) sends a request and returns the response.
    - InvokeChange(Method, Path, Body) sends a change. Returns $false if there was nothing to change.
    - GetAll(Path) returns the items of all pages.

    .PARAMETER AccessToken
    Access token for Microsoft Graph.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $AccessToken
    )

    $adapter = [pscustomobject]@{
        PSTypeName  = 'IdLE.EntraIDAdapter'
        BaseUri     = 'https://graph.microsoft.com/v1.0'
        AccessToken = $AccessToken
    }

    $adapter | Add-Member -MemberType ScriptMethod -Name Connect -Value {
        param([object] $AuthSession)

        if ($null -eq $AuthSession) {
            throw 'Entra ID needs an auth session with an access token for Microsoft Graph.'
        }

        $token = if ($AuthSession -is [string]) {
            $AuthSession
        }
        elseif ($null -ne $AuthSession.PSObject.Properties['AccessToken']) {
            $AuthSession.AccessToken
        }
        elseif ($null -ne $AuthSession.PSObject.Methods['GetAccessToken']) {
            $AuthSession.GetAccessToken()
        }
        elseif ($AuthSession -is [pscredential]) {
            $AuthSession.GetNetworkCredential().Password
        }
        else {
            throw 'AuthSession format not recognized. Expected: string token, object with AccessToken property, object with GetAccessToken() method, or PSCredential.'
        }

        if ([string]::IsNullOrWhiteSpace($token)) {
            throw 'Entra ID: the auth session has no access token.'
        }
        return New-IdleEntraIDAdapter -AccessToken $token
    }

    $adapter | Add-Member -MemberType ScriptMethod -Name Invoke -Value {
        param(
            [string] $Method,

            # Path after the version, or the complete URL of the next page.
            [string] $Path,

            [object] $Body,

            # Return $null for status 404.
            [bool] $AllowNotFound
        )

        $request = @{
            Method      = $Method
            Uri         = if ($Path.StartsWith('https://')) { $Path } else { "$($this.BaseUri)$Path" }
            Headers     = @{
                'Authorization' = "Bearer $($this.AccessToken)"
                'Content-Type'  = 'application/json'
            }
            ErrorAction = 'Stop'
        }
        if ($null -ne $Body) {
            # Before PowerShell 7.4, Invoke-RestMethod does not send UTF-8. Escaped characters do not depend on the encoding.
            $request['Body'] = $Body | ConvertTo-Json -Depth 10 -Compress -EscapeHandling EscapeNonAscii
        }

        try {
            return Invoke-RestMethod @request
        }
        catch {
            $statusCode = $null
            $message = 'Graph API request failed'

            # Connection errors have no property Response.
            $response = Get-IdleEntraIDGraphResponseProperty -InputObject $_.Exception -PropertyName 'Response'
            if ($null -ne $response) {
                $statusCode = [int]$response.StatusCode
                $message += " | Status: $statusCode"
                foreach ($header in @{ Name = 'request-id'; Label = 'RequestId' }, @{ Name = 'Retry-After'; Label = 'RetryAfter' }) {
                    $values = $null
                    if ($null -ne $response.Headers -and $response.Headers.TryGetValues($header.Name, [ref] $values)) {
                        $message += " | $($header.Label): $(@($values)[0])"
                    }
                }
            }

            if ($AllowNotFound -and $statusCode -eq 404) {
                return $null
            }

            $graphMessage = $null
            if ($null -ne $_.ErrorDetails) {
                try {
                    $details = $_.ErrorDetails.Message | ConvertFrom-Json -ErrorAction Stop
                    $graphError = Get-IdleEntraIDGraphResponseProperty -InputObject $details -PropertyName 'error'
                    $graphMessage = Get-IdleEntraIDGraphResponseProperty -InputObject $graphError -PropertyName 'message'
                }
                catch {
                    Write-Verbose 'The Graph error response is not valid JSON.'
                }
            }

            if ($Method -eq 'POST' -and $Path -eq '/users') {
                # After most errors, it is not known if the new account was created. The next attempt would find it, and a
                # generated password would be lost. Only throttling says that Graph did not process the request.
                $isTransient = $statusCode -eq 429
            }
            elseif ($null -ne $statusCode) {
                $isTransient = Test-IdleEntraIDTransientStatus -Status $statusCode
            }
            else {
                # The connection failed (DNS, refused, interrupted) or the request timed out. Certificate errors also have no
                # response, but a retry does not fix them.
                $cause = $_.Exception.InnerException
                $isInterrupted = $cause -is [System.Net.Sockets.SocketException] -or $cause -is [System.IO.IOException]
                $isTransient = $isInterrupted -or $_.Exception -is [System.OperationCanceledException] -or $_.Exception.Message -match 'timeout|timed out'
            }

            # The message has no details of the original error, because they can contain sensitive data.
            $exception = [System.Exception]::new($message, $_.Exception)
            $exception.Data['IdLE.EntraID.NoChange'] = Test-IdleEntraIDNoChange -Method $Method -Status $statusCode -Message $graphMessage
            if ($isTransient) {
                $exception.Data['Idle.IsTransient'] = $true
            }
            throw $exception
        }
    }

    $adapter | Add-Member -MemberType ScriptMethod -Name InvokeChange -Value {
        param([string] $Method, [string] $Path, [object] $Body)

        try {
            $null = $this.Invoke($Method, $Path, $Body)
            return $true
        }
        catch {
            # PowerShell wraps an exception of a script method, so the marker is on an inner exception.
            for ($current = $_.Exception; $null -ne $current; $current = $current.InnerException) {
                if ($current.Data['IdLE.EntraID.NoChange'] -eq $true) { return $false }
            }
            throw
        }
    }

    $adapter | Add-Member -MemberType ScriptMethod -Name GetAll -Value {
        param([string] $Path)

        while (-not [string]::IsNullOrWhiteSpace($Path)) {
            $page = $this.Invoke('GET', $Path)
            Get-IdleEntraIDGraphResponseProperty -InputObject $page -PropertyName 'value'
            $Path = Get-IdleEntraIDGraphResponseProperty -InputObject $page -PropertyName '@odata.nextLink'
        }
    }

    return $adapter
}
