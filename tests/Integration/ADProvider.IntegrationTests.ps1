Set-StrictMode -Version Latest

# Runs the Active Directory provider with the real ActiveDirectory cmdlets against AD LDS (see Start-IdleAdLds.ps1).
# The file name does not end with '.Tests.ps1', so the normal test run does not include it.

BeforeAll {
    if (-not $env:IDLE_TEST_AD_SERVER) {
        throw 'Set IDLE_TEST_AD_SERVER to the server that Start-IdleAdLds.ps1 returns.'
    }
    $script:Server = @{ Server = $env:IDLE_TEST_AD_SERVER }

    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module (Join-Path -Path $repoRoot -ChildPath 'src' 'IdLE' 'IdLE.psd1') -Force
    Import-Module -Name ActiveDirectory -WarningAction SilentlyContinue

    function Set-TestServer {
        # The provider uses the domain of the host. Default parameters in its module select the test server instead.
        param([string] $Name)

        & (Get-Module -Name 'IdLE.Provider.AD' -All) { param($s) $script:PSDefaultParameterValues = @{ '*-AD*:Server' = $s } } $Name
    }

    function Get-TestUser {
        param([string] $Key)

        Get-ADUser @script:Server -Filter "UserPrincipalName -eq '$Key'" -Properties *
    }

    $script:Users = 'CN=Users,DC=idle,DC=test'
    $script:Leavers = 'CN=Leavers,DC=idle,DC=test'
    foreach ($name in 'Users', 'Leavers') {
        New-ADObject @script:Server -Type container -Name $name -Path 'DC=idle,DC=test'
    }
    foreach ($name in 'Sales', "Partner's Team", 'Sales, EMEA') {
        New-ADGroup @script:Server -Name $name -GroupScope Global -Path $script:Users
    }
    $script:Group = @{ Kind = 'Group'; Id = "CN=Sales,$script:Users" }
}

Describe 'Active Directory provider with AD LDS' {
    BeforeEach {
        Set-TestServer -Name $env:IDLE_TEST_AD_SERVER
        $script:Provider = New-IdleADIdentityProvider -AllowDelete

        # New-ADUser ignores the sAMAccountName with AD LDS, so the tests use the UPN as key.
        $script:Key = 'u' + [guid]::NewGuid().ToString('N').Substring(0, 12) + '@idle.test'
        $script:Attributes = @{
            SamAccountName    = 'ignored'
            UserPrincipalName = $script:Key
            Path              = $script:Users
            GivenName         = 'Ann'
            Surname           = "O'Brien"
            DisplayName       = "Ann O'Brien ($script:Key)"
            Department        = 'IT'
            # AD LDS does not support "change password at next logon", which the provider sets for every password.
            Enabled           = $false
        }
    }

    It 'creates a user once, and finds it by UPN and GUID' {
        $script:Provider.CreateIdentity($script:Key, $script:Attributes, $null).Changed | Should -BeTrue
        $script:Provider.CreateIdentity($script:Key, $script:Attributes, $null).Changed | Should -BeFalse

        $user = Get-TestUser -Key $script:Key
        $user.Surname | Should -Be "O'Brien"
        $user.Department | Should -Be 'IT'
        $user.Enabled | Should -BeFalse
        foreach ($lookup in $script:Key, $user.ObjectGUID.ToString()) {
            $script:Provider.GetIdentity($lookup, $null).Attributes.DistinguishedName | Should -Be $user.DistinguishedName
        }
    }

    It 'sets and clears <Name>, and reports no change when repeated' -ForEach @(
        @{ Name = 'Country'; Property = 'c'; Value = 'DE' }
        @{ Name = 'Department'; Property = 'department'; Value = 'Sales & Service' }
        @{ Name = 'EmailAddress'; Property = 'mail'; Value = 'ann@idle.test' }
        @{ Name = 'Title'; Property = 'title'; Value = 'Lead' }
        @{ Name = 'EmployeeID'; Property = 'employeeID'; Value = '1001' }
    ) {
        $null = $script:Provider.CreateIdentity($script:Key, $script:Attributes, $null)

        $script:Provider.EnsureAttribute($script:Key, $Name, $Value, $null).Changed | Should -BeTrue
        (Get-TestUser -Key $script:Key).$Property | Should -Be $Value
        $script:Provider.EnsureAttribute($script:Key, $Name, $Value, $null).Changed | Should -BeFalse

        $script:Provider.EnsureAttribute($script:Key, $Name, $null, $null).Changed | Should -BeTrue
        (Get-TestUser -Key $script:Key).$Property | Should -BeNullOrEmpty
        $script:Provider.EnsureAttribute($script:Key, $Name, $null, $null).Changed | Should -BeFalse
    }

    It 'sets a manager by <Name>, and reports no change when repeated' -ForEach @(
        @{ Name = 'distinguished name'; Property = 'DistinguishedName' }
        @{ Name = 'UPN'; Property = 'UserPrincipalName' }
        @{ Name = 'GUID'; Property = 'ObjectGUID' }
    ) {
        $null = $script:Provider.CreateIdentity($script:Key, $script:Attributes, $null)
        $managerUpn = "m-$script:Key"
        New-ADUser @script:Server -Name "Power, $managerUpn" -UserPrincipalName $managerUpn -Path $script:Users
        $manager = Get-TestUser -Key $managerUpn
        $value = "$($manager.$Property)"

        $script:Provider.EnsureAttribute($script:Key, 'Manager', $value, $null).Changed | Should -BeTrue
        (Get-TestUser -Key $script:Key).Manager | Should -Be $manager.DistinguishedName
        $script:Provider.EnsureAttribute($script:Key, 'Manager', $value, $null).Changed | Should -BeFalse
    }

    It 'grants, lists and revokes a group, and reports no change when repeated' {
        $null = $script:Provider.CreateIdentity($script:Key, $script:Attributes, $null)
        $special = @{ Kind = 'Group'; Id = "CN=Partner's Team,$script:Users" }
        $comma = @{ Kind = 'Group'; Id = "CN=Sales\, EMEA,$script:Users" }

        foreach ($entitlement in $script:Group, $special, $comma) {
            $script:Provider.GrantEntitlement($script:Key, $entitlement, $null).Changed | Should -BeTrue
            $script:Provider.GrantEntitlement($script:Key, $entitlement, $null).Changed | Should -BeFalse
        }
        @((Get-TestUser -Key $script:Key).MemberOf | Sort-Object) | Should -Be @(@($script:Group.Id, $special.Id, $comma.Id) | Sort-Object)

        foreach ($entitlement in $script:Group, $special, $comma) {
            $script:Provider.RevokeEntitlement($script:Key, $entitlement, $null).Changed | Should -BeTrue
            $script:Provider.RevokeEntitlement($script:Key, $entitlement, $null).Changed | Should -BeFalse
        }
        @((Get-TestUser -Key $script:Key).MemberOf).Count | Should -Be 0
    }

    It 'lists the groups of a user' {
        $null = $script:Provider.CreateIdentity($script:Key, $script:Attributes, $null)
        $null = $script:Provider.GrantEntitlement($script:Key, $script:Group, $null)

        @($script:Provider.ListEntitlements($script:Key, $null)).Id | Should -Contain $script:Group.Id
    }

    It 'enables, disables, moves and deletes <Case>, and reports no change when repeated' -ForEach @(
        @{ Case = 'a user'; Prefix = '' }
        @{ Case = 'a user with a comma in the name'; Prefix = 'Power, ' }
    ) {
        $script:Attributes.DisplayName = "$Prefix$($script:Attributes.DisplayName)"
        $null = $script:Provider.CreateIdentity($script:Key, $script:Attributes, $null)

        # An account can be enabled only if it has a password.
        $password = ConvertTo-SecureString -String "Aa1!$([guid]::NewGuid())" -AsPlainText -Force
        Set-ADAccountPassword @script:Server -Identity (Get-TestUser -Key $script:Key) -Reset -NewPassword $password

        $script:Provider.EnableIdentity($script:Key, $null).Changed | Should -BeTrue
        $script:Provider.EnableIdentity($script:Key, $null).Changed | Should -BeFalse
        (Get-TestUser -Key $script:Key).Enabled | Should -BeTrue
        $script:Provider.DisableIdentity($script:Key, $null).Changed | Should -BeTrue
        $script:Provider.DisableIdentity($script:Key, $null).Changed | Should -BeFalse
        (Get-TestUser -Key $script:Key).Enabled | Should -BeFalse

        $script:Provider.MoveIdentity($script:Key, $script:Leavers, $null).Changed | Should -BeTrue
        $script:Provider.MoveIdentity($script:Key, $script:Leavers, $null).Changed | Should -BeFalse
        (Get-TestUser -Key $script:Key).DistinguishedName | Should -BeLike "*,$script:Leavers"
        (Get-TestUser -Key $script:Key).Name | Should -Be $script:Attributes.DisplayName

        $script:Provider.DeleteIdentity($script:Key, $null).Changed | Should -BeTrue
        $script:Provider.DeleteIdentity($script:Key, $null).Changed | Should -BeFalse
        Get-TestUser -Key $script:Key | Should -BeNullOrEmpty
    }

    It 'reports a server that is not reachable, and does not report a missing user' {
        Set-TestServer -Name 'dc1.does-not-exist.test'

        foreach ($action in { $script:Provider.DeleteIdentity($script:Key, $null) }, { $script:Provider.ListIdentities(@{}, $null) }) {
            $exception = $null
            try { $null = & $action } catch { $exception = $_.Exception }

            $exception | Should -Not -BeNullOrEmpty
            $exception.Message | Should -Not -BeLike "*Identity with*not found*"
            & (Get-Module -Name 'IdLE.Core' -All) { param($e) Test-IdleTransientError -Exception $e } $exception | Should -BeTrue
        }
    }
}
