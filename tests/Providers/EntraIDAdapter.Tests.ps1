Set-StrictMode -Version Latest

# Runs the provider with the real adapter. Only Invoke-RestMethod is replaced.
# These tests check the requests of the adapter and its handling of responses, not how Microsoft Graph behaves.

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\_testHelpers.ps1')
    Import-IdleTestModule

    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module (Join-Path -Path $repoRoot -ChildPath 'src' 'IdLE.Provider.EntraID' 'IdLE.Provider.EntraID.psm1') -Force

    function New-GraphError {
        # Builds the error that Invoke-RestMethod reports for an HTTP error status.
        param([int] $Status, [string] $RequestId = '00000000-0000-0000-0000-000000000001', [string] $Message = 'secret detail')

        $response = [System.Net.Http.HttpResponseMessage]::new($Status)
        $null = $response.Headers.TryAddWithoutValidation('request-id', $RequestId)
        $exception = [Microsoft.PowerShell.Commands.HttpResponseException]::new("Status $Status", $response)
        $record = [System.Management.Automation.ErrorRecord]::new($exception, 'WebCmdletWebResponseException', 'InvalidOperation', $null)
        $record.ErrorDetails = [System.Management.Automation.ErrorDetails]::new((@{ error = @{ message = $Message } } | ConvertTo-Json))
        return $record
    }

    function Get-TestError {
        param([scriptblock] $Action)

        try { $null = & $Action } catch { return $_.Exception }
        return $null
    }

    function Test-TransientError {
        param([System.Exception] $Exception)

        & (Get-Module -Name 'IdLE.Core') { param($e) Test-IdleTransientError -Exception $e } $Exception
    }

    $script:AlreadyMember = "One or more added object references already exist for the following modified properties: 'members'."
    $script:Id = '11111111-1111-4111-8111-111111111111'
}

Describe 'Entra ID provider with the real adapter' {
    BeforeEach {
        $script:Provider = New-IdleEntraIDIdentityProvider -AllowDelete
        $script:FailOn = $null
        $script:Failure = $null
        $script:UserProperty = @{}
        $script:NoUpn = $false
        $script:Calls = [System.Collections.Generic.List[object]]::new()

        Mock -ModuleName 'IdLE.Provider.EntraID' -CommandName 'Invoke-RestMethod' -MockWith {
            $path = $Uri.OriginalString -replace '^https://graph\.microsoft\.com/v1\.0', ''
            $call = "$Method $path"
            $script:Calls.Add([pscustomobject]@{ Call = $call; Body = $PesterBoundParameters['Body'] })
            if ($null -ne $script:FailOn -and $call -match $script:FailOn) { throw $script:Failure }

            $item = [pscustomobject](@{ id = $script:Id; displayName = 'Name'; accountEnabled = $true } + $script:UserProperty)
            if ($script:NoUpn -and $path -match 'filter=userPrincipalName') { return [pscustomobject]@{ value = @() } }
            if ($path -match '\$filter=') { return [pscustomobject]@{ value = @($item) } }
            if ($Method -eq 'GET') { return $item }
        }
    }

    It 'escapes the filter value: <Name>' -ForEach @(
        @{ Name = 'UPN'; Action = { $script:Provider.GetIdentity("pat.o'brien+x@contoso.com", 't') }; Expected = "userPrincipalName eq 'pat.o%27%27brien%2Bx%40contoso.com'" }
        @{ Name = 'mail'; Action = { $script:NoUpn = $true; $script:Provider.GetIdentity("o'brien@contoso.com", 't') }; Expected = "mail eq 'o%27%27brien%40contoso.com'" }
        @{ Name = 'search'; Action = { $script:Provider.ListIdentities(@{ Search = "o'br" }, 't') }; Expected = "startswith(displayName,'o%27%27br')" }
        @{ Name = 'group'; Action = { $script:Provider.ResolveEntitlement(@{ Kind = 'Group'; Id = "R&D Partner's" }, 't') }; Expected = "displayName eq 'R%26D%20Partner%27%27s'" }
        @{ Name = 'administrative unit'; Action = { $script:Provider.ResolveEntitlement(@{ Kind = 'AdministrativeUnit'; Id = "Partner's" }, 't') }; Expected = "displayName eq 'Partner%27%27s'" }
    ) {
        $null = & $Action

        $script:Calls[-1].Call | Should -BeLike "*$Expected*"
    }

    It 'reports an outage as a transient error if the request ID contains "404": <Name>' -ForEach @(
        @{ Name = 'read user'; Match = '^GET /users/'; Action = { $script:Provider.GetIdentity($script:Id, 't') } }
        @{ Name = 'read group'; Match = '^GET /groups/'; Action = { $script:Provider.ResolveEntitlement(@{ Kind = 'Group'; Id = $script:Id }, 't') } }
        @{ Name = 'read administrative unit'; Match = '^GET /directory/'; Action = { $script:Provider.ResolveEntitlement(@{ Kind = 'AdministrativeUnit'; Id = $script:Id }, 't') } }
        @{ Name = 'delete user, lookup fails'; Match = '^GET /users/'; Action = { $script:Provider.DeleteIdentity($script:Id, 't') } }
        @{ Name = 'delete user, delete fails'; Match = '^DELETE /users/'; Action = { $script:Provider.DeleteIdentity($script:Id, 't') } }
        @{ Name = 'create user, lookup fails'; Match = '^GET /users'; Action = { $script:Provider.CreateIdentity('new@contoso.com', @{}, 't') } }
        @{ Name = 'revoke group'; Match = '^DELETE /groups/'; Action = { $script:Provider.RevokeEntitlement($script:Id, @{ Kind = 'Group'; Id = $script:Id }, 't') } }
        @{ Name = 'revoke administrative unit'; Match = '^DELETE /directory/'; Action = { $script:Provider.RevokeEntitlement($script:Id, @{ Kind = 'AdministrativeUnit'; Id = $script:Id }, 't') } }
    ) {
        $script:FailOn = $Match
        $script:Failure = New-GraphError -Status 503 -RequestId '8c1f4042-0000-4000-8000-000000000000'

        $exception = Get-TestError -Action $Action

        $exception | Should -Not -BeNullOrEmpty
        $exception.Message | Should -BeLike '*Status: 503*'
        Test-TransientError -Exception $exception | Should -BeTrue
        @($script:Calls | Where-Object { $_.Call -like 'POST *' }).Count | Should -Be 0
    }

    It 'treats status 404 as "not found"' {
        $script:Failure = New-GraphError -Status 404

        $script:FailOn = '^DELETE '
        $script:Provider.DeleteIdentity($script:Id, 't').Changed | Should -BeFalse
        $script:Provider.RevokeEntitlement($script:Id, @{ Kind = 'Group'; Id = $script:Id }, 't').Changed | Should -BeFalse

        $script:FailOn = '.'
        $script:Provider.DeleteIdentity($script:Id, 't').Changed | Should -BeFalse
        { $script:Provider.GetIdentity($script:Id, 't') } | Should -Throw '*not found*'
    }

    It 'reports status 403 without details of the response, and not as transient' {
        $script:FailOn = '^PATCH '
        $script:Failure = New-GraphError -Status 403

        $exception = Get-TestError -Action { $script:Provider.DisableIdentity($script:Id, 'my-token') }

        $exception.Message | Should -BeLike '*Status: 403*'
        $exception.Message | Should -Not -Match 'secret detail|my-token'
        Test-TransientError -Exception $exception | Should -BeFalse
    }

    It 'reports a connection error as a transient error' {
        $script:FailOn = '.'
        $script:Failure = [System.Net.Http.HttpRequestException]::new('Connection refused', [System.Net.Sockets.SocketException]::new(111))

        $exception = Get-TestError -Action { $script:Provider.DeleteIdentity($script:Id, 't') }

        $exception.Message | Should -BeLike '*Graph API request failed*'
        Test-TransientError -Exception $exception | Should -BeTrue
    }

    It 'reports no change if the user already is a member: <_>' -ForEach 'Group', 'AdministrativeUnit' {
        $entitlement = @{ Kind = $_; Id = $script:Id }
        $script:FailOn = '^POST '
        $script:Failure = New-GraphError -Status 400 -Message $script:AlreadyMember
        $script:Provider.GrantEntitlement($script:Id, $entitlement, 't').Changed | Should -BeFalse

        $script:Failure = New-GraphError -Status 400 -Message 'Invalid reference.'
        { $script:Provider.GrantEntitlement($script:Id, $entitlement, 't') } | Should -Throw '*Status: 400*'
    }

    It 'reports no change in a batch if the user already is a member' {
        Mock -ModuleName 'IdLE.Provider.EntraID' -CommandName 'Invoke-RestMethod' -ParameterFilter { "$Uri" -like '*$batch' } -MockWith {
            $messages = $script:AlreadyMember, 'Invalid reference.'
            $index = 0
            [pscustomobject]@{
                responses = @(($Body | ConvertFrom-Json).requests | ForEach-Object {
                        [pscustomobject]@{ id = $_.id; status = 400; body = [pscustomobject]@{ error = [pscustomobject]@{ message = $messages[$index++] } } }
                    })
            }
        }
        $group = @{ Kind = 'Group'; Id = $script:Id }

        $results = @($script:Provider.BulkGrantEntitlements($script:Id, @($group, $group), 't'))

        $results.Changed | Should -Be @($false, $false)
        $results[0].Error | Should -BeNullOrEmpty
        $results[1].Error | Should -BeLike '*Invalid reference*'
    }

    It 'marks a failed batch request of <Method> (<Kind>) with status <Status> as transient: <Transient>' -ForEach @(
        @{ Method = 'BulkGrantEntitlements'; Kind = 'Group'; Status = 429; Transient = $true }
        @{ Method = 'BulkGrantEntitlements'; Kind = 'Group'; Status = 503; Transient = $true }
        @{ Method = 'BulkGrantEntitlements'; Kind = 'Group'; Status = 403; Transient = $false }
        @{ Method = 'BulkRevokeEntitlements'; Kind = 'Group'; Status = 429; Transient = $true }
        @{ Method = 'BulkRevokeEntitlements'; Kind = 'Group'; Status = 403; Transient = $false }
        @{ Method = 'BulkRevokeEntitlements'; Kind = 'AdministrativeUnit'; Status = 503; Transient = $true }
    ) {
        $script:BatchStatus = $Status
        Mock -ModuleName 'IdLE.Provider.EntraID' -CommandName 'Invoke-RestMethod' -ParameterFilter { "$Uri" -like '*$batch' } -MockWith {
            [pscustomobject]@{
                responses = @(($Body | ConvertFrom-Json).requests | ForEach-Object {
                        [pscustomobject]@{ id = $_.id; status = $script:BatchStatus; body = [pscustomobject]@{ error = [pscustomobject]@{ message = 'x' } } }
                    })
            }
        }

        $result = @($script:Provider.$Method($script:Id, @(@{ Kind = $Kind; Id = $script:Id }), 't'))[0]

        $result.Error | Should -BeLike "HTTP ${Status}*"
        $result.IsTransient | Should -Be $Transient
    }

    # Before, the provider read every group before the first batch, to check if it exists.
    It 'sends 45 changes in 3 batches and reads only the user' {
        Mock -ModuleName 'IdLE.Provider.EntraID' -CommandName 'Invoke-RestMethod' -ParameterFilter { "$Uri" -like '*$batch' } -MockWith {
            $requests = @(($Body | ConvertFrom-Json).requests)
            $script:Calls.Add([pscustomobject]@{ Call = "BATCH $($requests.Count)" })
            # Graph can answer in another order.
            [array]::Reverse($requests)
            [pscustomobject]@{ responses = @($requests | ForEach-Object { [pscustomobject]@{ id = $_.id; status = if ($_.url -like '*-000000000007/*') { 403 } else { 204 } } }) }
        }
        $groups = 1..45 | ForEach-Object { @{ Kind = 'Group'; Id = '00000000-0000-4000-8000-{0:d12}' -f $_ } }

        $results = @($script:Provider.BulkRevokeEntitlements($script:Id, $groups, 't'))

        $results.Count | Should -Be 45
        @($results | Where-Object { -not $_.Changed }).Entitlement.Id | Should -Be '00000000-0000-4000-8000-000000000007'
        @($script:Calls.Call | ForEach-Object { ($_ -split '\?')[0] }) | Should -Be @("GET /users/$($script:Id)", 'BATCH 20', 'BATCH 20', 'BATCH 5')
    }

    # Before PowerShell 7.4, Invoke-RestMethod replaces characters that are not in Latin-1.
    It 'sends only ASCII characters (regression)' {
        $null = $script:Provider.CreateIdentity('emp-1001', @{ UserPrincipalName = 'lukasz@contoso.com'; DisplayName = 'Łukasz Müller' }, 't')

        $body = @($script:Calls | Where-Object { $_.Call -eq 'POST /users' })[0].Body
        $body | Should -Match '^[\x20-\x7e]+$'
        ($body | ConvertFrom-Json).displayName | Should -BeExactly 'Łukasz Müller'
    }

    It 'reads all pages' {
        Mock -ModuleName 'IdLE.Provider.EntraID' -CommandName 'Invoke-RestMethod' -ParameterFilter { "$Uri" -like '*/users?*' } -MockWith {
            if ("$Uri" -like '*skiptoken=abc*') { return [pscustomobject]@{ value = @([pscustomobject]@{ id = 'c' }) } }
            [pscustomobject]@{ value = @([pscustomobject]@{ id = 'a' }, [pscustomobject]@{ id = 'b' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/users?$skiptoken=abc' }
        }

        $script:Provider.ListIdentities(@{}, 't') | Should -Be @('a', 'b', 'c')
    }

    It 'compares <Name> with the current value: <Current> -> <Desired>' -ForEach @(
        @{ Name = 'UsageLocation'; Current = 'DE'; Desired = $null; Changed = $true }
        @{ Name = 'UsageLocation'; Current = 'DE'; Desired = 'DE'; Changed = $false }
        @{ Name = 'BusinessPhones'; Current = @(); Desired = $null; Changed = $false }
        @{ Name = 'BusinessPhones'; Current = @('1'); Desired = @('1'); Changed = $false }
        @{ Name = 'BusinessPhones'; Current = @('1', '2'); Desired = @('1'); Changed = $true }
    ) {
        $property = $Name.Substring(0, 1).ToLower() + $Name.Substring(1)
        # The normal lookup does not return these properties. Only a request that selects the property does.
        Mock -ModuleName 'IdLE.Provider.EntraID' -CommandName 'Invoke-RestMethod' -ParameterFilter { "$Uri" -like "*select=$property" } -MockWith {
            [pscustomobject]@{ $property = $Current }
        }

        $script:Provider.EnsureAttribute($script:Id, $Name, $Desired, 't').Changed | Should -Be $Changed

        @($script:Calls | Where-Object { $_.Call -like 'PATCH *' }).Count | Should -Be ([int]$Changed)
    }

    # Before, the first account was used, so a step could change the wrong one.
    It 'fails if several accounts have the mail address (regression)' {
        Mock -ModuleName 'IdLE.Provider.EntraID' -CommandName 'Invoke-RestMethod' -ParameterFilter { "$Uri" -like '*filter=userPrincipalName*' } -MockWith { [pscustomobject]@{ value = @() } }
        Mock -ModuleName 'IdLE.Provider.EntraID' -CommandName 'Invoke-RestMethod' -ParameterFilter { "$Uri" -like '*filter=mail*' } -MockWith {
            [pscustomobject]@{ value = @([pscustomobject]@{ id = 'a' }, [pscustomobject]@{ id = 'b' }) }
        }

        { $script:Provider.DisableIdentity('shared@contoso.com', 't') } | Should -Throw "*Multiple users found with mail 'shared@contoso.com'*"
        { $script:Provider.CreateIdentity('shared@contoso.com', @{}, 't') } | Should -Throw '*Multiple users found*'
        @($script:Calls | Where-Object { $_.Call -notlike 'GET *' }).Count | Should -Be 0
    }

    # The first attempt can have created the account. The second one would find it, and the generated password would be lost.
    It 'marks an error of the creation of an account with status <Status> as transient: <Transient>' -ForEach @(
        @{ Status = 429; Transient = $true }
        @{ Status = 503; Transient = $false }
        @{ Status = 408; Transient = $false }
    ) {
        $script:FailOn = '^POST /users$'
        $script:Failure = New-GraphError -Status $Status -Message 'x'

        $exception = Get-TestError -Action { $script:Provider.CreateIdentity('emp-1001', @{ UserPrincipalName = 'ann@contoso.com' }, 't') }

        $exception | Should -Not -BeNullOrEmpty
        Test-TransientError -Exception $exception | Should -Be $Transient
    }

    # Before, every error with status 404 meant "the user does not exist".
    It 'does not create a user if the search fails with status 404' {
        $script:FailOn = '^GET /users\?'
        $script:Failure = New-GraphError -Status 404

        { $script:Provider.CreateIdentity('new@contoso.com', @{}, 't') } | Should -Throw '*Status: 404*'
        @($script:Calls | Where-Object { $_.Call -like 'POST *' }).Count | Should -Be 0
    }

    It 'creates a user with a key that is not a UPN' {
        $script:Provider.CreateIdentity('emp-1001', @{ UserPrincipalName = 'ann@contoso.com' }, 't').Changed | Should -BeTrue
        ($script:Calls[0].Body | ConvertFrom-Json).userPrincipalName | Should -Be 'ann@contoso.com'
    }
}
