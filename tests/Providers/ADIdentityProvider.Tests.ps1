# PSScriptAnalyzer suppression: Test file intentionally uses ConvertTo-SecureString -AsPlainText
# to create test data for password handling validation
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '')]
param()

Set-StrictMode -Version Latest

BeforeDiscovery {
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\_testHelpers.ps1')
    Import-IdleTestModule

    $testsRoot = Split-Path -Path $PSScriptRoot -Parent
    $repoRoot  = Split-Path -Path $testsRoot -Parent

    $identityContractPath = Join-Path -Path $repoRoot -ChildPath 'tests\ProviderContracts\IdentityProvider.Contract.ps1'
    if (-not (Test-Path -LiteralPath $identityContractPath -PathType Leaf)) {
        throw "Identity provider contract not found at: $identityContractPath"
    }
    . $identityContractPath

    $capabilitiesContractPath = Join-Path -Path $repoRoot -ChildPath 'tests\ProviderContracts\ProviderCapabilities.Contract.ps1'
    if (-not (Test-Path -LiteralPath $capabilitiesContractPath -PathType Leaf)) {
        throw "Provider capabilities contract not found at: $capabilitiesContractPath"
    }
    . $capabilitiesContractPath

    $entitlementContractPath = Join-Path -Path $repoRoot -ChildPath 'tests\ProviderContracts\EntitlementProvider.Contract.ps1'
    if (-not (Test-Path -LiteralPath $entitlementContractPath -PathType Leaf)) {
        throw "Entitlement provider contract not found at: $entitlementContractPath"
    }
    . $entitlementContractPath
}

Describe 'AD identity provider' {
    BeforeAll {
        $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
        $adProviderPath = Join-Path -Path $repoRoot -ChildPath 'src\IdLE.Provider.AD\IdLE.Provider.AD.psd1'
        
        if (Test-Path -LiteralPath $adProviderPath -PathType Leaf) {
            Import-Module $adProviderPath -Force
        }

        Mock -ModuleName 'IdLE.Provider.AD' -CommandName Test-IdleADPrerequisites -MockWith {
            [pscustomobject]@{
                PSTypeName      = 'IdLE.PrerequisitesResult'
                IsHealthy       = $true
                MissingRequired = @()
                Notes           = @()
            }
        }

        function New-FakeADAdapter {
            $store = @{}

            $adapter = [pscustomobject]@{
                PSTypeName = 'FakeADAdapter'
                Store      = $store
                # DN of the primary group of all users. Active Directory never returns it in memberOf.
                PrimaryGroupDN = $null
            }

            # The tests with the real adapter are in ADAdapter.Tests.ps1. This one only keeps users in memory.
            $adapter | Add-Member -MemberType ScriptMethod -Name AddUser -Value {
                param([string]$SamAccountName, [string]$Upn)
                $user = [pscustomobject]@{
                    ObjectGuid         = [guid]::NewGuid()
                    sAMAccountName     = $SamAccountName
                    UserPrincipalName  = $Upn
                    DistinguishedName  = "CN=$SamAccountName,OU=Users,DC=domain,DC=local"
                    Enabled            = $true
                    GivenName          = $null
                    Surname            = $null
                    DisplayName        = $null
                    Description        = $null
                    Department         = $null
                    Title              = $null
                    EmailAddress       = $null
                    Manager            = $null
                    Groups             = @()
                }
                $this.Store[$user.ObjectGuid.ToString()] = $user
                return $user
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name ResolveManagerDN -Value {
                param($Value)
                $this.GetUserBySam($Value).DistinguishedName
            } -Force

            # Auto-creation behavior: The fake adapter auto-creates identities on lookup
            # to support provider contract tests (which expect this behavior from test providers).
            # This differs from the real AD adapter which will throw when an identity is not found.
            # Note: This fake adapter may auto-create identities for multiple lookup methods
            # (e.g., UPN and sAMAccountName), so tests that rely on non-existence should not
            # assume that a given lookup will return $null as the real adapter would.

            $adapter | Add-Member -MemberType ScriptMethod -Name GetUserByUpn -Value {
                param([string]$Upn)
                foreach ($key in $this.Store.Keys) {
                    if ($this.Store[$key].UserPrincipalName -eq $Upn) {
                        return $this.Store[$key]
                    }
                }
                
                # Auto-create for contract test compatibility
                return $this.AddUser(($Upn -replace '@.*$', ''), $Upn)
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name GetUserBySam -Value {
                param([string]$SamAccountName)
                foreach ($key in $this.Store.Keys) {
                    if ($this.Store[$key].sAMAccountName -eq $SamAccountName) {
                        return $this.Store[$key]
                    }
                }
                
                # Auto-create for test compatibility (like Mock provider)
                return $this.AddUser($SamAccountName, "$SamAccountName@domain.local")
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name GetUserByGuid -Value {
                param([string]$Guid)
                if ($this.Store.ContainsKey($Guid)) {
                    return $this.Store[$Guid]
                }
                return $null
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name NewUser -Value {
                param([string]$IdentityKey, [hashtable]$Attributes, [bool]$Enabled)
                $null = $Attributes
                $user = $this.AddUser($IdentityKey, "$IdentityKey@domain.local")
                $user.Enabled = $Enabled
                return $user
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name SetUser -Value {
                param([string]$Identity, [string]$AttributeName, $Value, $CurrentValue)
                
                $user = $null
                foreach ($key in $this.Store.Keys) {
                    if ($this.Store[$key].DistinguishedName -eq $Identity) {
                        $user = $this.Store[$key]
                        break
                    }
                }

                if ($null -eq $user) {
                    throw "User not found: $Identity"
                }

                $user | Add-Member -NotePropertyName $AttributeName -NotePropertyValue $Value -Force
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name DisableUser -Value {
                param([string]$Identity)
                
                $user = $null
                foreach ($key in $this.Store.Keys) {
                    if ($this.Store[$key].DistinguishedName -eq $Identity) {
                        $user = $this.Store[$key]
                        break
                    }
                }

                if ($null -eq $user) {
                    throw "User not found: $Identity"
                }

                $user.Enabled = $false
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name EnableUser -Value {
                param([string]$Identity)
                
                $user = $null
                foreach ($key in $this.Store.Keys) {
                    if ($this.Store[$key].DistinguishedName -eq $Identity) {
                        $user = $this.Store[$key]
                        break
                    }
                }

                if ($null -eq $user) {
                    throw "User not found: $Identity"
                }

                $user.Enabled = $true
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name MoveObject -Value {
                param([string]$Identity, [string]$TargetPath)
                
                $user = $null
                foreach ($key in $this.Store.Keys) {
                    if ($this.Store[$key].DistinguishedName -eq $Identity) {
                        $user = $this.Store[$key]
                        break
                    }
                }

                if ($null -eq $user) {
                    throw "User not found: $Identity"
                }

                $cn = [regex]::Match($user.DistinguishedName, '^CN=(?:\\.|[^,\\])+').Value
                $user.DistinguishedName = "$cn,$TargetPath"
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name DeleteUser -Value {
                param([string]$Identity)
                
                $keyToRemove = $null
                foreach ($key in $this.Store.Keys) {
                    if ($this.Store[$key].DistinguishedName -eq $Identity) {
                        $keyToRemove = $key
                        break
                    }
                }

                if ($null -ne $keyToRemove) {
                    $this.Store.Remove($keyToRemove)
                }
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name GetGroupById -Value {
                param([string]$Identity)
                
                return [pscustomobject]@{
                    DistinguishedName = $Identity
                    Name = ($Identity -split ',')[0] -replace '^CN=', ''
                    sAMAccountName = ($Identity -split ',')[0] -replace '^CN=', ''
                    ObjectGuid = [guid]::NewGuid()
                }
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name AddGroupMember -Value {
                param([string]$GroupIdentity, [string]$MemberIdentity)
                
                $user = $null
                foreach ($key in $this.Store.Keys) {
                    if ($this.Store[$key].DistinguishedName -eq $MemberIdentity) {
                        $user = $this.Store[$key]
                        break
                    }
                }

                if ($null -eq $user) {
                    throw "User not found: $MemberIdentity"
                }

                if ($null -eq $user.Groups) {
                    $user.Groups = @()
                }

                # Store as object with metadata for entitlement tracking
                $existingGroup = $user.Groups | Where-Object { $_.Id -eq $GroupIdentity }
                if ($null -eq $existingGroup) {
                    $user.Groups = @($user.Groups) + @([pscustomobject]@{ Id = $GroupIdentity; Kind = 'Group' })
                    return $true
                }
                return $false
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name RemoveGroupMember -Value {
                param([string]$GroupIdentity, [string]$MemberIdentity)
                
                $user = $null
                foreach ($key in $this.Store.Keys) {
                    if ($this.Store[$key].DistinguishedName -eq $MemberIdentity) {
                        $user = $this.Store[$key]
                        break
                    }
                }

                if ($null -eq $user) {
                    throw "User not found: $MemberIdentity"
                }

                $wasMember = $null -ne ($user.Groups | Where-Object { $_.Id -eq $GroupIdentity })
                if ($null -ne $user.Groups) {
                    $user.Groups = @($user.Groups | Where-Object { $_.Id -ne $GroupIdentity })
                }
                return $wasMember
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name GetUserGroups -Value {
                param([string]$Identity)
                
                $user = $null
                foreach ($key in $this.Store.Keys) {
                    if ($this.Store[$key].DistinguishedName -eq $Identity) {
                        $user = $this.Store[$key]
                        break
                    }
                }

                if ($null -eq $user) {
                    throw "User not found: $Identity"
                }

                $groups = @()
                if ($null -ne $user.Groups) {
                    foreach ($groupEntry in $user.Groups) {
                        $groupDn = if ($groupEntry -is [string]) { $groupEntry } else { $groupEntry.Id }
                        if ($groupDn -eq $this.PrimaryGroupDN) { continue }
                        $groups += [pscustomobject]@{
                            DistinguishedName = $groupDn
                            Name = ($groupDn -split ',')[0] -replace '^CN=', ''
                        }
                    }
                }
                return $groups
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name ListUsers -Value {
                param([hashtable]$Filter)
                
                $results = @()
                foreach ($key in $this.Store.Keys) {
                    $user = $this.Store[$key]
                    
                    if ($null -ne $Filter -and $Filter.ContainsKey('Search')) {
                        $search = $Filter['Search']
                        if ($user.sAMAccountName -like "$search*" -or $user.UserPrincipalName -like "$search*") {
                            $results += $user
                        }
                    }
                    else {
                        $results += $user
                    }
                }
                return $results
            } -Force

            return $adapter
        }

        $script:FakeAdapter = New-FakeADAdapter
    }

    Context 'Provider contract tests' {
        Invoke-IdleIdentityProviderContractTests -NewProvider {
            New-IdleADIdentityProvider -Adapter $script:FakeAdapter
        }

        Invoke-IdleProviderCapabilitiesContractTests -ProviderFactory {
            New-IdleADIdentityProvider -Adapter $script:FakeAdapter
        }

        # Note: Generic entitlement contract tests are skipped for AD provider because:
        # - AD only supports Kind='Group' (not arbitrary entitlement kinds like 'Contract')
        # - Generic contract tests use Kind='Contract' which doesn't match AD's behavior
        # - AD-specific entitlement tests with Kind='Group' are in the 'Idempotency' context below
    }

    Context 'AD-specific entitlement operations' {
        BeforeAll {
            $adapter = New-FakeADAdapter
            $provider = New-IdleADIdentityProvider -Adapter $adapter
            $script:TestProvider = $provider
            $script:TestAdapter = $adapter
        }

        It 'Exposes required entitlement methods' {
            $script:TestProvider.PSObject.Methods.Name | Should -Contain 'ListEntitlements'
            $script:TestProvider.PSObject.Methods.Name | Should -Contain 'GrantEntitlement'
            $script:TestProvider.PSObject.Methods.Name | Should -Contain 'RevokeEntitlement'
        }

        It 'GrantEntitlement returns stable result shape with Kind=Group' {
            $testUser = $script:TestAdapter.NewUser('EntTest1', @{ SamAccountName = 'enttest1' }, $true)
            $id = $testUser.ObjectGuid.ToString()

            $entitlement = @{
                Kind        = 'Group'
                Id          = 'CN=TestGroup,OU=Groups,DC=domain,DC=local'
                DisplayName = 'Test Group'
            }

            $result = $script:TestProvider.GrantEntitlement($id, $entitlement)

            $result | Should -Not -BeNullOrEmpty
            $result.PSObject.Properties.Name | Should -Contain 'Changed'
            $result.PSObject.Properties.Name | Should -Contain 'IdentityKey'
            $result.PSObject.Properties.Name | Should -Contain 'Entitlement'
            $result.Changed | Should -BeOfType [bool]
            $result.Entitlement.Kind | Should -Be 'Group'
        }

        It 'GrantEntitlement is idempotent with Kind=Group' {
            $testUser = $script:TestAdapter.NewUser('EntTest2', @{ SamAccountName = 'enttest2' }, $true)
            $id = $testUser.ObjectGuid.ToString()

            $entitlement = @{
                Kind = 'Group'
                Id   = 'CN=IdempotentGroup,OU=Groups,DC=domain,DC=local'
            }

            $r1 = $script:TestProvider.GrantEntitlement($id, $entitlement)
            $r2 = $script:TestProvider.GrantEntitlement($id, $entitlement)

            $r1.Changed | Should -BeTrue
            $r2.Changed | Should -BeFalse
        }

        It 'RevokeEntitlement is idempotent with Kind=Group' {
            $testUser = $script:TestAdapter.NewUser('EntTest3', @{ SamAccountName = 'enttest3' }, $true)
            $id = $testUser.ObjectGuid.ToString()

            $entitlement = @{
                Kind = 'Group'
                Id   = 'CN=RevokeGroup,OU=Groups,DC=domain,DC=local'
            }

            $script:TestProvider.GrantEntitlement($id, $entitlement) | Out-Null

            $r1 = $script:TestProvider.RevokeEntitlement($id, $entitlement)
            $r2 = $script:TestProvider.RevokeEntitlement($id, $entitlement)

            $r1.Changed | Should -BeTrue
            $r2.Changed | Should -BeFalse
        }

        It 'ListEntitlements reflects grant and revoke operations with Kind=Group' {
            $testUser = $script:TestAdapter.NewUser('EntTest4', @{ SamAccountName = 'enttest4' }, $true)
            $id = $testUser.ObjectGuid.ToString()

            $entitlement = @{
                Kind = 'Group'
                Id   = 'CN=ListTestGroup,OU=Groups,DC=domain,DC=local'
            }

            $before = @($script:TestProvider.ListEntitlements($id))

            $script:TestProvider.GrantEntitlement($id, $entitlement) | Out-Null
            $afterGrant = @($script:TestProvider.ListEntitlements($id))

            $script:TestProvider.RevokeEntitlement($id, $entitlement) | Out-Null
            $afterRevoke = @($script:TestProvider.ListEntitlements($id))

            @($afterGrant | Where-Object { $_.Kind -eq 'Group' -and $_.Id -eq $entitlement.Id }).Count | Should -Be 1
            @($afterRevoke | Where-Object { $_.Kind -eq 'Group' -and $_.Id -eq $entitlement.Id }).Count | Should -Be 0
        }

        It 'ListEntitlements excludes the primary group (AD primary group cannot be revoked)' {
            $primaryGroupDN = 'CN=Domain Users,CN=Users,DC=domain,DC=local'
            $adapter = New-FakeADAdapter
            $adapter.PrimaryGroupDN = $primaryGroupDN
            $provider = New-IdleADIdentityProvider -Adapter $adapter

            $testUser = $adapter.NewUser('EntTest5', @{ SamAccountName = 'enttest5' }, $true)
            $id = $testUser.ObjectGuid.ToString()

            # Grant both a regular group and the primary group
            $provider.GrantEntitlement($id, @{ Kind = 'Group'; Id = 'CN=RegularGroup,OU=Groups,DC=domain,DC=local' }) | Out-Null
            $provider.GrantEntitlement($id, @{ Kind = 'Group'; Id = $primaryGroupDN }) | Out-Null

            $result = @($provider.ListEntitlements($id))

            # Regular group must appear
            @($result | Where-Object { $_.Id -eq 'CN=RegularGroup,OU=Groups,DC=domain,DC=local' }).Count | Should -Be 1
            # Primary group must NOT appear
            @($result | Where-Object { $_.Id -eq $primaryGroupDN }).Count | Should -Be 0
        }
    }

    Context 'Identity resolution' {
        BeforeAll {
            $adapter = New-FakeADAdapter
            $provider = New-IdleADIdentityProvider -Adapter $adapter

            $testUser = $adapter.NewUser('TestUser', @{
                SamAccountName = 'testuser'
                UserPrincipalName = 'testuser@domain.local'
                GivenName = 'Test'
                Surname = 'User'
            }, $true)

            $script:TestProvider = $provider
            $script:TestGuid = $testUser.ObjectGuid.ToString()
            $script:TestUpn = $testUser.UserPrincipalName
            $script:TestSam = $testUser.sAMAccountName
        }

        It 'Resolves identity by GUID' {
            $identity = $script:TestProvider.GetIdentity($script:TestGuid)
            $identity.IdentityKey | Should -Be $script:TestGuid
            $identity.Attributes['sAMAccountName'] | Should -Be $script:TestSam
        }

        It 'Resolves identity by UPN' {
            $identity = $script:TestProvider.GetIdentity($script:TestUpn)
            $identity.IdentityKey | Should -Be $script:TestUpn
            $identity.Attributes['UserPrincipalName'] | Should -Be $script:TestUpn
        }

        It 'Resolves identity by sAMAccountName' {
            $identity = $script:TestProvider.GetIdentity($script:TestSam)
            $identity.IdentityKey | Should -Be $script:TestSam
            $identity.Attributes['sAMAccountName'] | Should -Be $script:TestSam
        }

        It 'Returns identity for nonexistent user (auto-creates in test adapter)' {
            $identity = $script:TestProvider.GetIdentity('nonexistent-auto')
            $identity | Should -Not -BeNullOrEmpty
            $identity.IdentityKey | Should -Be 'nonexistent-auto'
        }
    }

    Context 'LDAP filter escaping (ProtectLdapFilterValue)' {
        BeforeAll {
            # Import the private New-IdleADAdapter function to test the real implementation
            $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
            $adapterScriptPath = Join-Path -Path $repoRoot -ChildPath 'src\IdLE.Provider.AD\Private\New-IdleADAdapter.ps1'
            
            if (-not (Test-Path -LiteralPath $adapterScriptPath -PathType Leaf)) {
                throw "New-IdleADAdapter script not found at: $adapterScriptPath"
            }
            
            # Dot-source the adapter script to make New-IdleADAdapter available
            . $adapterScriptPath
            
            # Create a real adapter instance to test the actual ProtectLdapFilterValue implementation
            $script:TestEscapeAdapter = New-IdleADAdapter
        }

        It 'Escapes backslash character' {
            $result = $script:TestEscapeAdapter.ProtectLdapFilterValue('test\value')
            $result | Should -Be 'test\5cvalue'
        }

        It 'Escapes asterisk character' {
            $result = $script:TestEscapeAdapter.ProtectLdapFilterValue('test*value')
            $result | Should -Be 'test\2avalue'
        }

        It 'Escapes left parenthesis' {
            $result = $script:TestEscapeAdapter.ProtectLdapFilterValue('test(value')
            $result | Should -Be 'test\28value'
        }

        It 'Escapes right parenthesis' {
            $result = $script:TestEscapeAdapter.ProtectLdapFilterValue('test)value')
            $result | Should -Be 'test\29value'
        }

        It 'Escapes null byte' {
            $result = $script:TestEscapeAdapter.ProtectLdapFilterValue("test`0value")
            $result | Should -Be 'test\00value'
        }

        It 'Escapes multiple special characters in one string' {
            $result = $script:TestEscapeAdapter.ProtectLdapFilterValue('test*\()value')
            $result | Should -Be 'test\2a\5c\28\29value'
        }

        It 'Returns unchanged string when no special characters present' {
            $result = $script:TestEscapeAdapter.ProtectLdapFilterValue('testvalue123')
            $result | Should -Be 'testvalue123'
        }

        It 'Handles empty string' {
            $result = $script:TestEscapeAdapter.ProtectLdapFilterValue('')
            $result | Should -Be ''
        }

        It 'Can be called from within a ScriptMethod (fixes scope issue)' {
            # This verifies that the fix works: ProtectLdapFilterValue is accessible via $this
            # from within another ScriptMethod (like GetUserBySam).
            # The real integration test is that all the provider contract tests pass,
            # which exercise GetUserBySam, GetUserByUpn, and ListUsers that all use ProtectLdapFilterValue.
            # Here we just verify the method exists and is a ScriptMethod.
            $script:TestEscapeAdapter.PSObject.Methods['ProtectLdapFilterValue'] | Should -Not -BeNullOrEmpty
            $script:TestEscapeAdapter.PSObject.Methods['ProtectLdapFilterValue'].MemberType | Should -Be 'ScriptMethod'
        }
    }

    Context 'Idempotency' {
        BeforeEach {
            $adapter = New-FakeADAdapter
            $provider = New-IdleADIdentityProvider -Adapter $adapter -AllowDelete
            $script:TestProvider = $provider
            $script:TestAdapter = $adapter
        }

        It 'CreateIdentity is idempotent - returns Changed=$false if identity exists' {
            $attrs = @{
                SamAccountName = 'idempotent1'
                UserPrincipalName = 'idempotent1@domain.local'
                GivenName = 'Test'
                Surname = 'User'
            }

            # Pre-create the user using the adapter
            $script:TestAdapter.NewUser('idempotent1', $attrs, $true) | Out-Null

            # Now create should be idempotent
            $result1 = $script:TestProvider.CreateIdentity('idempotent1', $attrs)
            $result1.Changed | Should -BeFalse

            $result2 = $script:TestProvider.CreateIdentity('idempotent1', $attrs)
            $result2.Changed | Should -BeFalse
        }

        It 'DisableIdentity is idempotent' {
            $testUser = $script:TestAdapter.NewUser('DisableTest', @{ SamAccountName = 'distest' }, $true)
            $guid = $testUser.ObjectGuid.ToString()

            $result1 = $script:TestProvider.DisableIdentity($guid)
            $result1.Changed | Should -BeTrue

            $result2 = $script:TestProvider.DisableIdentity($guid)
            $result2.Changed | Should -BeFalse
        }

        It 'EnableIdentity is idempotent' {
            $testUser = $script:TestAdapter.NewUser('EnableTest', @{ SamAccountName = 'entest' }, $false)
            $guid = $testUser.ObjectGuid.ToString()

            $result1 = $script:TestProvider.EnableIdentity($guid)
            $result1.Changed | Should -BeTrue

            $result2 = $script:TestProvider.EnableIdentity($guid)
            $result2.Changed | Should -BeFalse
        }

        # Active Directory escapes special characters in the distinguished name.
        It 'MoveIdentity is idempotent for CN=<Cn>' -ForEach @(
            @{ Cn = 'MoveTest' }
            @{ Cn = 'Power\, Max' }
            @{ Cn = 'Power\, Max\, Dr.' }
            @{ Cn = 'Max \"Mad\" Power' }
            @{ Cn = 'Power \\' }
            @{ Cn = 'Power\0AMax' }
        ) {
            $testUser = $script:TestAdapter.NewUser('MoveTest', @{}, $true)
            $testUser.DistinguishedName = "CN=$Cn,OU=Source,DC=domain,DC=local"
            $guid = $testUser.ObjectGuid.ToString()

            $targetOu = 'OU=Target,DC=domain,DC=local'

            $result1 = $script:TestProvider.MoveIdentity($guid, $targetOu)
            $result1.Changed | Should -BeTrue

            $result2 = $script:TestProvider.MoveIdentity($guid, $targetOu)
            $result2.Changed | Should -BeFalse
            $script:TestAdapter.GetUserByGuid($guid).DistinguishedName | Should -Be "CN=$Cn,$targetOu"
        }

        It 'DeleteIdentity is idempotent - returns Changed=$false if already deleted' {
            $testUser = $script:TestAdapter.NewUser('DeleteTest', @{ SamAccountName = 'deltest' }, $true)
            $guid = $testUser.ObjectGuid.ToString()

            $result1 = $script:TestProvider.DeleteIdentity($guid)
            $result1.Changed | Should -BeTrue

            $result2 = $script:TestProvider.DeleteIdentity($guid)
            $result2.Changed | Should -BeFalse
        }
    }

    Context 'Capabilities' {
        It 'Advertises all expected entitlement capabilities' {
            $adapter = New-FakeADAdapter
            $provider = New-IdleADIdentityProvider -Adapter $adapter

            $caps = $provider.GetCapabilities()
            $caps | Should -Contain 'IdLE.Entitlement.List'
            $caps | Should -Contain 'IdLE.Entitlement.Grant'
            $caps | Should -Contain 'IdLE.Entitlement.Revoke'
            $caps | Should -Contain 'IdLE.Entitlement.Prune'
        }
    }

    Context 'AllowDelete gating' {
        It 'Advertises Delete capability when AllowDelete=$true' {
            $adapter = New-FakeADAdapter
            $provider = New-IdleADIdentityProvider -Adapter $adapter -AllowDelete

            $caps = $provider.GetCapabilities()
            $caps | Should -Contain 'IdLE.Identity.Delete'
        }

        It 'Does not advertise Delete capability when AllowDelete=$false' {
            $adapter = New-FakeADAdapter
            $provider = New-IdleADIdentityProvider -Adapter $adapter

            $caps = $provider.GetCapabilities()
            $caps | Should -Not -Contain 'IdLE.Identity.Delete'
        }

        It 'Throws when DeleteIdentity is called without AllowDelete' {
            $adapter = New-FakeADAdapter
            $provider = New-IdleADIdentityProvider -Adapter $adapter
            
            $testUser = $adapter.NewUser('DeleteGateTest', @{ SamAccountName = 'delgate' }, $true)
            $guid = $testUser.ObjectGuid.ToString()

            { $provider.DeleteIdentity($guid) } | Should -Throw -ExpectedMessage '*AllowDelete*'
        }
    }

    Context 'Attribute validation (strict mode)' {
        BeforeAll {
            $adapter = New-FakeADAdapter
            $provider = New-IdleADIdentityProvider -Adapter $adapter
            $script:ValidationTestProvider = $provider
            $script:ValidationTestAdapter = $adapter
        }

        It 'CreateIdentity error message lists unsupported attributes' {
            $attrs = @{
                GivenName = 'Test'
                InvalidAttr1 = 'Value1'
                InvalidAttr2 = 'Value2'
            }

            { $script:ValidationTestProvider.CreateIdentity('validationtest2', $attrs) } | 
                Should -Throw -ExpectedMessage '*InvalidAttr1*'
        }

        It 'CreateIdentity succeeds with all supported attributes' {
            $attrs = @{
                SamAccountName = 'validationtest3'
                UserPrincipalName = 'test3@example.com'
                GivenName = 'Test'
                Surname = 'User'
                DisplayName = 'Test User'
                Description = 'Test Description'
                Department = 'IT'
                Title = 'Engineer'
                EmailAddress = 'test@example.com'
                Enabled = $true
            }

            { $script:ValidationTestProvider.CreateIdentity('validationtest3', $attrs) } | Should -Not -Throw
        }

        It 'CreateIdentity accepts OtherAttributes hashtable' {
            $attrs = @{
                GivenName = 'Test'
                Surname = 'User'
                OtherAttributes = @{
                    extensionAttribute1 = 'CustomValue1'
                    employeeType = 'Contractor'
                }
            }

            { $script:ValidationTestProvider.CreateIdentity('validationtest4', $attrs) } | Should -Not -Throw
        }

        It 'CreateIdentity throws when OtherAttributes is not a hashtable' {
            $attrs = @{
                GivenName = 'Test'
                Surname = 'User'
                OtherAttributes = 'NotAHashtable'
            }

            { $script:ValidationTestProvider.CreateIdentity('validationtest5', $attrs) } | 
                Should -Throw -ExpectedMessage '*OtherAttributes*must be a hashtable*'
        }

        It 'EnsureAttribute error message lists the unsupported attribute' {
            { $script:ValidationTestProvider.EnsureAttribute('validationtest1', 'CustomLdapAttr', 'Value') } | 
                Should -Throw -ExpectedMessage '*CustomLdapAttr*'
        }

        It 'EnsureAttribute succeeds with supported attributes' {
            $supportedAttrs = @(
                'GivenName', 'Surname', 'DisplayName', 'Description', 'Department', 'Title',
                'EmailAddress', 'UserPrincipalName', 'Manager',
                'SamAccountName', 'Initials', 'Company', 'Division', 'Office',
                'EmployeeID', 'EmployeeNumber', 'OfficePhone', 'MobilePhone', 'HomePhone', 'Fax',
                'StreetAddress', 'City', 'State', 'PostalCode', 'Country', 'POBox', 'HomePage',
                'HomeDirectory', 'HomeDrive', 'ProfilePath', 'ScriptPath'
            )

            foreach ($attr in $supportedAttrs) {
                { $script:ValidationTestProvider.EnsureAttribute('validationtest1', $attr, 'TestValue') } | Should -Not -Throw
            }
        }

        It 'EnsureAttribute rejects CreateIdentity-only attributes' {
            $createOnlyAttrs = @('Path', 'AccountPassword', 'AccountPasswordAsPlainText', 'Enabled')

            foreach ($attr in $createOnlyAttrs) {
                { $script:ValidationTestProvider.EnsureAttribute('validationtest1', $attr, 'TestValue') } | 
                    Should -Throw -ExpectedMessage '*Unsupported attribute*'
            }
        }

        It 'EnsureAttribute accepts OtherAttributes container with LDAP attribute hashtable' {
            # OtherAttributes is now a supported container for custom LDAP attributes
            { $script:ValidationTestProvider.EnsureAttribute('validationtest1', 'OtherAttributes', @{ mobile = 'test' }) } | 
                Should -Not -Throw
        }

        It 'EnsureAttribute throws when OtherAttributes value is not a hashtable' {
            { $script:ValidationTestProvider.EnsureAttribute('validationtest1', 'OtherAttributes', 'mobile=123') } | 
                Should -Throw -ExpectedMessage "*'OtherAttributes' must be a hashtable*"
        }

        It 'EnsureAttribute with OtherAttributes sets $null value to clear LDAP attribute' {
            # Pre-set the custom attribute on the user
            $testUser = $script:ValidationTestAdapter.GetUserBySam('validationtest1')
            $testUser | Add-Member -MemberType NoteProperty -Name 'mobile' -Value '+1234567890' -Force

            $result = $script:ValidationTestProvider.EnsureAttribute('validationtest1', 'OtherAttributes', @{ mobile = $null })

            $result.Changed | Should -BeTrue
        }

        It 'EnsureAttribute with OtherAttributes is idempotent when LDAP attribute is already null' {
            # Pre-set the custom LDAP attribute to null
            $testUser = $script:ValidationTestAdapter.GetUserBySam('validationtest1')
            $testUser | Add-Member -MemberType NoteProperty -Name 'mobile' -Value $null -Force

            $result = $script:ValidationTestProvider.EnsureAttribute('validationtest1', 'OtherAttributes', @{ mobile = $null })

            $result.Changed | Should -BeFalse
        }
        It 'EnsureAttribute with $null value clears a named attribute' {
            # Pre-set an attribute on the user
            $testUser = $script:ValidationTestAdapter.GetUserBySam('validationtest1')
            $testUser.GivenName = 'OldFirst'

            $result = $script:ValidationTestProvider.EnsureAttribute('validationtest1', 'GivenName', $null)

            $result.Changed | Should -BeTrue
            $result.Value | Should -BeNullOrEmpty
        }

        It 'EnsureAttribute with $null is idempotent when attribute is already null' {
            # Pre-set the attribute to null
            $testUser = $script:ValidationTestAdapter.GetUserBySam('validationtest1')
            $testUser.GivenName = $null

            $result = $script:ValidationTestProvider.EnsureAttribute('validationtest1', 'GivenName', $null)

            $result.Changed | Should -BeFalse
        }
    }

    Context 'LDAP names of attributes' {
        It 'maps every attribute of the EnsureAttributes contract, so that it can be cleared' {
            InModuleScope 'IdLE.Provider.AD' {
                $contract = Get-IdleADAttributeContract -Operation 'EnsureAttributes'
                foreach ($name in @($contract.Keys | Where-Object { $contract[$_].Target -eq 'Parameter' })) {
                    Get-IdleADAttributeLDAPField -AttributeName $name | Should -Not -BeNullOrEmpty -Because "$name is supported"
                }
                Get-IdleADAttributeLDAPField -AttributeName 'EmailAddress' | Should -Be 'mail'
                Get-IdleADAttributeLDAPField -AttributeName 'Unknown' | Should -BeNullOrEmpty
            }
        }

        It 'clears the same attribute that Set-ADUser -Country writes (regression)' {
            InModuleScope 'IdLE.Provider.AD' {
                # Stub for the ActiveDirectory cmdlet, which is not available in CI.
                $script:SetADUserCalls = [System.Collections.Generic.List[hashtable]]::new()
                function script:Set-ADUser {
                    param($Identity, $Country, $Clear, $ErrorAction)
                    $null = $Identity, $Country, $Clear, $ErrorAction
                    $script:SetADUserCalls.Add($PSBoundParameters)
                }

                try {
                    $adapter = New-IdleADAdapter
                    $adapter.SetUser('CN=User', 'Country', 'DE', $null)
                    $adapter.SetUser('CN=User', 'Country', $null, 'DE')

                    $script:SetADUserCalls[0]['Country'] | Should -Be 'DE'
                    $script:SetADUserCalls[1]['Clear'] | Should -BeExactly 'c'
                }
                finally {
                    Remove-Item -Path 'Function:\Set-ADUser'
                    Remove-Variable -Name SetADUserCalls -Scope Script
                }
            }
        }
    }

    Context 'ResolveEntitlement' {
        BeforeAll {
            $adapter = New-FakeADAdapter
            $script:NormProvider = New-IdleADIdentityProvider -Adapter $adapter
        }

        It 'Exposes ResolveEntitlement as a ScriptMethod' {
            $script:NormProvider.PSObject.Methods.Name | Should -Contain 'ResolveEntitlement'
        }

        It 'Normalizes a Group entitlement with a DN Id to canonical DN' {
            $ent = @{ Kind = 'Group'; Id = 'CN=TestGroup,OU=Groups,DC=domain,DC=local' }
            $result = $script:NormProvider.ResolveEntitlement($ent, $null)
            $result.Kind | Should -Be 'Group'
            $result.Id   | Should -Be 'CN=TestGroup,OU=Groups,DC=domain,DC=local'
        }

        It 'Returns the canonical Kind casing' {
            $ent = @{ Kind = 'group'; Id = 'CN=TestGroup,OU=Groups,DC=domain,DC=local' }
            $result = $script:NormProvider.ResolveEntitlement($ent, $null)
            $result.Kind | Should -BeExactly 'Group'
        }

        It 'Throws for a Kind other than Group' {
            $ent = [pscustomobject]@{ Kind = 'License'; Id = 'Some-License-Id' }
            { $script:NormProvider.ResolveEntitlement($ent, $null) } |
                Should -Throw -ExpectedMessage "*Kind 'License' is not supported by the AD provider*"
        }
    }

    Context 'Entitlement Kind validation' {
        BeforeEach {
            $script:KindAdapter = New-FakeADAdapter
            $script:KindProvider = New-IdleADIdentityProvider -Adapter $script:KindAdapter
            $testUser = $script:KindAdapter.NewUser('KindUser', @{ SamAccountName = 'kinduser' }, $true)
            $script:KindUserId = $testUser.ObjectGuid.ToString()
        }

        It 'GrantEntitlement rejects an AdministrativeUnit instead of resolving a group with the same name' {
            # Regression: Kind was ignored and the Id was resolved as a group.
            $script:KindProvider.GrantEntitlement($script:KindUserId, @{ Kind = 'Group'; Id = 'CN=Sales,OU=Groups,DC=domain,DC=local' }) | Out-Null
            $script:KindProvider.RevokeEntitlement($script:KindUserId, @{ Kind = 'Group'; Id = 'CN=Sales,OU=Groups,DC=domain,DC=local' }) | Out-Null

            { $script:KindProvider.GrantEntitlement($script:KindUserId, @{ Kind = 'AdministrativeUnit'; Id = 'CN=Sales,OU=Groups,DC=domain,DC=local' }) } |
                Should -Throw -ExpectedMessage "*Kind 'AdministrativeUnit' is not supported by the AD provider. Supported Kinds: Group.*"

            @($script:KindProvider.ListEntitlements($script:KindUserId)).Count | Should -Be 0
        }

        It 'RevokeEntitlement rejects an unsupported Kind' {
            { $script:KindProvider.RevokeEntitlement($script:KindUserId, @{ Kind = 'Groups'; Id = 'CN=Sales,OU=Groups,DC=domain,DC=local' }) } |
                Should -Throw -ExpectedMessage "*Kind 'Groups' is not supported by the AD provider*"
        }

        It 'Accepts Group case-insensitively and returns the canonical casing' {
            $result = $script:KindProvider.GrantEntitlement($script:KindUserId, @{ Kind = 'GROUP'; Id = 'CN=Sales,OU=Groups,DC=domain,DC=local' })
            $result.Entitlement.Kind | Should -BeExactly 'Group'
        }

        It 'ListEntitlements accepts Kind = Group' {
            $script:KindProvider.GrantEntitlement($script:KindUserId, @{ Kind = 'Group'; Id = 'CN=Sales,OU=Groups,DC=domain,DC=local' }) | Out-Null
            @($script:KindProvider.ListEntitlements($script:KindUserId, $null, 'Group')).Count | Should -Be 1
        }

        It 'ListEntitlements rejects an unsupported Kind' {
            { $script:KindProvider.ListEntitlements($script:KindUserId, $null, 'AdministrativeUnit') } |
                Should -Throw -ExpectedMessage "*Kind 'AdministrativeUnit' is not supported by the AD provider*"
        }
    }

    Context 'Auth session' {
        BeforeAll {
            $script:SessionAdapter = [pscustomobject]@{ Name = 'host process' }
            $script:SessionTestProvider = New-IdleADIdentityProvider -Adapter $script:SessionAdapter -WarningAction SilentlyContinue
        }

        It 'uses the account of the host process for the session type HostProcess' {
            $session = (New-IdleAuthSession -AuthSessionType 'HostProcess').AcquireAuthSession('', $null)

            $script:SessionTestProvider.GetEffectiveAdapter($session).Name | Should -Be 'host process'
        }

        It 'rejects <Case>, and does not use the account of the host process' -ForEach @(
            @{ Case = 'a token'; Session = 'token' }
            @{ Case = 'an object with an empty credential'; Session = [pscustomobject]@{ Credential = $null } }
        ) {
            { $script:SessionTestProvider.GetEffectiveAdapter($Session) } | Should -Throw -ExpectedMessage '*AuthSession format not recognized*'
        }
    }

    Context 'Events in a run' {
        It 'writes the documented events when a plan creates and changes a user' {
            $workflow = Join-Path -Path $TestDrive -ChildPath 'events.psd1'
            Set-Content -Path $workflow -Value @'
@{
    Name = 'Events'; LifecycleEvent = 'Joiner'
    Steps = @(
        @{ Name = 'Create'; Type = 'IdLE.Step.CreateIdentity'; With = @{ IdentityKey = 'eventuser'; Attributes = @{ SamAccountName = 'eventuser'; AccountPasswordAsPlainText = 'Secret-1!' } } }
        @{ Name = 'Change'; Type = 'IdLE.Step.EnsureAttributes'; With = @{ IdentityKey = 'eventuser'; Attributes = @{ Department = 'IT'; Manager = 'boss'; OtherAttributes = @{ info = 'Secret-2!' } } } }
    )
}
'@
            # The fake adapter creates every user that is looked up. Here, the user must not exist before the first step.
            $adapter = New-FakeADAdapter
            $null = $adapter.GetUserBySam('boss')
            $adapter | Add-Member -MemberType ScriptMethod -Name GetUserBySam -Force -Value {
                param($SamAccountName)
                $this.Store.Values | Where-Object { $_.sAMAccountName -eq $SamAccountName } | Select-Object -First 1
            }
            $providers = @{
                Identity          = New-IdleADIdentityProvider -Adapter $adapter
                # A session without a credential keeps the fake adapter.
                AuthSessionBroker = New-IdleAuthSession -AuthSessionType 'HostProcess'
            }
            $plan = New-IdlePlan -WorkflowPath $workflow -Request (New-IdleRequest -LifecycleEvent Joiner) -Providers $providers

            $result = Invoke-IdlePlan -Plan $plan

            @($result.Steps | ForEach-Object { $_.Error } | Where-Object { $_ }) | Should -BeNullOrEmpty
            $requested = @($result.Events | Where-Object { $_.Type -eq 'IdLE.Provider.AD.AttributesRequested' })
            $changed = @($result.Events | Where-Object { $_.Type -eq 'IdLE.Provider.AD.AttributeChanged' })
            $requested.Count | Should -Be 1
            @($changed.Data.AttributeName | Sort-Object) | Should -Be @('Department', 'info', 'Manager')
            ($changed.Data | Where-Object { $_.AttributeName -eq 'Department' }).NewValue | Should -Be 'IT'
            ($changed.Data | Where-Object { $_.AttributeName -eq 'Manager' }).NewValue | Should -Be 'CN=boss,OU=Users,DC=domain,DC=local'
            $result.Events | ConvertTo-Json -Depth 10 | Should -Not -Match 'Secret-'
            $providers.Identity.EventSink | Should -BeNullOrEmpty -Because 'the host can use the provider after the run'
        }
    }

    Context 'PruneEntitlementsEnsureKeep step integration with AD provider' {
        BeforeAll {
            # Engine-like step invocation (Invoke-IdleTestStepHandler, New-IdleTestEventSink).
            . (Join-Path -Path $PSScriptRoot -ChildPath '..\_testHelpers.ps1')
        }

        BeforeEach {
            $adapter = New-FakeADAdapter
            $adapter.PrimaryGroupDN = 'CN=Domain Users,CN=Users,DC=domain,DC=local'
            $script:ADProvider = New-IdleADIdentityProvider -Adapter $adapter

            $testUser = $adapter.NewUser('PruneUser', @{ SamAccountName = 'pruneuser' }, $true)
            $script:PruneUserId = $testUser.ObjectGuid.ToString()

            # Seed groups: primary (auto-excluded), a keep group, two to-be-removed groups
            $script:ADProvider.GrantEntitlement($script:PruneUserId, @{ Kind = 'Group'; Id = 'CN=Domain Users,CN=Users,DC=domain,DC=local' }) | Out-Null
            $script:ADProvider.GrantEntitlement($script:PruneUserId, @{ Kind = 'Group'; Id = 'CN=Keep-Group,OU=Groups,DC=domain,DC=local' }) | Out-Null
            $script:ADProvider.GrantEntitlement($script:PruneUserId, @{ Kind = 'Group'; Id = 'CN=Remove-A,OU=Groups,DC=domain,DC=local' }) | Out-Null
            $script:ADProvider.GrantEntitlement($script:PruneUserId, @{ Kind = 'Group'; Id = 'CN=Remove-B,OU=Groups,DC=domain,DC=local' }) | Out-Null

            $script:StepContext = [pscustomobject]@{
                PSTypeName = 'IdLE.ExecutionContext'
                Plan       = $null
                Providers  = @{ AD = $script:ADProvider }
                EventSink  = New-IdleTestEventSink
            }
        }

        It 'removes non-kept groups and retains the explicit Keep group' {
            $step = [pscustomobject]@{
                Name = 'Prune AD groups (EnsureKeep)'
                Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'
                With = @{
                    IdentityKey = $script:PruneUserId
                    Provider    = 'AD'
                    Kind        = 'Group'
                    Keep        = @(
                        @{ Kind = 'Group'; Id = 'CN=Keep-Group,OU=Groups,DC=domain,DC=local' }
                    )
                }
            }

            $result = Invoke-IdleTestStepHandler -Context $script:StepContext -Step $step

            $result.Status  | Should -Be 'Completed'
            $result.Changed | Should -BeTrue

            $remaining = @($script:ADProvider.ListEntitlements($script:PruneUserId))
            @($remaining | Where-Object { $_.Kind -eq 'Group' }).Count | Should -Be 1
            $remaining[0].Id | Should -Be 'CN=Keep-Group,OU=Groups,DC=domain,DC=local'
        }

        It 'grants a Keep group that is not yet present, and removes all others' {
            $step = [pscustomobject]@{
                Name = 'Prune AD groups and ensure new group'
                Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'
                With = @{
                    IdentityKey = $script:PruneUserId
                    Provider    = 'AD'
                    Kind        = 'Group'
                    Keep        = @(
                        @{ Kind = 'Group'; Id = 'CN=New-Leaver-Group,OU=Groups,DC=domain,DC=local' }
                    )
                }
            }

            $result = Invoke-IdleTestStepHandler -Context $script:StepContext -Step $step

            $result.Status  | Should -Be 'Completed'
            $result.Changed | Should -BeTrue

            $remaining = @($script:ADProvider.ListEntitlements($script:PruneUserId))
            @($remaining | Where-Object { $_.Kind -eq 'Group' }).Count | Should -Be 1
            $remaining[0].Id | Should -Be 'CN=New-Leaver-Group,OU=Groups,DC=domain,DC=local'
        }

        It 'fails without changes when pruning a Kind the AD provider does not support' {
            # Regression: the prune silently found nothing to remove and reported success.
            $step = [pscustomobject]@{
                Name = 'Prune AUs on AD'
                Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'
                With = @{
                    IdentityKey = $script:PruneUserId
                    Provider    = 'AD'
                    Kind        = 'AdministrativeUnit'
                    Keep        = @(@{ Id = 'CN=Keep-Group,OU=Groups,DC=domain,DC=local' })
                }
            }

            { Invoke-IdleTestStepHandler -Context $script:StepContext -Step $step } |
                Should -Throw -ExpectedMessage "*Kind 'AdministrativeUnit' is not supported by the AD provider*"

            @($script:ADProvider.ListEntitlements($script:PruneUserId)).Count | Should -Be 3
        }

        It 'does NOT remove the primary group even when no Keep is specified (prune all)' {
            $step = [pscustomobject]@{
                Name = 'Prune AD groups (no keep)'
                Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'
                With = @{
                    IdentityKey = $script:PruneUserId
                    Provider    = 'AD'
                    Kind        = 'Group'
                }
            }

            $result = Invoke-IdleTestStepHandler -Context $script:StepContext -Step $step

            $result.Status  | Should -Be 'Completed'
            $result.Changed | Should -BeTrue
            @($result.Data.Skipped).Count | Should -Be 0

            # All non-primary groups removed; primary group (Domain Users) is never in the remove-set
            $remaining = @($script:ADProvider.ListEntitlements($script:PruneUserId))
            @($remaining | Where-Object { $_.Kind -eq 'Group' }).Count | Should -Be 0
        }

        It 'is idempotent when the identity already holds only the Keep group' {
            # Remove the to-be-pruned groups first so the state is already converged
            $script:ADProvider.RevokeEntitlement($script:PruneUserId, @{ Kind = 'Group'; Id = 'CN=Remove-A,OU=Groups,DC=domain,DC=local' }) | Out-Null
            $script:ADProvider.RevokeEntitlement($script:PruneUserId, @{ Kind = 'Group'; Id = 'CN=Remove-B,OU=Groups,DC=domain,DC=local' }) | Out-Null

            $step = [pscustomobject]@{
                Name = 'Idempotent prune (already converged)'
                Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'
                With = @{
                    IdentityKey = $script:PruneUserId
                    Provider    = 'AD'
                    Kind        = 'Group'
                    Keep        = @(
                        @{ Kind = 'Group'; Id = 'CN=Keep-Group,OU=Groups,DC=domain,DC=local' }
                    )
                }
            }

            $result = Invoke-IdleTestStepHandler -Context $script:StepContext -Step $step

            $result.Status  | Should -Be 'Completed'
            $result.Changed | Should -BeFalse
        }

        # Regression for #470. Get-ADGroup accepts all these forms.
        It 'EnsureEntitlement removes a group by its <Form>' -ForEach @(
            @{ Form = 'sAMAccountName'; Id = 'remove-a' }
            @{ Form = 'GUID'; Id = '22222222-2222-4222-8222-222222222222' }
            @{ Form = 'distinguished name'; Id = 'CN=Remove-A,OU=Groups,DC=domain,DC=local' }
        ) {
            $script:ADProvider.Adapter | Add-Member -MemberType ScriptMethod -Name GetGroupById -Force -Value {
                param([string] $Identity)
                [pscustomobject]@{ DistinguishedName = 'CN=Remove-A,OU=Groups,DC=domain,DC=local' }
            }
            $step = [pscustomobject]@{
                Name = 'Remove group'
                Type = 'IdLE.Step.EnsureEntitlement'
                With = @{ IdentityKey = $script:PruneUserId; Provider = 'AD'; Entitlement = @{ Kind = 'Group'; Id = $Id }; State = 'Absent' }
            }

            (Invoke-IdleTestStepHandler -Context $script:StepContext -Step $step).Changed | Should -BeTrue

            @($script:ADProvider.ListEntitlements($script:PruneUserId)).Id | Should -Not -Contain 'CN=Remove-A,OU=Groups,DC=domain,DC=local'
            @($script:ADProvider.ListEntitlements($script:PruneUserId)).Id | Should -Contain 'CN=Remove-B,OU=Groups,DC=domain,DC=local'
        }

        It 'throws at execution when KeepPattern is supplied (defense-in-depth; plan-time check is primary)' {
            $step = [pscustomobject]@{
                Name = 'Bad EnsureKeep with KeepPattern'
                Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'
                With = @{
                    IdentityKey = $script:PruneUserId
                    Provider    = 'AD'
                    Kind        = 'Group'
                    KeepPattern = @('CN=LEAVER-*')
                }
            }

            { Invoke-IdleTestStepHandler -Context $script:StepContext -Step $step } |
                Should -Throw -ExpectedMessage '*KeepPattern*'
        }
    }
}
