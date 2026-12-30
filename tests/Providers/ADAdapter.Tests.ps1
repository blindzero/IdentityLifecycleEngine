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
        function script:New-ADUser { [CmdletBinding()] param($Name, $SamAccountName, $Enabled, $AccountPassword, $ChangePasswordAtLogon, $Credential, [switch] $PassThru) }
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
        'Get-ADUser', 'Get-ADGroup', 'Get-ADPrincipalGroupMembership', 'New-ADUser', 'Remove-ADUser', 'Set-ADUser' |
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
            if ($filter -like "*'new'*") { return [pscustomobject]@{ DistinguishedName = 'CN=new,DC=contoso,DC=com' } }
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

    It 'reports a manager that does not exist' {
        { (New-IdleADIdentityProvider).EnsureAttribute('ann', 'Manager', 'nobody', $null) } | Should -Throw "*Could not find user*'nobody'*"
    }
}
