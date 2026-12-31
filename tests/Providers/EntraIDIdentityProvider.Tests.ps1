Set-StrictMode -Version Latest

# Runs the provider with the real adapter. A small Microsoft Graph in memory answers the requests.
# The tests of requests and errors are in EntraIDAdapter.Tests.ps1.

BeforeDiscovery {
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\_testHelpers.ps1')
    Import-IdleTestModule

    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    foreach ($contract in 'IdentityProvider', 'ProviderCapabilities') {
        . (Join-Path -Path $repoRoot -ChildPath "tests/ProviderContracts/$contract.Contract.ps1")
    }
    Import-Module (Join-Path -Path $repoRoot -ChildPath 'src/IdLE.Provider.EntraID/IdLE.Provider.EntraID.psm1') -Force
}

Describe 'Entra ID provider' {
    BeforeAll {
        . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
        Import-IdleTestModule

        function New-TestGuid { [guid]::NewGuid().ToString() }

        # Adds a user, a group or an administrative unit and returns its object ID.
        function Add-GraphObject {
            param([string] $Collection, [hashtable] $Property = @{})

            $object = @{ id = New-TestGuid; members = @() }
            foreach ($name in $Property.Keys) { $object[$name] = $Property[$name] }
            $script:Graph[$Collection][$object.id] = $object
            return $object.id
        }

        function New-GraphError {
            param([int] $Status, [string] $Message)

            $response = [System.Net.Http.HttpResponseMessage]::new($Status)
            $record = [System.Management.Automation.ErrorRecord]::new(
                [Microsoft.PowerShell.Commands.HttpResponseException]::new("Status $Status", $response), 'Test', 'InvalidOperation', $null)
            $record.ErrorDetails = [System.Management.Automation.ErrorDetails]::new((@{ error = @{ message = $Message } } | ConvertTo-Json))
            return $record
        }

        # Returns the response of one request as Status and Body.
        function Get-GraphResponse {
            param([string] $Method, [string] $Path, [object] $Body)

            $script:Requests.Add("$Method $Path")
            $urlPath, $query = [uri]::UnescapeDataString($Path) -split '\?', 2
            $toObject = { param($o) [pscustomobject]$o }

            if ($urlPath -match '^/users/(?<id>[^/]+)/memberOf/microsoft\.graph\.(?<type>\w+)$') {
                $collection = @{ group = 'groups'; administrativeUnit = 'administrativeUnits' }[$Matches.type]
                $user = $Matches.id
                return @{ Status = 200; Body = [pscustomobject]@{ value = @($script:Graph[$collection].Values | Where-Object { $_.members -contains $user } | ForEach-Object { & $toObject $_ }) } }
            }
            if ($urlPath -match '^/users/[^/]+/revokeSignInSessions$') {
                return @{ Status = 200; Body = [pscustomobject]@{ value = $script:HasSessions } }
            }
            if ($urlPath -notmatch '^(/directory)?/(?<collection>\w+)(/(?<id>[^/]+)(?<members>/members(/(?<member>[^/]+))?/\$ref)?)?$') {
                return @{ Status = 400; Message = "Unknown request $Method $Path" }
            }
            $objects = $script:Graph[$Matches.collection]

            if (-not $Matches.ContainsKey('id')) {
                if ($Method -eq 'POST') {
                    $script:Created = $Body
                    $object = @{ id = New-TestGuid; members = @() }
                    foreach ($property in $Body.PSObject.Properties) { $object[$property.Name] = $property.Value }
                    $objects[$object.id] = $object
                    return @{ Status = 201; Body = & $toObject $object }
                }
                $found = @($objects.Values)
                if ($query -match "filter=(\w+) eq '([^']*)'") {
                    $name, $value = $Matches[1], $Matches[2]
                    $found = @($found | Where-Object { $_[$name] -eq $value })
                }
                return @{ Status = 200; Body = [pscustomobject]@{ value = @($found | ForEach-Object { & $toObject $_ }) } }
            }

            $object = $objects[$Matches.id]
            if ($null -eq $object) { return @{ Status = 404; Message = 'Not found.' } }

            if ($Matches.ContainsKey('members')) {
                $user = if ($Method -eq 'POST') { ($Body.'@odata.id' -split '/')[-1] } else { $Matches.member }
                $isMember = $object.members -contains $user
                if ($Method -eq 'POST') {
                    if ($isMember) { return @{ Status = 400; Message = "One or more added object references already exist for the following modified properties: 'members'." } }
                    $object.members += $user
                }
                else {
                    if (-not $isMember) { return @{ Status = 404; Message = 'Not a member.' } }
                    $object.members = @($object.members | Where-Object { $_ -ne $user })
                }
                return @{ Status = 204 }
            }

            switch ($Method) {
                'GET' { return @{ Status = 200; Body = & $toObject $object } }
                'PATCH' { foreach ($property in $Body.PSObject.Properties) { $object[$property.Name] = $property.Value } }
                'DELETE' { $objects.Remove($object.id) }
            }
            return @{ Status = 204 }
        }
    }

    BeforeEach {
        $script:Graph = @{ users = @{}; groups = @{}; administrativeUnits = @{} }
        $script:Requests = [System.Collections.Generic.List[string]]::new()
        $script:Created = $null
        $script:Token = $null
        $script:HasSessions = $true

        Mock -ModuleName 'IdLE.Provider.EntraID' -CommandName 'Invoke-RestMethod' -MockWith {
            $script:Token = $Headers.Authorization
            $path = "$Uri" -replace '^https://graph\.microsoft\.com/v1\.0', ''
            $content = if ($PesterBoundParameters.ContainsKey('Body')) { $Body | ConvertFrom-Json }

            if ($path -eq '/$batch') {
                return [pscustomobject]@{
                    responses = @(foreach ($request in $content.requests) {
                            $requestBody = if ($request.PSObject.Properties['body']) { $request.body }
                            $response = Get-GraphResponse -Method $request.method -Path $request.url -Body $requestBody
                            $message = if ($response.ContainsKey('Message')) { $response.Message }
                            [pscustomobject]@{ id = $request.id; status = $response.Status; body = [pscustomobject]@{ error = [pscustomobject]@{ message = $message } } }
                        })
                }
            }

            $response = Get-GraphResponse -Method $Method -Path $path -Body $content
            if ($response.Status -ge 400) { throw (New-GraphError -Status $response.Status -Message $response.Message) }
            if ($response.ContainsKey('Body')) { $response.Body }
        }

        $script:Provider = New-IdleEntraIDIdentityProvider -AllowDelete
        $script:User = Add-GraphObject users @{ userPrincipalName = 'ann@contoso.com'; mail = 'ann.smith@contoso.com'; displayName = 'Ann'; accountEnabled = $true; department = 'IT' }
    }

    Context 'Contracts' {
        BeforeEach {
            # The contract tests expect that a user with a new key exists.
            Mock -ModuleName 'IdLE.Provider.EntraID' -CommandName 'Invoke-RestMethod' -ParameterFilter { $Method -eq 'GET' -and "$Uri" -match '/users/[0-9a-f-]{36}\?' } -MockWith {
                $id = [regex]::Match("$Uri", '/users/([0-9a-f-]{36})').Groups[1].Value
                if (-not $script:Graph.users.ContainsKey($id)) { $script:Graph.users[$id] = @{ id = $id; accountEnabled = $true; displayName = 'User' } }
                [pscustomobject]$script:Graph.users[$id]
            }
        }

        # The generic entitlement contract is not used: it needs the kind 'Contract'.
        Invoke-IdleIdentityProviderContractTests -NewIdentityKey { [guid]::NewGuid().ToString() } -AuthSession 'token' -NewProvider {
            New-IdleEntraIDIdentityProvider
        }

        Invoke-IdleProviderCapabilitiesContractTests -ProviderFactory {
            New-IdleEntraIDIdentityProvider
        }
    }

    Context 'Capabilities' {
        It 'advertises the capabilities, and Delete only with AllowDelete' {
            $expected = @(
                'IdLE.Entitlement.Grant', 'IdLE.Entitlement.List', 'IdLE.Entitlement.Prune', 'IdLE.Entitlement.Revoke', 'IdLE.Identity.Attribute.Ensure'
                'IdLE.Identity.Create', 'IdLE.Identity.Disable', 'IdLE.Identity.Enable', 'IdLE.Identity.List', 'IdLE.Identity.Read', 'IdLE.Identity.RevokeSessions'
            )

            @((New-IdleEntraIDIdentityProvider).GetCapabilities() | Sort-Object) | Should -Be $expected
            @((New-IdleEntraIDIdentityProvider -AllowDelete).GetCapabilities() | Sort-Object) | Should -Be @($expected + 'IdLE.Identity.Delete' | Sort-Object)
        }

        It 'does not delete without AllowDelete' {
            { (New-IdleEntraIDIdentityProvider).DeleteIdentity($script:User, 'token') } | Should -Throw '*Delete capability is not enabled*'

            $script:Requests | Should -BeNullOrEmpty
        }
    }

    Context 'Auth session' {
        It 'accepts <Name>' -ForEach @(
            @{ Name = 'a text'; Session = { 'my-token' } }
            @{ Name = 'an object with AccessToken'; Session = { [pscustomobject]@{ AccessToken = 'my-token' } } }
            @{ Name = 'an object with GetAccessToken()'; Session = { [pscustomobject]@{} | Add-Member -MemberType ScriptMethod -Name GetAccessToken -Value { 'my-token' } -PassThru } }
            @{ Name = 'a PSCredential'; Session = { $s = [securestring]::new(); 'my-token'.ToCharArray() | ForEach-Object { $s.AppendChar($_) }; [pscredential]::new('x', $s) } }
        ) {
            $null = $script:Provider.GetIdentity($script:User, (& $Session))

            $script:Token | Should -Be 'Bearer my-token'
        }

        It 'rejects <Name> and sends no request' -ForEach @(
            @{ Name = 'no session (regression)'; Session = $null; Message = '*needs an auth session*' }
            @{ Name = 'an unknown object'; Session = [pscustomobject]@{ SomeProperty = 'value' }; Message = '*AuthSession format not recognized*' }
            @{ Name = 'the account of the host process'; Session = [pscustomobject]@{ PSTypeName = 'IdLE.HostProcessAuthSession' }; Message = '*AuthSession format not recognized*' }
            @{ Name = 'an empty token'; Session = [pscustomobject]@{ AccessToken = '' }; Message = '*no access token*' }
        ) {
            { $script:Provider.GetIdentity($script:User, $Session) } | Should -Throw $Message

            $script:Requests | Should -BeNullOrEmpty
        }
    }

    Context 'Lookup of a user' {
        It 'finds a user by <Name> and returns the attributes' -ForEach @(
            @{ Name = 'object ID'; Key = { $script:User } }
            @{ Name = 'object ID without hyphens'; Key = { $script:User.Replace('-', '') } }
            @{ Name = 'UPN'; Key = { 'ann@contoso.com' } }
            @{ Name = 'mail address'; Key = { 'ann.smith@contoso.com' } }
        ) {
            $identity = $script:Provider.GetIdentity((& $Key), 'token')

            $identity.IdentityKey | Should -Be (& $Key)
            $identity.Enabled | Should -BeTrue
            @($identity.Attributes.Keys | Sort-Object) | Should -Be @('Department', 'DisplayName', 'Mail', 'UserPrincipalName')
            $identity.Attributes.Department | Should -Be 'IT'
        }

        It 'does not take a part of a UPN as object ID (regression)' {
            $script:Graph.users['01234567-89ab-cdef-0123-456789abcdef'] = @{ id = '01234567-89ab-cdef-0123-456789abcdef'; displayName = 'Other account'; accountEnabled = $true }
            $upn = 'sync_0123456789abcdef0123456789abcdef@contoso.com'
            $null = Add-GraphObject users @{ userPrincipalName = $upn; displayName = 'Right account'; accountEnabled = $true }

            $script:Provider.GetIdentity($upn, 'token').Attributes.DisplayName | Should -Be 'Right account'
        }

        It 'rejects <Key>' -ForEach @(
            @{ Key = 'nobody@contoso.com'; Message = "*Identity with UPN/mail 'nobody@contoso.com' not found*" }
            @{ Key = '99999999-9999-4999-8999-999999999999'; Message = "*Identity with objectId '99999999-9999-4999-8999-999999999999' not found*" }
            @{ Key = 'emp-1001'; Message = '*not in a recognized format*' }
        ) {
            { $script:Provider.GetIdentity($Key, 'token') } | Should -Throw $Message
        }
    }

    Context 'Changes of a user' {
        It '<Method> reports a change only the first time' -ForEach @(
            @{ Method = 'DisableIdentity'; Arguments = @() }
            @{ Method = 'EnsureAttribute'; Arguments = @('DisplayName', 'New name') }
            @{ Method = 'EnsureAttribute'; Arguments = @('Department', $null) }
            @{ Method = 'EnsureAttribute'; Arguments = @('EmployeeId', '1001') }
            @{ Method = 'DeleteIdentity'; Arguments = @() }
        ) {
            $script:Provider.$Method.Invoke(@($script:User) + $Arguments + 'token').Changed | Should -BeTrue
            $script:Provider.$Method.Invoke(@($script:User) + $Arguments + 'token').Changed | Should -BeFalse

            @($script:Requests | Where-Object { $_ -match '^(PATCH|DELETE) ' }).Count | Should -Be 1
        }

        It 'enables and disables the account' {
            $null = $script:Provider.DisableIdentity('ann@contoso.com', 'token')
            $script:Graph.users[$script:User].accountEnabled | Should -BeFalse

            $script:Provider.EnableIdentity('ann@contoso.com', 'token').Changed | Should -BeTrue
            $script:Provider.EnableIdentity('ann@contoso.com', 'token').Changed | Should -BeFalse
            $script:Graph.users[$script:User].accountEnabled | Should -BeTrue
        }

        It 'revokes the sessions of the user (active sessions: <_>)' -ForEach $true, $false {
            $script:HasSessions = $_

            $result = $script:Provider.RevokeSessions('ann.smith@contoso.com', 'token')

            $result.PSObject.TypeNames[0] | Should -Be 'IdLE.ProviderResult'
            $result.Operation | Should -Be 'RevokeSessions'
            $result.IdentityKey | Should -Be 'ann.smith@contoso.com'
            $result.Changed | Should -Be $_
            $script:Requests[-1] | Should -Be "POST /users/$($script:User)/revokeSignInSessions"
        }
    }

    Context 'Create a user' {
        It 'does not change an existing user: <_>' -ForEach 'ann@contoso.com', 'ann.smith@contoso.com' {
            $script:Provider.CreateIdentity($_, @{ DisplayName = 'Other' }, 'token').Changed | Should -BeFalse

            $script:Created | Should -BeNullOrEmpty
        }

        It 'uses the attributes, and ignores unknown ones' {
            $attributes = @{ DisplayName = 'New'; GivenName = 'N'; Department = 'HR'; MailNickname = 'nick'; Enabled = $false; Unknown = 'x' }

            $script:Provider.CreateIdentity('new@contoso.com', $attributes, 'token').Changed | Should -BeTrue

            @($script:Created.PSObject.Properties.Name | Sort-Object) | Should -Be @('accountEnabled', 'department', 'displayName', 'givenName', 'mailNickname', 'passwordProfile', 'userPrincipalName')
            $script:Created.accountEnabled | Should -BeFalse
            $script:Created.displayName | Should -Be 'New'
            $script:Created.mailNickname | Should -Be 'nick'
        }

        It 'uses the key for the required attributes' {
            $null = $script:Provider.CreateIdentity('new@contoso.com', @{}, 'token')

            $script:Created.userPrincipalName | Should -Be 'new@contoso.com'
            $script:Created.displayName | Should -Be 'new@contoso.com'
            $script:Created.mailNickname | Should -Be 'new'
            $script:Created.accountEnabled | Should -BeTrue
        }

        It 'generates a password and returns it (plain text: <PlainText>)' -ForEach @(@{ PlainText = $false }, @{ PlainText = $true }) {
            $result = $script:Provider.CreateIdentity('new@contoso.com', @{ AllowPlainTextPasswordOutput = $PlainText }, 'token')

            $password = $script:Created.passwordProfile.password
            { [guid]::Parse($password) } | Should -Not -Throw
            $script:Created.passwordProfile.forceChangePasswordNextSignIn | Should -BeTrue
            $result.PasswordGenerated | Should -BeTrue
            $result.PasswordGenerationMethod | Should -Be 'GUID'
            ConvertTo-SecureString -String $result.GeneratedAccountPasswordProtected | ConvertFrom-SecureString -AsPlainText | Should -BeExactly $password
            if ($PlainText) { $result.GeneratedAccountPasswordPlainText | Should -BeExactly $password }
            else { $result.PSObject.Properties.Name | Should -Not -Contain 'GeneratedAccountPasswordPlainText' }
        }

        It 'does not force a new password with ForceChangePasswordNextSignIn = $false' {
            $null = $script:Provider.CreateIdentity('new@contoso.com', @{ ForceChangePasswordNextSignIn = $false }, 'token')

            $script:Created.passwordProfile.forceChangePasswordNextSignIn | Should -BeFalse
        }

        It 'uses a given PasswordProfile' {
            $result = $script:Provider.CreateIdentity('new@contoso.com', @{ PasswordProfile = @{ password = 'Own-1'; forceChangePasswordNextSignIn = $false } }, 'token')

            $script:Created.passwordProfile.password | Should -Be 'Own-1'
            $result.PSObject.Properties.Name | Should -Not -Contain 'PasswordGenerated'
        }
    }

    Context 'Entitlements of the kind <Kind>' -ForEach @(
        @{ Kind = 'Group'; Collection = 'groups' }
        @{ Kind = 'AdministrativeUnit'; Collection = 'administrativeUnits' }
    ) {
        BeforeEach {
            $script:First = Add-GraphObject $Collection @{ displayName = 'EU Sales' }
            $script:Second = Add-GraphObject $Collection @{ displayName = 'Dup' }
            $null = Add-GraphObject $Collection @{ displayName = 'Dup' }
        }

        It 'grants, lists and revokes, and reports no change when repeated' {
            $entitlement = @{ Kind = $Kind; Id = $script:First }

            $result = $script:Provider.GrantEntitlement('ann@contoso.com', $entitlement, 'token')

            $result.PSObject.TypeNames[0] | Should -Be 'IdLE.ProviderResult'
            $result.Operation | Should -Be 'GrantEntitlement'
            $result.IdentityKey | Should -Be 'ann@contoso.com'
            $result.Changed | Should -BeTrue
            $result.Entitlement.Kind | Should -Be $Kind
            $result.Entitlement.Id | Should -Be $script:First
            $script:Provider.GrantEntitlement('ann@contoso.com', $entitlement, 'token').Changed | Should -BeFalse
            $listed = @($script:Provider.ListEntitlements('ann@contoso.com', 'token'))
            $listed.Kind | Should -Be @($Kind)
            $listed.Id | Should -Be @($script:First)

            $script:Provider.RevokeEntitlement('ann@contoso.com', $entitlement, 'token').Changed | Should -BeTrue
            $script:Provider.RevokeEntitlement('ann@contoso.com', $entitlement, 'token').Changed | Should -BeFalse
            $script:Provider.ListEntitlements('ann@contoso.com', 'token') | Should -BeNullOrEmpty
        }

        It 'changes several in one call, and reports no change when repeated' {
            $entitlements = $script:First, $script:Second | ForEach-Object { @{ Kind = $Kind; Id = $_ } }

            foreach ($method in 'BulkGrantEntitlements', 'BulkRevokeEntitlements') {
                foreach ($expected in $true, $false) {
                    $results = @($script:Provider.$method($script:User, $entitlements, 'token'))

                    $results.Changed | Should -Be @($expected, $expected)
                    $results.Entitlement.Id | Should -Be @($script:First, $script:Second)
                    $results.Entitlement.Kind | Should -Be @($Kind, $Kind)
                    $results | ForEach-Object { $_.Error | Should -BeNullOrEmpty }
                }
            }
        }

        It 'returns the object ID for <Name>' -ForEach @(
            @{ Name = 'an object ID'; Id = { $script:First } }
            @{ Name = 'an object ID in another format'; Id = { $script:First.Replace('-', '').ToUpper() } }
            @{ Name = 'a display name'; Id = { 'EU Sales' } }
        ) {
            $resolved = $script:Provider.ResolveEntitlement(@{ Kind = $Kind.ToUpper(); Id = (& $Id) }, 'token')

            $resolved.Kind | Should -BeExactly $Kind
            $resolved.Id | Should -BeExactly $script:First
        }

        It 'rejects <Name>' -ForEach @(
            @{ Name = 'an unknown object ID'; Id = '99999999-9999-4999-8999-999999999999'; Message = '*not found*' }
            @{ Name = 'an unknown display name'; Id = 'Nobody'; Message = '*not found*' }
            @{ Name = 'a display name of several objects'; Id = 'Dup'; Message = "*Multiple * found with displayName 'Dup'*" }
        ) {
            foreach ($action in 'GrantEntitlement', 'RevokeEntitlement') {
                { $script:Provider.$action($script:User, @{ Kind = $Kind; Id = $Id }, 'token') } | Should -Throw $Message
            }
            { $script:Provider.ResolveEntitlement(@{ Kind = $Kind; Id = $Id }, 'token') } | Should -Throw $Message
        }

        # Regression for #470: only the object ID was removed.
        It 'EnsureEntitlement removes it by the display name' {
            $script:Graph[$Collection][$script:First].members = @($script:User)
            $context = [pscustomobject]@{ PSTypeName = 'IdLE.ExecutionContext'; Plan = $null; Providers = @{ Identity = $script:Provider }; EventSink = New-IdleTestEventSink }
            $context | Add-Member -MemberType ScriptMethod -Name AcquireAuthSession -Value { param($Name, $Options) 'token' }
            $step = [pscustomobject]@{
                Name = 'Remove'
                Type = 'IdLE.Step.EnsureEntitlement'
                With = @{ IdentityKey = $script:User; Entitlement = @{ Kind = $Kind; Id = 'EU Sales' }; State = 'Absent' }
            }

            (Invoke-IdleTestStepHandler -Context $context -Step $step).Changed | Should -BeTrue

            $script:Graph[$Collection][$script:First].members | Should -BeNullOrEmpty
        }
    }

    Context 'Entitlements of several kinds' {
        BeforeEach {
            $script:Group = Add-GraphObject groups @{ displayName = 'G'; mail = 'g@contoso.com'; members = @($script:User) }
            $script:Unit = Add-GraphObject administrativeUnits @{ displayName = 'U'; members = @($script:User) }
        }

        It 'lists only the kind <Kind>, and does not read the other one' -ForEach @(
            @{ Kind = 'Group'; Expected = 'Group'; OtherPath = '*administrativeUnit*' }
            @{ Kind = 'ADMINISTRATIVEUNIT'; Expected = 'AdministrativeUnit'; OtherPath = '*graph.group*' }
        ) {
            $script:Provider.ListEntitlements($script:User, 'token', $Kind).Kind | Should -BeExactly $Expected

            @($script:Requests | Where-Object { $_ -like $OtherPath }).Count | Should -Be 0
        }

        It 'lists both kinds without a kind, and the mail address of groups' {
            $entitlements = @($script:Provider.ListEntitlements($script:User, 'token'))

            $entitlements.Id | Should -Be @($script:Group, $script:Unit)
            $entitlements[0].Mail | Should -Be 'g@contoso.com'
        }

        It 'removes both kinds in one call' {
            $results = @($script:Provider.BulkRevokeEntitlements($script:User, @(@{ Kind = 'Group'; Id = $script:Group }, @{ Kind = 'AdministrativeUnit'; Id = $script:Unit }), 'token'))

            $results.Changed | Should -Be @($true, $true)
            $script:Provider.ListEntitlements($script:User, 'token') | Should -BeNullOrEmpty
        }

        # A misspelled kind matched nothing, so a prune removed nothing.
        It 'rejects an unsupported kind in <Method>, before any change' -ForEach @(
            @{ Method = 'GrantEntitlement'; Arguments = { , @{ Kind = 'Unknown'; Id = 'x' } } }
            @{ Method = 'RevokeEntitlement'; Arguments = { , @{ Kind = 'Unknown'; Id = 'x' } } }
            @{ Method = 'BulkGrantEntitlements'; Arguments = { , @(@{ Kind = 'Group'; Id = $script:Group }, @{ Kind = 'Unknown'; Id = 'x' }) } }
            @{ Method = 'BulkRevokeEntitlements'; Arguments = { , @(@{ Kind = 'Group'; Id = $script:Group }, @{ Kind = 'Unknown'; Id = 'x' }) } }
        ) {
            { $script:Provider.$Method($script:User, (& $Arguments), 'token') } | Should -Throw "*Kind 'Unknown' is not supported by the Entra ID provider. Supported Kinds: Group, AdministrativeUnit.*"

            @($script:Requests | Where-Object { $_ -notlike 'GET *' }).Count | Should -Be 0
        }

        It 'rejects an unsupported kind in ListEntitlements and ResolveEntitlement' {
            { $script:Provider.ListEntitlements($script:User, 'token', 'Groups') } | Should -Throw "*Kind 'Groups' is not supported*"
            { $script:Provider.ResolveEntitlement([pscustomobject]@{ Kind = 'License'; Id = 'x' }, 'token') } | Should -Throw "*Kind 'License' is not supported*"
        }
    }
}
