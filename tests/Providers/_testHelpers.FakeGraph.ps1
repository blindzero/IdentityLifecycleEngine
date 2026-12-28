Set-StrictMode -Version Latest

<#
.SYNOPSIS
Fake Microsoft Graph server for tests of the Entra ID provider.

.DESCRIPTION
Runs a small HTTP server on localhost, so that the real adapter (New-IdleEntraIDAdapter) can be tested including URLs,
JSON bodies, status codes, paging and batch requests. The server keeps its data in memory and is strict: it returns 400
for an invalid $filter, an unknown path or a missing required property. It returns only the properties in $select.

It covers only the requests that the adapter sends. It does not prove how the real Microsoft Graph responds.

This file is dot-sourced by the test files that need the server.
#>

function Start-IdleFakeGraph {
    <#
    .SYNOPSIS
    Starts the server and returns its state (BaseUri, Users, Groups, Units, Members, Faults, Requests).
    #>
    [CmdletBinding()]
    param()

    $newStore = { [hashtable]::Synchronized([System.Collections.Hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)) }

    $state = [hashtable]::Synchronized(@{
            Users    = & $newStore
            Groups   = & $newStore
            Units    = & $newStore
            # Key: '<group or unit id>|<user id>'
            Members  = & $newStore
            # Next responses that replace the normal ones: @{ Match = '<regex on "METHOD path">'; Status = 503; RequestId = '...' }
            Faults   = [System.Collections.ArrayList]::Synchronized([System.Collections.ArrayList]::new())
            Requests = [System.Collections.ArrayList]::Synchronized([System.Collections.ArrayList]::new())
            PageSize = 100
        })

    # Another process can take the free port before the listener starts, so try again with a new one.
    $listener = $null
    for ($attempt = 1; $null -eq $listener; $attempt++) {
        $probe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $probe.Start()
        $port = $probe.LocalEndpoint.Port
        $probe.Stop()

        $candidate = [System.Net.HttpListener]::new()
        $candidate.Prefixes.Add("http://localhost:$port/")
        try {
            $candidate.Start()
            $listener = $candidate
        }
        catch {
            if ($attempt -ge 5) { throw }
        }
    }

    $state.Listener = $listener
    $state.BaseUri = "http://localhost:$port/v1.0"

    $server = [powershell]::Create()
    $null = $server.AddScript({
            param($State)

            function New-Response([int] $Status, $Body) { @{ Status = $Status; Body = $Body } }
            function New-ErrorResponse([int] $Status, [string] $Code, [string] $Message) {
                New-Response $Status @{ error = @{ code = $Code; message = $Message } }
            }

            function Select-ByFilter($Items, [string] $Filter) {
                $literal = "'((?:[^']|'')*)'"
                if ($Filter -match "^(\w+) eq $literal$") {
                    $name, $value = $Matches[1], $Matches[2].Replace("''", "'")
                    return , @($Items | Where-Object { $_[$name] -eq $value })
                }
                if ($Filter -match "^startswith\((\w+),$literal\) or startswith\((\w+),$literal\)$") {
                    $name1, $value1, $name2, $value2 = $Matches[1], $Matches[2].Replace("''", "'"), $Matches[3], $Matches[4].Replace("''", "'")
                    return , @($Items | Where-Object {
                            "$($_[$name1])".StartsWith($value1, 'OrdinalIgnoreCase') -or "$($_[$name2])".StartsWith($value2, 'OrdinalIgnoreCase')
                        })
                }
                return $null
            }

            function Select-Property($Item, $Query) {
                if (-not $Query['$select']) { return $Item }
                $selected = @{}
                foreach ($name in $Query['$select'] -split ',') { $selected[$name] = $Item[$name] }
                return $selected
            }

            function Get-Collection($Items, $Query, [string] $Path) {
                if ($Query['$filter']) {
                    $Items = Select-ByFilter $Items $Query['$filter']
                    if ($null -eq $Items) { return New-ErrorResponse 400 'BadRequest' 'Invalid filter clause' }
                }
                $Items = @($Items | Sort-Object -Property { $_['id'] })
                $skip = [int]$Query['$skiptoken']
                $page = @($Items | Select-Object -Skip $skip -First $State.PageSize | ForEach-Object { Select-Property $_ $Query })
                $body = @{ value = $page }
                if ($skip + $State.PageSize -lt $Items.Count) {
                    $body['@odata.nextLink'] = "$($State.BaseUri)$Path`?`$skiptoken=$($skip + $State.PageSize)"
                }
                New-Response 200 $body
            }

            function Invoke-Request([string] $Method, [string] $PathAndQuery, $Body) {
                $path, $queryText = $PathAndQuery -split '\?', 2
                $query = [System.Web.HttpUtility]::ParseQueryString("$queryText")
                $line = "$Method $path"

                foreach ($fault in @($State.Faults)) {
                    if ($line -match $fault.Match) {
                        $State.Faults.Remove($fault)
                        $response = New-ErrorResponse $fault.Status 'FakeFault' "$($fault['Message'])"
                        $response.RequestId = $fault['RequestId']
                        $response.RetryAfter = $fault['RetryAfter']
                        return $response
                    }
                }

                $notFound = New-ErrorResponse 404 'Request_ResourceNotFound' 'Resource does not exist or one of its queried reference-property objects are not present.'

                switch -Regex ($line) {
                    '^GET /users$' { return Get-Collection @($State.Users.Values) $query $path }
                    '^POST /users$' {
                        foreach ($name in 'accountEnabled', 'displayName', 'mailNickname', 'passwordProfile', 'userPrincipalName') {
                            if ($null -eq $Body[$name]) { return New-ErrorResponse 400 'Request_BadRequest' "A value is required for property '$name'." }
                        }
                        if (@($State.Users.Values | Where-Object { $_['userPrincipalName'] -eq $Body['userPrincipalName'] }).Count) {
                            return New-ErrorResponse 400 'Request_BadRequest' 'Another object with the same value for property userPrincipalName already exists.'
                        }
                        $Body['id'] = [guid]::NewGuid().ToString()
                        $State.Users[$Body['id']] = $Body
                        return New-Response 201 $Body
                    }
                    '^\w+ /users/([^/]+)$' {
                        $id = $Matches[1]
                        if (-not $State.Users.ContainsKey($id)) { return $notFound }
                        switch ($Method) {
                            'GET' { return New-Response 200 (Select-Property $State.Users[$id] $query) }
                            'PATCH' { foreach ($name in $Body.Keys) { $State.Users[$id][$name] = $Body[$name] }; return New-Response 204 $null }
                            'DELETE' { $State.Users.Remove($id); return New-Response 204 $null }
                        }
                    }
                    '^POST /users/([^/]+)/revokeSignInSessions$' {
                        if (-not $State.Users.ContainsKey($Matches[1])) { return $notFound }
                        return New-Response 200 @{ value = $true }
                    }
                    '^GET /users/([^/]+)/memberOf/microsoft\.graph\.(group|administrativeUnit)$' {
                        $id = $Matches[1]
                        $store = if ($Matches[2] -eq 'group') { $State.Groups } else { $State.Units }
                        if (-not $State.Users.ContainsKey($id)) { return $notFound }
                        return Get-Collection @($store.Values | Where-Object { $State.Members.ContainsKey("$($_['id'])|$id") }) $query $path
                    }
                    '^GET /(groups|directory/administrativeUnits)$' {
                        $store = if ($Matches[1] -eq 'groups') { $State.Groups } else { $State.Units }
                        return Get-Collection @($store.Values) $query $path
                    }
                    '^GET /(groups|directory/administrativeUnits)/([^/]+)$' {
                        $store = if ($Matches[1] -eq 'groups') { $State.Groups } else { $State.Units }
                        if (-not $store.ContainsKey($Matches[2])) { return $notFound }
                        return New-Response 200 (Select-Property $store[$Matches[2]] $query)
                    }
                    '^POST /(groups|directory/administrativeUnits)/([^/]+)/members/\$ref$' {
                        $store = if ($Matches[1] -eq 'groups') { $State.Groups } else { $State.Units }
                        $id = $Matches[2]
                        if ("$($Body['@odata.id'])" -notmatch "^$([regex]::Escape($State.BaseUri))/(directoryObjects|users)/([^/]+)$") {
                            return New-ErrorResponse 400 'Request_BadRequest' 'Invalid reference.'
                        }
                        $userId = $Matches[2]
                        if (-not $store.ContainsKey($id) -or -not $State.Users.ContainsKey($userId)) { return $notFound }
                        if ($State.Members.ContainsKey("$id|$userId")) {
                            return New-ErrorResponse 400 'Request_BadRequest' "One or more added object references already exist for the following modified properties: 'members'."
                        }
                        $State.Members["$id|$userId"] = $true
                        return New-Response 204 $null
                    }
                    '^DELETE /(groups|directory/administrativeUnits)/([^/]+)/members/([^/]+)/\$ref$' {
                        $key = "$($Matches[2])|$($Matches[3])"
                        if (-not $State.Members.ContainsKey($key)) { return $notFound }
                        $State.Members.Remove($key)
                        return New-Response 204 $null
                    }
                    '^POST /\$batch$' {
                        $requests = @($Body['requests'])
                        if ($requests.Count -gt 20) { return New-ErrorResponse 400 'BadRequest' 'Too many requests in the batch.' }
                        $responses = foreach ($request in $requests) {
                            $result = Invoke-Request $request['method'] $request['url'] $request['body']
                            $entry = @{ id = $request['id']; status = $result.Status }
                            if ($null -ne $result.Body) { $entry['body'] = $result.Body }
                            $entry
                        }
                        return New-Response 200 @{ responses = @($responses) }
                    }
                }

                return New-ErrorResponse 400 'BadRequest' "Unknown request: $line"
            }

            while ($State.Listener.IsListening) {
                try { $context = $State.Listener.GetContext() } catch { break }
                try {
                    $request = $context.Request
                    $text = [System.IO.StreamReader]::new($request.InputStream, [System.Text.Encoding]::UTF8).ReadToEnd()
                    $body = if ($text) { $text | ConvertFrom-Json -AsHashtable } else { $null }
                    $pathAndQuery = $request.RawUrl -replace '^/v1\.0', ''
                    $null = $State.Requests.Add([pscustomobject]@{ Method = $request.HttpMethod; Url = $pathAndQuery; Body = $body })

                    $result = if ($request.Headers['Authorization'] -ne 'Bearer fake-token') {
                        New-ErrorResponse 401 'InvalidAuthenticationToken' 'Access token is empty or invalid.'
                    }
                    else {
                        Invoke-Request $request.HttpMethod $pathAndQuery $body
                    }
                }
                catch {
                    $result = New-ErrorResponse 500 'FakeGraphError' "$_"
                }

                $context.Response.StatusCode = $result.Status
                $context.Response.Headers['request-id'] = if ($result['RequestId']) { $result['RequestId'] } else { '00000000-0000-0000-0000-000000000001' }
                if ($result['RetryAfter']) { $context.Response.Headers['Retry-After'] = "$($result['RetryAfter'])" }
                if ($null -ne $result.Body) {
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes(($result.Body | ConvertTo-Json -Depth 10 -Compress))
                    $context.Response.ContentType = 'application/json'
                    $context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
                }
                $context.Response.Close()
            }
        }).AddArgument($state)

    $state.Server = $server
    $null = $server.BeginInvoke()
    return $state
}

function Stop-IdleFakeGraph {
    <#
    .SYNOPSIS
    Stops the server.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [hashtable] $Graph
    )

    if ($null -eq $Graph) { return }
    $Graph.Listener.Close()
    $Graph.Server.Dispose()
}
