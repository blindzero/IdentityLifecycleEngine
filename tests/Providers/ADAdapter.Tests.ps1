# The tests need passwords as test data.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '')]
param()

Set-StrictMode -Version Latest

# Runs the provider with the real adapter. Only the ActiveDirectory cmdlets are replaced.

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\_testHelpers.ps1')
    Import-IdleTestModule

    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module (Join-Path -Path $repoRoot -ChildPath 'src' 'IdLE.Provider.AD' 'IdLE.Provider.AD.psm1') -Force

    # The error types of the ActiveDirectory module, which is not available on every system.
    if (-not ('Microsoft.ActiveDirectory.Management.ADServerDownException' -as [type])) {
        Add-Type -TypeDefinition @'
namespace Microsoft.ActiveDirectory.Management {
    public class ADServerDownException : System.Exception { public ADServerDownException(string m) : base(m) { } }
    public class ADIdentityNotFoundException : System.Exception { public ADIdentityNotFoundException(string m) : base(m) { } }
}
'@
    }

    # Message of a real cmdlet. It contains words that sound like "the user does not exist".
    $script:WrongServer = [System.ArgumentException]::new('Server instance not found on the given port.')
    $script:NotFound = [Microsoft.ActiveDirectory.Management.ADIdentityNotFoundException]::new('Directory object not found.')

    InModuleScope 'IdLE.Provider.AD' {
        # A parameter that is not declared here fails. All parameters exist in the real cmdlets.
        function script:Get-ADUser { [CmdletBinding()] param($Filter, $Identity, $Properties, $Credential) }
        function script:Get-ADGroup { [CmdletBinding()] param($Identity, $Properties, $Credential) }
        # On some domain controllers, this cmdlet fails for every account. The provider must not need it.
        function script:Get-ADPrincipalGroupMembership {
            [CmdletBinding()] param($Identity, $Credential)
            throw 'The server was unable to process the request due to an internal error.'
        }
        function script:New-ADUser {
            [CmdletBinding()] param($Name, $SamAccountName, $UserPrincipalName, $Path, $GivenName, $Surname, $DisplayName, $Description, $Department,
                $Title, $EmailAddress, $Manager, $OtherAttributes, $Enabled, $AccountPassword, $ChangePasswordAtLogon, $Credential, [switch] $PassThru)
        }
        function script:Get-ADDefaultDomainPasswordPolicy { [CmdletBinding()] param($Credential) }
        function script:Remove-ADUser { [CmdletBinding()] param($Identity, $Confirm, $Credential) }
        function script:Set-ADUser { [CmdletBinding()] param($Identity, $Manager, $Department, $Country, $Enabled, $Clear, $Credential) }
        function script:Move-ADObject { [CmdletBinding()] param($Identity, $TargetPath, $Credential) }
        function script:Add-ADGroupMember { [CmdletBinding()] param($Identity, $Members, $Credential) }
        function script:Remove-ADGroupMember { [CmdletBinding()] param($Identity, $Members, $Confirm, $Credential) }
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

    $script:Guid = '11111111-1111-4111-8111-111111111111'
}

AfterAll {
    InModuleScope 'IdLE.Provider.AD' {
        'Get-ADUser', 'Get-ADGroup', 'Get-ADPrincipalGroupMembership', 'New-ADUser', 'Get-ADDefaultDomainPasswordPolicy', 'Remove-ADUser', 'Set-ADUser',
        'Move-ADObject', 'Add-ADGroupMember', 'Remove-ADGroupMember' |
            ForEach-Object { Remove-Item -Path "Function:\$_" }
    }
}

Describe 'AD provider: errors of a lookup' {
    BeforeEach {
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Test-IdleADPrerequisites -MockWith {
            [pscustomobject]@{ IsHealthy = $true; MissingRequired = @(); MissingOptional = @(); Notes = @() }
        }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=ann'; MemberOf = @() } }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName New-ADUser -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=ann' } }
        $script:Provider = New-IdleADIdentityProvider -AllowDelete

        # A new object for each test, because the adapter marks the exception itself.
        $script:ServerDown = [Microsoft.ActiveDirectory.Management.ADServerDownException]::new('Unable to contact the server. This may be because this server does not exist, it is currently down, or it does not have the Active Directory Web Services running.')
    }

    It 'reports a server that is not reachable: <Name>' -ForEach @(
        @{ Name = 'lookup by sAMAccountName'; Command = 'Get-ADUser'; Action = { $script:Provider.GetIdentity('ann', $null) } }
        @{ Name = 'lookup by UPN'; Command = 'Get-ADUser'; Action = { $script:Provider.GetIdentity('ann@contoso.com', $null) } }
        @{ Name = 'lookup by GUID'; Command = 'Get-ADUser'; Action = { $script:Provider.GetIdentity($script:Guid, $null) } }
        @{ Name = 'lookup of a manager by GUID'; Command = 'Get-ADUser'; Action = { $script:Provider.EnsureAttribute('ann', 'Manager', $script:Guid, $null) } }
        @{ Name = 'lookup of a group'; Command = 'Get-ADGroup'; Action = { $script:Provider.ResolveEntitlement(@{ Kind = 'Group'; Id = 'Sales' }, $null) } }
        @{ Name = 'list identities'; Command = 'Get-ADUser'; Action = { $script:Provider.ListIdentities(@{}, $null) } }
        @{ Name = 'list entitlements'; Command = 'Get-ADUser'; Action = { $script:Provider.ListEntitlements('ann', $null) } }
        @{ Name = 'create, lookup fails'; Command = 'Get-ADUser'; Action = { $script:Provider.CreateIdentity('ann', @{ Enabled = $false }, $null) } }
        @{ Name = 'delete, lookup fails'; Command = 'Get-ADUser'; Action = { $script:Provider.DeleteIdentity('ann', $null) } }
        @{ Name = 'delete, delete fails'; Command = 'Remove-ADUser'; Action = { $script:Provider.DeleteIdentity('ann', $null) } }
    ) {
        foreach ($failure in $script:ServerDown, $script:WrongServer) {
            $script:Failure = $failure
            Mock -ModuleName 'IdLE.Provider.AD' -CommandName $Command -MockWith { throw $script:Failure }

            $exception = Get-TestError -Action $Action

            $exception | Should -Not -BeNullOrEmpty
            $exception.GetBaseException().Message | Should -Be $failure.Message
        }
        Should -Invoke -ModuleName 'IdLE.Provider.AD' -CommandName New-ADUser -Times 0 -Exactly
    }

    It 'marks only a server that is down as a transient error' {
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith { throw $script:ServerDown }
        Test-TransientError -Exception (Get-TestError -Action { $script:Provider.DeleteIdentity('ann', $null) }) | Should -BeTrue

        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith { throw $script:WrongServer }
        Test-TransientError -Exception (Get-TestError -Action { $script:Provider.DeleteIdentity('ann', $null) }) | Should -BeFalse
    }

    # Before, only the lookups were marked, so a step failed if the server went down after the lookup.
    It 'marks a server that is down as a transient error of <Command> (regression)' -ForEach @(
        @{ Command = 'Set-ADUser'; Action = { $script:Provider.DisableIdentity('ann', $null) } }
        @{ Command = 'Set-ADUser'; Action = { $script:Provider.EnableIdentity('ann', $null) } }
        @{ Command = 'Set-ADUser'; Action = { $script:Provider.EnsureAttribute('ann', 'Department', 'IT', $null) } }
        @{ Command = 'Move-ADObject'; Action = { $script:Provider.MoveIdentity('ann', 'OU=Leavers', $null) } }
        @{ Command = 'Remove-ADUser'; Action = { $script:Provider.DeleteIdentity('ann', $null) } }
        @{ Command = 'Add-ADGroupMember'; Action = { $script:Provider.GrantEntitlement('ann', @{ Kind = 'Group'; Id = 'Sales' }, $null) } }
        @{ Command = 'Remove-ADGroupMember'; Action = { $script:Provider.RevokeEntitlement('ann', @{ Kind = 'Group'; Id = 'Sales' }, $null) } }
    ) {
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=ann'; Enabled = $null; MemberOf = @(if ($Command -eq 'Remove-ADGroupMember') { 'CN=Sales' }) } }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADGroup -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=Sales' } }
        foreach ($failure in @{ Error = $script:ServerDown; Transient = $true }, @{ Error = [System.TimeoutException]::new('timeout'); Transient = $true }, @{ Error = $script:WrongServer; Transient = $false }) {
            $script:Failure = $failure.Error
            Mock -ModuleName 'IdLE.Provider.AD' -CommandName $Command -MockWith { throw $script:Failure }

            $exception = Get-TestError -Action $Action

            $exception.GetBaseException().Message | Should -Be $failure.Error.Message
            Test-TransientError -Exception $exception | Should -Be $failure.Transient
        }
    }

    # The first attempt can have created the account. The second one would find it, and the generated password would be lost.
    It 'does not mark an error of New-ADUser as transient' {
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith { }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName New-ADUser -MockWith { throw $script:ServerDown }

        Test-TransientError -Exception (Get-TestError -Action { $script:Provider.CreateIdentity('ann', @{ Enabled = $false }, $null) }) | Should -BeFalse
    }

    It 'uses the credential of the auth session for every command' {
        $credential = [pscredential]::new('admin', (ConvertTo-SecureString -String 'x' -AsPlainText -Force))
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -ParameterFilter { $Credential.UserName -eq 'admin' } -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=ann'; Enabled = $true; MemberOf = @() } }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith { throw 'no credential' }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADGroup -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=Sales' } }
        $commands = 'Set-ADUser', 'Move-ADObject', 'Remove-ADUser', 'Get-ADGroup', 'Add-ADGroupMember'
        $commands | Where-Object { $_ -ne 'Get-ADGroup' } | ForEach-Object { Mock -ModuleName 'IdLE.Provider.AD' -CommandName $_ -MockWith { } }

        $null = $script:Provider.DisableIdentity('ann', $credential)
        $null = $script:Provider.MoveIdentity('ann', 'OU=Leavers', $credential)
        $null = $script:Provider.GrantEntitlement('ann', @{ Kind = 'Group'; Id = 'Sales' }, $credential)
        $null = $script:Provider.ListEntitlements('ann', $credential)
        $null = $script:Provider.DeleteIdentity('ann', $credential)

        foreach ($command in $commands) {
            Should -Invoke -ModuleName 'IdLE.Provider.AD' -CommandName $command -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'admin' }
        }
    }

    It 'uses the default adapter for the account of the host process' {
        $script:Provider.Adapter.Connect((New-IdleAuthSession -AuthSessionType 'HostProcess').AcquireAuthSession('', $null)).Credential | Should -BeNullOrEmpty
    }

    It 'rejects <Case>, and does not use the account of the host process' -ForEach @(
        @{ Case = 'a token'; Session = 'token' }
        @{ Case = 'an object with an empty credential'; Session = [pscustomobject]@{ Credential = $null } }
    ) {
        { $script:Provider.GetIdentity('ann', $Session) } | Should -Throw -ExpectedMessage '*AuthSession format not recognized*'

        Should -Invoke -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -Times 0 -Exactly
    }

    It 'checks the prerequisites and reads the user once in <Method>' -ForEach @(
        @{ Method = 'GetIdentity'; Arguments = @() }
        @{ Method = 'DisableIdentity'; Arguments = @() }
        @{ Method = 'DeleteIdentity'; Arguments = @() }
        @{ Method = 'MoveIdentity'; Arguments = @('OU=Leavers') }
        @{ Method = 'EnsureAttribute'; Arguments = @('Department', 'IT') }
        @{ Method = 'ListEntitlements'; Arguments = @() }
        @{ Method = 'GrantEntitlement'; Arguments = @(@{ Kind = 'Group'; Id = 'Sales' }) }
    ) {
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith {
            [pscustomobject]@{ DistinguishedName = 'CN=ann'; Enabled = $true; MemberOf = @(); GivenName = $null; Surname = $null; DisplayName = $null
                Description = $null; Department = $null; Title = $null; EmailAddress = $null; UserPrincipalName = $null; sAMAccountName = 'ann' }
        }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADGroup -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=Sales' } }
        'Set-ADUser', 'Move-ADObject', 'Remove-ADUser', 'Add-ADGroupMember' | ForEach-Object { Mock -ModuleName 'IdLE.Provider.AD' -CommandName $_ -MockWith { } }

        $null = $script:Provider.$Method.Invoke(@('ann') + $Arguments + $null)

        Should -Invoke -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -Times 1 -Exactly
        # The other call is from New-IdleADIdentityProvider.
        Should -Invoke -ModuleName 'IdLE.Provider.AD' -CommandName Test-IdleADPrerequisites -Times 2 -Exactly
    }

    It 'still treats a missing object as "not found"' {
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith { if ($PesterBoundParameters.ContainsKey('Identity')) { throw $script:NotFound } }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADGroup -MockWith { throw $script:NotFound }

        foreach ($key in 'ann', 'ann@contoso.com', $script:Guid) {
            { $script:Provider.GetIdentity($key, $null) } | Should -Throw '*not found*'
            $script:Provider.DeleteIdentity($key, $null).Changed | Should -BeFalse
        }
        { $script:Provider.ResolveEntitlement(@{ Kind = 'Group'; Id = 'Sales' }, $null) } | Should -Throw "*Group 'Sales' not found*"
        $script:Provider.CreateIdentity('ann', @{ Enabled = $false }, $null).Changed | Should -BeTrue
    }

    It 'reports no change if the user disappears between lookup and delete' {
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Remove-ADUser -MockWith { throw $script:NotFound }

        $script:Provider.DeleteIdentity('ann', $null).Changed | Should -BeFalse
    }
}

Describe 'AD provider: groups of a user (regression)' {
    BeforeEach {
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Test-IdleADPrerequisites -MockWith {
            [pscustomobject]@{ IsHealthy = $true; MissingRequired = @(); MissingOptional = @(); Notes = @() }
        }
        $script:Provider = New-IdleADIdentityProvider
    }

    It 'lists <Count> group(s) from memberOf if Get-ADPrincipalGroupMembership fails' -ForEach @(
        @{ Count = 0; Groups = @() }
        @{ Count = 1; Groups = @('CN=Sales,DC=contoso,DC=com') }
        @{ Count = 2; Groups = @('CN=Sales,DC=contoso,DC=com', 'CN=Sales\, EMEA,DC=contoso,DC=com') }
    ) {
        $script:Groups = $Groups
        # As the real cmdlet: memberOf is only in the object if it was requested.
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith {
            $user = [pscustomobject]@{ DistinguishedName = 'CN=ann' }
            if ($Properties -contains 'MemberOf' -or $Properties -contains '*') { $user | Add-Member -NotePropertyName MemberOf -NotePropertyValue $script:Groups }
            $user
        }

        $entitlements = @($script:Provider.ListEntitlements('ann', $null))

        $entitlements.Count | Should -Be $Count
        @($entitlements | ForEach-Object { $_.Id }) | Should -Be $Groups
        @($entitlements | Where-Object { $_.Kind -ne 'Group' }).Count | Should -Be 0
    }
}

# Before, the provider read all members of the group. If this failed, for example because a member is in another forest, it
# reported a change for users who already were members.
Describe 'AD provider: change of a membership (regression)' {
    BeforeEach {
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Test-IdleADPrerequisites -MockWith {
            [pscustomobject]@{ IsHealthy = $true; MissingRequired = @(); MissingOptional = @(); Notes = @() }
        }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith {
            [pscustomobject]@{ DistinguishedName = 'CN=ann'; MemberOf = @('CN=Sales,DC=contoso,DC=com', 'CN=VPN,DC=contoso,DC=com'); PrimaryGroup = 'CN=Domain Users,DC=contoso,DC=com' }
        }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADGroup -MockWith { [pscustomobject]@{ DistinguishedName = "$Identity" } }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Add-ADGroupMember -MockWith { }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Remove-ADGroupMember -MockWith { }
    }

    It '<Method> for <Name>: Changed = <Changed>' -ForEach @(
        @{ Method = 'GrantEntitlement'; Name = 'a group of the user'; Group = 'cn=sales,DC=contoso,DC=com'; Changed = $false; Command = 'Add-ADGroupMember' }
        @{ Method = 'GrantEntitlement'; Name = 'the primary group'; Group = 'CN=Domain Users,DC=contoso,DC=com'; Changed = $false; Command = 'Add-ADGroupMember' }
        @{ Method = 'GrantEntitlement'; Name = 'another group'; Group = 'CN=HR,DC=contoso,DC=com'; Changed = $true; Command = 'Add-ADGroupMember' }
        @{ Method = 'RevokeEntitlement'; Name = 'a group of the user'; Group = 'cn=sales,DC=contoso,DC=com'; Changed = $true; Command = 'Remove-ADGroupMember' }
        @{ Method = 'RevokeEntitlement'; Name = 'another group'; Group = 'CN=HR,DC=contoso,DC=com'; Changed = $false; Command = 'Remove-ADGroupMember' }
    ) {
        $result = (New-IdleADIdentityProvider).$Method('ann', @{ Kind = 'Group'; Id = $Group }, $null)

        $result.Changed | Should -Be $Changed
        Should -Invoke -ModuleName 'IdLE.Provider.AD' -CommandName $Command -Times ([int]$Changed) -Exactly
    }
}

Describe 'AD provider: create a user without a generated password (regression)' {
    It 'reports the created user for <Name>' -ForEach @(
        @{ Name = 'a disabled account'; Attributes = @{ Enabled = $false } }
        @{ Name = 'a given password'; Attributes = @{ AccountPasswordAsPlainText = 'Aa1!example' } }
    ) {
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Test-IdleADPrerequisites -MockWith {
            [pscustomobject]@{ IsHealthy = $true; MissingRequired = @(); MissingOptional = @(); Notes = @() }
        }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith { }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName New-ADUser -MockWith {
            # Objects of the ActiveDirectory module return an empty property for every name.
            [pscustomobject]@{ DistinguishedName = 'CN=ann' } |
                Add-Member -MemberType ScriptProperty -Name '_GeneratedPasswordInfo' -Value { @() } -PassThru
        }

        $result = (New-IdleADIdentityProvider).CreateIdentity('ann', $Attributes, $null)

        $result.Changed | Should -BeTrue
        $result.PSObject.Properties.Name | Should -Not -Contain 'PasswordGenerated'
    }
}

Describe 'AD provider: values for a new user' {
    BeforeEach {
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Test-IdleADPrerequisites -MockWith {
            [pscustomobject]@{ IsHealthy = $true; MissingRequired = @(); MissingOptional = @(); Notes = @() }
        }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADDefaultDomainPasswordPolicy -MockWith { throw 'not available' }
        # Only the manager exists: boss, boss@contoso.com or the GUID.
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith {
            if ("$($PesterBoundParameters['Filter'])" -like "*'boss*'" -or "$($PesterBoundParameters['Identity'])" -eq '22222222-2222-4222-8222-222222222222') {
                return [pscustomobject]@{ DistinguishedName = 'CN=boss,DC=contoso,DC=com' }
            }
            if ($PesterBoundParameters.ContainsKey('Identity')) { throw $script:NotFound }
        }
        $script:Created = $null
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName New-ADUser -MockWith {
            $script:Created = $PesterBoundParameters
            [pscustomobject]@{ DistinguishedName = 'CN=ann' }
        }
        $script:Provider = New-IdleADIdentityProvider

        function ConvertFrom-TestSecureString {
            param([securestring] $Value)
            [pscredential]::new('x', $Value).GetNetworkCredential().Password
        }
    }

    It 'uses <Name>' -ForEach @(
        @{ Name = 'the key as SamAccountName and name'; Key = 'ann'; Attributes = @{}; Expected = @{ SamAccountName = 'ann'; Name = 'ann' } }
        @{ Name = 'a given SamAccountName'; Key = 'ann'; Attributes = @{ SamAccountName = 'ann2' }; Expected = @{ SamAccountName = 'ann2' } }
        @{ Name = 'the key as UPN'; Key = 'ann@contoso.com'; Attributes = @{ SamAccountName = 'ann' }; Expected = @{ UserPrincipalName = 'ann@contoso.com'; SamAccountName = 'ann' } }
        @{ Name = 'a given UPN'; Key = 'ann@contoso.com'; Attributes = @{ SamAccountName = 'ann'; UserPrincipalName = 'a@contoso.com' }; Expected = @{ UserPrincipalName = 'a@contoso.com' } }
        @{ Name = 'a given name'; Key = 'ann'; Attributes = @{ Name = 'N'; DisplayName = 'D'; GivenName = 'G'; Surname = 'S' }; Expected = @{ Name = 'N'; DisplayName = 'D' } }
        @{ Name = 'the display name as name'; Key = 'ann'; Attributes = @{ DisplayName = 'D'; GivenName = 'G'; Surname = 'S' }; Expected = @{ Name = 'D' } }
        @{ Name = 'given name and surname as name'; Key = 'ann'; Attributes = @{ GivenName = 'G'; Surname = 'S' }; Expected = @{ Name = 'G S' } }
        @{ Name = 'the key as name if the surname is missing'; Key = 'ann'; Attributes = @{ GivenName = 'G' }; Expected = @{ Name = 'ann'; GivenName = 'G' } }
        @{ Name = 'the key as name if the given name is missing'; Key = 'ann'; Attributes = @{ Surname = 'S' }; Expected = @{ Name = 'ann'; Surname = 'S' } }
        @{ Name = 'all other attributes'; Key = 'ann'
            Attributes = @{ Path = 'OU=Users,DC=contoso,DC=com'; Description = 'X'; Department = 'IT'; Title = 'T'; EmailAddress = 'ann@contoso.com'; OtherAttributes = @{ info = 'I' } }
            Expected = @{ Path = 'OU=Users,DC=contoso,DC=com'; Description = 'X'; Department = 'IT'; Title = 'T'; EmailAddress = 'ann@contoso.com' }
        }
        @{ Name = 'the DN of the manager'; Key = 'ann'; Attributes = @{ Manager = 'CN=boss,DC=contoso,DC=com' }; Expected = @{ Manager = 'CN=boss,DC=contoso,DC=com' } }
        @{ Name = 'the DN for the sAMAccountName of the manager'; Key = 'ann'; Attributes = @{ Manager = 'boss' }; Expected = @{ Manager = 'CN=boss,DC=contoso,DC=com' } }
        @{ Name = 'the DN for the UPN of the manager'; Key = 'ann'; Attributes = @{ Manager = 'boss@contoso.com' }; Expected = @{ Manager = 'CN=boss,DC=contoso,DC=com' } }
        @{ Name = 'the DN for the GUID of the manager'; Key = 'ann'; Attributes = @{ Manager = '22222222-2222-4222-8222-222222222222' }; Expected = @{ Manager = 'CN=boss,DC=contoso,DC=com' } }
    ) {
        $Attributes.Enabled = $false

        $script:Provider.CreateIdentity($Key, $Attributes, $null).Changed | Should -BeTrue

        foreach ($parameter in $Expected.Keys) { $script:Created[$parameter] | Should -Be $Expected[$parameter] }
        $script:Created.Enabled | Should -BeFalse
        $script:Created.ContainsKey('AccountPassword') | Should -BeFalse
        if ($Attributes.ContainsKey('OtherAttributes')) { $script:Created.OtherAttributes.info | Should -Be 'I' }
    }

    It 'rejects <Name>' -ForEach @(
        @{ Name = 'a UPN as key without SamAccountName'; Key = 'ann@contoso.com'; Attributes = @{}; Message = '*SamAccountName is required*' }
        @{ Name = 'a GUID as key without SamAccountName'; Key = '11111111-1111-4111-8111-111111111111'; Attributes = @{}; Message = '*SamAccountName is required*' }
        @{ Name = 'a manager that is not a text'; Key = 'ann'; Attributes = @{ Manager = 12345 }; Message = '*Manager must be a string*' }
        @{ Name = 'an empty manager'; Key = 'ann'; Attributes = @{ Manager = '   ' }; Message = '*Manager cannot be an empty*' }
        @{ Name = 'a manager that does not exist'; Key = 'ann'; Attributes = @{ Manager = 'nobody' }; Message = '*Could not find user*' }
        @{ Name = 'two passwords'; Key = 'ann'; Attributes = @{ AccountPassword = 'x'; AccountPasswordAsPlainText = 'x' }; Message = '*Ambiguous password configuration*' }
        @{ Name = 'AccountPassword without a value'; Key = 'ann'; Attributes = @{ AccountPassword = $null }; Message = '*AccountPassword: Expected a SecureString or ProtectedString*' }
        @{ Name = 'a number as AccountPassword'; Key = 'ann'; Attributes = @{ AccountPassword = 12345 }; Message = '*Expected a SecureString or ProtectedString*' }
        @{ Name = 'a text as AccountPassword that is no protected string'; Key = 'ann'; Attributes = @{ AccountPassword = 'Aa1!example' }; Message = '*Expected a ProtectedString*' }
        @{ Name = 'AccountPasswordAsPlainText without a value'; Key = 'ann'; Attributes = @{ AccountPasswordAsPlainText = $null }; Message = '*AccountPasswordAsPlainText: Expected a text*' }
        @{ Name = 'a number as AccountPasswordAsPlainText'; Key = 'ann'; Attributes = @{ AccountPasswordAsPlainText = 12345 }; Message = '*AccountPasswordAsPlainText: Expected a text*' }
        @{ Name = 'an empty AccountPasswordAsPlainText'; Key = 'ann'; Attributes = @{ AccountPasswordAsPlainText = '' }; Message = '*AccountPasswordAsPlainText: Expected a text*' }
    ) {
        { $script:Provider.CreateIdentity($Key, $Attributes, $null) } | Should -Throw $Message

        Should -Invoke -ModuleName 'IdLE.Provider.AD' -CommandName New-ADUser -Times 0 -Exactly
    }

    # Before, the error contained the text. It is in the result and the events of the run.
    It 'does not write AccountPassword to the error if it is a password as plain text (regression)' {
        $exception = Get-TestError -Action { $script:Provider.CreateIdentity('ann', @{ AccountPassword = 'Aa1!example' }, $null) }

        $exception | Should -Not -BeNullOrEmpty
        "$exception" | Should -Not -BeLike '*Aa1!example*'
    }

    It 'sets the password from <Name>' -ForEach @(
        @{ Name = 'a SecureString'; Attributes = { @{ AccountPassword = ConvertTo-SecureString -String 'Aa1!example' -AsPlainText -Force } } }
        @{ Name = 'a protected string'; Attributes = { @{ AccountPassword = ConvertTo-SecureString -String 'Aa1!example' -AsPlainText -Force | ConvertFrom-SecureString } } }
        @{ Name = 'plain text'; Attributes = { @{ AccountPasswordAsPlainText = 'Aa1!example' } } }
    ) {
        $result = $script:Provider.CreateIdentity('ann', (& $Attributes), $null)

        ConvertFrom-TestSecureString -Value $script:Created.AccountPassword | Should -BeExactly 'Aa1!example'
        $script:Created.Enabled | Should -BeTrue
        $script:Created.ChangePasswordAtLogon | Should -BeTrue
        $result.PSObject.Properties.Name | Should -Not -Contain 'PasswordGenerated'
    }

    It 'generates a password for an enabled account and returns it (plain text: <PlainText>)' -ForEach @(@{ PlainText = $false }, @{ PlainText = $true }) {
        $result = $script:Provider.CreateIdentity('ann', @{ AllowPlainTextPasswordOutput = $PlainText; ResetOnFirstLogin = $false }, $null)

        $password = ConvertFrom-TestSecureString -Value $script:Created.AccountPassword
        $password.Length | Should -Be 24
        $script:Created.ChangePasswordAtLogon | Should -BeFalse
        $result.PasswordGenerated | Should -BeTrue
        $result.PasswordGenerationPolicyUsed | Should -Be 'Fallback'
        ConvertFrom-TestSecureString -Value (ConvertTo-SecureString -String $result.GeneratedAccountPasswordProtected) | Should -BeExactly $password
        if ($PlainText) { $result.GeneratedAccountPasswordPlainText | Should -BeExactly $password }
        else { $result.PSObject.Properties.Name | Should -Not -Contain 'GeneratedAccountPasswordPlainText' }
    }
}

Describe 'AD provider: manager (regression)' {
    BeforeEach {
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Test-IdleADPrerequisites -MockWith {
            [pscustomobject]@{ IsHealthy = $true; MissingRequired = @(); MissingOptional = @(); Notes = @() }
        }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Set-ADUser -MockWith { }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith {
            $filter = "$($PesterBoundParameters['Filter'])"
            if ($filter -like "*'ann'*") {
                return [pscustomobject]@{ DistinguishedName = 'CN=ann,DC=contoso,DC=com'; Manager = 'CN=boss,DC=contoso,DC=com' }
            }
            if ($filter -like "*'new'*") { return [pscustomobject]@{ DistinguishedName = 'CN=new,DC=contoso,DC=com'; Manager = $null } }
            if ($filter -like "*'nobody'*") { return }
            [pscustomobject]@{ DistinguishedName = 'CN=boss,DC=contoso,DC=com' }
        }
    }

    It 'reports no change if the manager is already set, for <Value>' -ForEach @(
        @{ Value = 'CN=boss,DC=contoso,DC=com' }
        @{ Value = 'boss@contoso.com' }
        @{ Value = 'boss' }
        @{ Value = '22222222-2222-4222-8222-222222222222' }
    ) {
        (New-IdleADIdentityProvider).EnsureAttribute('ann', 'Manager', $Value, $null).Changed | Should -BeFalse

        Should -Invoke -ModuleName 'IdLE.Provider.AD' -CommandName Set-ADUser -Times 0 -Exactly
    }

    It 'writes the distinguished name of a different manager' {
        (New-IdleADIdentityProvider).EnsureAttribute('ann', 'Manager', 'new', $null).Changed | Should -BeTrue

        Should -Invoke -ModuleName 'IdLE.Provider.AD' -CommandName Set-ADUser -Times 1 -Exactly -ParameterFilter { $Manager -eq 'CN=new,DC=contoso,DC=com' }
    }

    It 'clears the manager, and reports no change if there is none' {
        (New-IdleADIdentityProvider).EnsureAttribute('ann', 'Manager', $null, $null).Changed | Should -BeTrue
        Should -Invoke -ModuleName 'IdLE.Provider.AD' -CommandName Set-ADUser -Times 1 -Exactly -ParameterFilter { $Clear -eq 'manager' }

        # The user "new" has no manager.
        (New-IdleADIdentityProvider).EnsureAttribute('new', 'Manager', $null, $null).Changed | Should -BeFalse
    }

    # Set-ADUser needs the LDAP name to clear an attribute.
    It 'clears the same attribute that Set-ADUser -Country writes (regression)' {
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=ann'; Country = 'AT' } }

        $null = (New-IdleADIdentityProvider).EnsureAttribute('ann', 'Country', 'DE', $null)
        $null = (New-IdleADIdentityProvider).EnsureAttribute('ann', 'Country', $null, $null)

        Should -Invoke -ModuleName 'IdLE.Provider.AD' -CommandName Set-ADUser -Times 1 -Exactly -ParameterFilter { $Country -eq 'DE' }
        Should -Invoke -ModuleName 'IdLE.Provider.AD' -CommandName Set-ADUser -Times 1 -Exactly -ParameterFilter { $Clear -ceq 'c' }
    }

    It 'reports a manager that does not exist' {
        { (New-IdleADIdentityProvider).EnsureAttribute('ann', 'Manager', 'nobody', $null) } | Should -Throw "*Could not find user*'nobody'*"
    }
}
