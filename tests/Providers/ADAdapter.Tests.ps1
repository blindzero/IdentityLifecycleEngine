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

    # Messages of the real cmdlets. Both contain words that sound like "the user does not exist".
    $script:ServerDown = [Microsoft.ActiveDirectory.Management.ADServerDownException]::new('Unable to contact the server. This may be because this server does not exist, it is currently down, or it does not have the Active Directory Web Services running.')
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
        function script:Set-ADUser { [CmdletBinding()] param($Identity, $Manager, $Clear, $Credential) }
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
        'Get-ADUser', 'Get-ADGroup', 'Get-ADPrincipalGroupMembership', 'New-ADUser', 'Get-ADDefaultDomainPasswordPolicy', 'Remove-ADUser', 'Set-ADUser' |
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
    }

    It 'reports a server that is not reachable: <Name>' -ForEach @(
        @{ Name = 'lookup by sAMAccountName'; Command = 'Get-ADUser'; Action = { $script:Provider.ResolveIdentity('ann', $null) } }
        @{ Name = 'lookup by UPN'; Command = 'Get-ADUser'; Action = { $script:Provider.ResolveIdentity('ann@contoso.com', $null) } }
        @{ Name = 'lookup by GUID'; Command = 'Get-ADUser'; Action = { $script:Provider.ResolveIdentity($script:Guid, $null) } }
        @{ Name = 'lookup of a manager by GUID'; Command = 'Get-ADUser'; Action = { $script:Provider.Adapter.ResolveManagerDN($script:Guid) } }
        @{ Name = 'lookup of a group'; Command = 'Get-ADGroup'; Action = { $script:Provider.ResolveGroup('Sales', $null) } }
        @{ Name = 'list identities'; Command = 'Get-ADUser'; Action = { $script:Provider.ListIdentities(@{}, $null) } }
        @{ Name = 'list entitlements'; Command = 'Get-ADUser'; Action = { $script:Provider.Adapter.GetUserGroups('CN=ann') } }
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

    It 'still treats a missing object as "not found"' {
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADUser -MockWith { if ($PesterBoundParameters.ContainsKey('Identity')) { throw $script:NotFound } }
        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Get-ADGroup -MockWith { throw $script:NotFound }

        foreach ($key in 'ann', 'ann@contoso.com', $script:Guid) {
            { $script:Provider.ResolveIdentity($key, $null) } | Should -Throw '*not found*'
            $script:Provider.DeleteIdentity($key, $null).Changed | Should -BeFalse
        }
        { $script:Provider.ResolveGroup('Sales', $null) } | Should -Throw "*Group with sAMAccountName 'Sales' not found*"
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
            if ($Properties -contains 'MemberOf') { $user | Add-Member -NotePropertyName MemberOf -NotePropertyValue $script:Groups }
            $user
        }

        $entitlements = @($script:Provider.ListEntitlements('ann', $null))

        $entitlements.Count | Should -Be $Count
        @($entitlements | ForEach-Object { $_.Id }) | Should -Be $Groups
        @($entitlements | Where-Object { $_.Kind -ne 'Group' }).Count | Should -Be 0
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
        @{ Name = 'AccountPassword without a value'; Key = 'ann'; Attributes = @{ AccountPassword = $null }; Message = '*AccountPassword: Value cannot be null*' }
        @{ Name = 'a number as AccountPassword'; Key = 'ann'; Attributes = @{ AccountPassword = 12345 }; Message = '*Expected a SecureString or ProtectedString*' }
        @{ Name = 'a text as AccountPassword that is no protected string'; Key = 'ann'; Attributes = @{ AccountPassword = 'Aa1!example' }; Message = '*Expected a ProtectedString*' }
        @{ Name = 'AccountPasswordAsPlainText without a value'; Key = 'ann'; Attributes = @{ AccountPasswordAsPlainText = $null }; Message = '*AccountPasswordAsPlainText: Value cannot be null*' }
        @{ Name = 'a number as AccountPasswordAsPlainText'; Key = 'ann'; Attributes = @{ AccountPasswordAsPlainText = 12345 }; Message = '*Expected a string but received type*' }
        @{ Name = 'an empty AccountPasswordAsPlainText'; Key = 'ann'; Attributes = @{ AccountPasswordAsPlainText = '' }; Message = '*cannot be null or empty*' }
    ) {
        { $script:Provider.CreateIdentity($Key, $Attributes, $null) } | Should -Throw $Message

        Should -Invoke -ModuleName 'IdLE.Provider.AD' -CommandName New-ADUser -Times 0 -Exactly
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

    It 'reports a manager that does not exist' {
        { (New-IdleADIdentityProvider).EnsureAttribute('ann', 'Manager', 'nobody', $null) } | Should -Throw "*Could not find user*'nobody'*"
    }
}
