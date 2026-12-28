Set-StrictMode -Version Latest

# Runs the real provider with the real adapter against a fake Microsoft Graph server on localhost.

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\_testHelpers.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath '_testHelpers.FakeGraph.ps1')
    Import-IdleTestModule

    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module (Join-Path -Path $repoRoot -ChildPath 'src' 'IdLE.Provider.EntraID' 'IdLE.Provider.EntraID.psm1') -Force

    $script:Graph = Start-IdleFakeGraph
    $script:Token = 'fake-token'

    function New-TestProvider {
        param([string] $BaseUri = $script:Graph.BaseUri)

        $adapter = & (Get-Module -Name 'IdLE.Provider.EntraID') { param($Uri) New-IdleEntraIDAdapter -BaseUri $Uri } $BaseUri
        New-IdleEntraIDIdentityProvider -Adapter $adapter -AllowDelete
    }

    function Add-TestUser {
        param([string] $Upn, [hashtable] $Property = @{})

        $id = [guid]::NewGuid().ToString()
        $script:Graph.Users[$id] = @{ id = $id; userPrincipalName = $Upn; displayName = $Upn; accountEnabled = $true } + $Property
        return $id
    }

    function Add-TestContainer {
        param([string] $Store, [string] $Name)

        $id = [guid]::NewGuid().ToString()
        $script:Graph[$Store][$id] = @{ id = $id; displayName = $Name }
        return $id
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
}

AfterAll {
    Stop-IdleFakeGraph -Graph $script:Graph
}

Describe 'Entra ID provider with the real adapter and a fake Graph server' {
    BeforeEach {
        foreach ($listName in 'Users', 'Groups', 'Units', 'Members', 'Faults', 'Requests') { $script:Graph[$listName].Clear() }
        $script:Graph.PageSize = 100
        $script:Provider = New-TestProvider
    }

    Context 'Identity lifecycle' {
        It 'creates, changes, disables, enables and deletes a user' {
            $upn = 'ann@contoso.com'
            $script:Provider.CreateIdentity($upn, @{ DisplayName = 'Ann Müller'; Department = 'IT' }, $script:Token).Changed | Should -BeTrue
            $script:Provider.CreateIdentity($upn, @{ DisplayName = 'Ann Müller' }, $script:Token).Changed | Should -BeFalse
            $script:Graph.Users.Count | Should -Be 1
            $user = @($script:Graph.Users.Values)[0]
            $user['displayName'] | Should -Be 'Ann Müller'
            $user['mailNickname'] | Should -Be 'ann'

            $script:Provider.EnsureAttribute($upn, 'Department', 'HR', $script:Token).Changed | Should -BeTrue
            $script:Provider.EnsureAttribute($upn, 'Department', 'HR', $script:Token).Changed | Should -BeFalse
            $script:Provider.EnsureAttribute($upn, 'Department', $null, $script:Token).Changed | Should -BeTrue
            $user['department'] | Should -BeNullOrEmpty

            $script:Provider.DisableIdentity($upn, $script:Token).Changed | Should -BeTrue
            $script:Provider.DisableIdentity($upn, $script:Token).Changed | Should -BeFalse
            $user['accountEnabled'] | Should -BeFalse
            $script:Provider.EnableIdentity($upn, $script:Token).Changed | Should -BeTrue
            $script:Provider.RevokeSessions($upn, $script:Token).Changed | Should -BeTrue

            $script:Provider.DeleteIdentity($upn, $script:Token).Changed | Should -BeTrue
            $script:Provider.DeleteIdentity($upn, $script:Token).Changed | Should -BeFalse
            $script:Graph.Users.Count | Should -Be 0
        }

        It 'sets and clears <Name>, which the user lookup does not read' -ForEach @(
            @{ Name = 'UsageLocation'; Value = 'DE'; Empty = $null }
            @{ Name = 'BusinessPhones'; Value = @('+49 30 1'); Empty = @() }
        ) {
            $property = $Name.Substring(0, 1).ToLower() + $Name.Substring(1)
            $id = Add-TestUser -Upn 'ann@contoso.com' -Property @{ $property = $Empty }

            $script:Provider.EnsureAttribute($id, $Name, $null, $script:Token).Changed | Should -BeFalse
            $script:Provider.EnsureAttribute($id, $Name, $Value, $script:Token).Changed | Should -BeTrue
            $script:Provider.EnsureAttribute($id, $Name, $Value, $script:Token).Changed | Should -BeFalse
            $script:Graph.Users[$id][$property] | Should -Be $Value
            $script:Provider.EnsureAttribute($id, $Name, $null, $script:Token).Changed | Should -BeTrue
            $script:Graph.Users[$id][$property] | Should -BeNullOrEmpty
        }

        It 'removes a value from a list' {
            $id = Add-TestUser -Upn 'ann@contoso.com' -Property @{ businessPhones = @('1', '2') }

            $script:Provider.EnsureAttribute($id, 'BusinessPhones', @('1'), $script:Token).Changed | Should -BeTrue
            @($script:Graph.Users[$id]['businessPhones']) | Should -Be @('1')
        }

        It 'creates a user with a key that is not a UPN' {
            $script:Provider.CreateIdentity('emp-1001', @{ UserPrincipalName = 'ann@contoso.com' }, $script:Token).Changed | Should -BeTrue
            @($script:Graph.Users.Values)[0]['userPrincipalName'] | Should -Be 'ann@contoso.com'
        }

        It 'finds a user by <Name>' -ForEach @(
            @{ Name = 'UPN with an apostrophe'; Key = "pat.o'brien@contoso.com" }
            @{ Name = 'mail with an apostrophe'; Key = "mail.o'brien@contoso.com" }
            @{ Name = 'UPN with a plus sign'; Key = 'pat+test@contoso.com' }
        ) {
            $null = Add-TestUser -Upn 'other@contoso.com'
            $id = Add-TestUser -Upn "pat.o'brien@contoso.com" -Property @{ mail = "mail.o'brien@contoso.com" }
            if ($Key -like '*+*') { $id = Add-TestUser -Upn $Key }

            $script:Provider.ResolveIdentity($Key, $script:Token).id | Should -Be $id
        }

        It 'lists all pages, and searches for a name with an apostrophe' {
            $script:Graph.PageSize = 2
            1..5 | ForEach-Object { $null = Add-TestUser -Upn "user$_@contoso.com" }
            $null = Add-TestUser -Upn "o'brien@contoso.com"

            @($script:Provider.ListIdentities(@{}, $script:Token)).Count | Should -Be 6
            @($script:Provider.ListIdentities(@{ Search = "o'br" }, $script:Token)).Count | Should -Be 1
        }
    }

    Context 'Memberships of <Kind>' -ForEach @(
        @{ Kind = 'Group'; Store = 'Groups' }
        @{ Kind = 'AdministrativeUnit'; Store = 'Units' }
    ) {
        It 'grants and revokes, and reports no change when repeated' {
            $null = Add-TestUser -Upn 'ann@contoso.com'
            $id = Add-TestContainer -Store $Store -Name "Sales & Partner's Team"
            $byName = @{ Kind = $Kind; Id = "Sales & Partner's Team" }

            $script:Provider.GrantEntitlement('ann@contoso.com', $byName, $script:Token).Changed | Should -BeTrue
            $script:Provider.GrantEntitlement('ann@contoso.com', $byName, $script:Token).Changed | Should -BeFalse
            @($script:Provider.ListEntitlements('ann@contoso.com', $script:Token)).Id | Should -Be $id

            $script:Provider.RevokeEntitlement('ann@contoso.com', $byName, $script:Token).Changed | Should -BeTrue
            $script:Provider.RevokeEntitlement('ann@contoso.com', $byName, $script:Token).Changed | Should -BeFalse
            @($script:Provider.ListEntitlements('ann@contoso.com', $script:Token)).Count | Should -Be 0
        }

        It 'grants and revokes in bulk, and reports no change when repeated' {
            $null = Add-TestUser -Upn 'ann@contoso.com'
            # More than 20, because a batch request is limited to 20 changes.
            $entitlements = @(1..23 | ForEach-Object { @{ Kind = $Kind; Id = (Add-TestContainer -Store $Store -Name "c$_") } })

            foreach ($step in @(
                    @{ Method = 'BulkGrantEntitlements'; Changed = 23 }, @{ Method = 'BulkGrantEntitlements'; Changed = 0 }
                    @{ Method = 'BulkRevokeEntitlements'; Changed = 23 }, @{ Method = 'BulkRevokeEntitlements'; Changed = 0 }
                )) {
                $results = @($script:Provider.($step.Method)('ann@contoso.com', $entitlements, $script:Token))
                $results.Count | Should -Be 23
                @($results | Where-Object { $_.Error }).Count | Should -Be 0
                @($results | Where-Object { $_.Changed }).Count | Should -Be $step.Changed
            }
        }
    }

    Context 'Errors' {
        BeforeEach {
            # The request ID contains '404'. It must not be read as the status "not found".
            $script:Outage = @{ Status = 503; RequestId = '8c1f4042-0000-4000-8000-000000000000' }
            $script:UserId = Add-TestUser -Upn 'ann@contoso.com'
            $script:GroupId = Add-TestContainer -Store 'Groups' -Name 'Sales'
            $script:UnitId = Add-TestContainer -Store 'Units' -Name 'Berlin'
        }

        It 'reports an outage as a transient error: <Name>' -ForEach @(
            @{ Name = 'read user'; Match = '^GET /users/'; Action = { $script:Provider.ResolveIdentity($script:UserId, $script:Token) } }
            @{ Name = 'read group'; Match = '^GET /groups/'; Action = { $script:Provider.ResolveGroup($script:GroupId, $script:Token) } }
            @{ Name = 'read administrative unit'; Match = '^GET /directory/'; Action = { $script:Provider.ResolveAdministrativeUnit($script:UnitId, $script:Token) } }
            @{ Name = 'delete user, lookup fails'; Match = '^GET /users/'; Action = { $script:Provider.DeleteIdentity($script:UserId, $script:Token) } }
            @{ Name = 'delete user, delete fails'; Match = '^DELETE /users/'; Action = { $script:Provider.DeleteIdentity($script:UserId, $script:Token) } }
            @{ Name = 'create user, lookup fails'; Match = '^GET /users'; Action = { $script:Provider.CreateIdentity('new@contoso.com', @{}, $script:Token) } }
            @{ Name = 'revoke group'; Match = '^DELETE /groups/'; Action = { $script:Provider.RevokeEntitlement($script:UserId, @{ Kind = 'Group'; Id = $script:GroupId }, $script:Token) } }
            @{ Name = 'revoke administrative unit'; Match = '^DELETE /directory/'; Action = { $script:Provider.RevokeEntitlement($script:UserId, @{ Kind = 'AdministrativeUnit'; Id = $script:UnitId }, $script:Token) } }
        ) {
            $null = $script:Graph.Faults.Add($script:Outage + @{ Match = $Match })

            $exception = Get-TestError -Action $Action

            $exception | Should -Not -BeNullOrEmpty
            $exception.Message | Should -BeLike '*Status: 503*'
            Test-TransientError -Exception $exception | Should -BeTrue
            @($script:Graph.Requests | Where-Object { $_.Method -eq 'POST' }).Count | Should -Be 0
        }

        It 'marks status <Status> as transient: <Transient>' -ForEach @(
            @{ Status = 429; Transient = $true }
            @{ Status = 408; Transient = $true }
            @{ Status = 500; Transient = $true }
            @{ Status = 400; Transient = $false }
            @{ Status = 403; Transient = $false }
        ) {
            $null = $script:Graph.Faults.Add(@{ Match = '^PATCH /users/'; Status = $Status; RetryAfter = 7; Message = 'secret detail' })

            $exception = Get-TestError -Action { $script:Provider.DisableIdentity($script:UserId, $script:Token) }

            $exception.Message | Should -BeLike "*Status: $Status*RetryAfter: 7*"
            $exception.Message | Should -Not -BeLike '*secret detail*'
            Test-TransientError -Exception $exception | Should -Be $Transient
        }

        It 'reports a server that is not reachable as a transient error' {
            $stopped = Start-IdleFakeGraph
            Stop-IdleFakeGraph -Graph $stopped
            $provider = New-TestProvider -BaseUri $stopped.BaseUri

            $exception = Get-TestError -Action { $provider.DeleteIdentity($script:UserId, $script:Token) }

            $exception.Message | Should -BeLike '*Graph API request failed*'
            Test-TransientError -Exception $exception | Should -BeTrue
        }

        It 'reports a rejected token, and does not mark it as transient' {
            $exception = Get-TestError -Action { $script:Provider.DeleteIdentity($script:UserId, 'wrong-token') }

            $exception.Message | Should -BeLike '*Status: 401*'
            $exception.Message | Should -Not -BeLike '*wrong-token*'
            Test-TransientError -Exception $exception | Should -BeFalse
        }

        It 'does not treat another 400 as "already a member"' {
            $null = $script:Graph.Faults.Add(@{ Match = '^POST /groups/'; Status = 400; Message = 'The source reference is invalid.' })

            { $script:Provider.GrantEntitlement($script:UserId, @{ Kind = 'Group'; Id = $script:GroupId }, $script:Token) } |
                Should -Throw '*Status: 400*'
        }
    }
}
