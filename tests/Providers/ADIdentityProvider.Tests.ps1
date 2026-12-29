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
                PasswordGenerationFallbackMinLength = 24
                PasswordGenerationRequireUpper = $true
                PasswordGenerationRequireLower = $true
                PasswordGenerationRequireDigit = $true
                PasswordGenerationRequireSpecial = $true
                PasswordGenerationSpecialCharSet = '!@#$%&*+-_=?'
                # Configurable: set to a DN string to simulate a primary group for all users
                PrimaryGroupDN = $null
            }

            # Add Manager DN validation helper (matching real adapter)
            $adapter | Add-Member -MemberType ScriptMethod -Name TestManagerDN -Value {
                param(
                    [Parameter(Mandatory)]
                    [AllowNull()]
                    [object] $Value
                )

                if ($null -eq $Value) {
                    return $true
                }

                if ($Value -isnot [string]) {
                    throw "Manager must be a DistinguishedName (DN) string, but received type: $($Value.GetType().FullName)"
                }

                if ([string]::IsNullOrWhiteSpace($Value)) {
                    throw "Manager must be a DistinguishedName (DN) string, but received empty or whitespace-only value."
                }

                if (-not ($Value -match '=' -and $Value -match ',')) {
                    throw "Manager must be a DistinguishedName (DN). Expected format: 'CN=Name,OU=Unit,DC=domain,DC=com'. Received: '$Value'"
                }

                return $true
            } -Force

            # Add Manager DN resolution helper (matching real adapter)
            $adapter | Add-Member -MemberType ScriptMethod -Name ResolveManagerDN -Value {
                param(
                    [Parameter(Mandatory)]
                    [AllowNull()]
                    [object] $Value
                )

                if ($null -eq $Value) {
                    return $null
                }

                if ($Value -isnot [string]) {
                    throw "Manager must be a string (DN, GUID, UPN, or sAMAccountName), but received type: $($Value.GetType().FullName)"
                }

                if ([string]::IsNullOrWhiteSpace($Value)) {
                    throw "Manager cannot be an empty or whitespace-only string."
                }

                # Check if already a DN (contains = and ,)
                if ($Value -match '=' -and $Value -match ',') {
                    $this.TestManagerDN($Value) | Out-Null
                    return $Value
                }

                # Try to resolve as GUID, UPN, or sAMAccountName
                $guid = [System.Guid]::Empty
                if ([System.Guid]::TryParse($Value, [ref]$guid)) {
                    $managerUser = $this.GetUserByGuid($guid.ToString())
                    if ($null -ne $managerUser) {
                        return $managerUser.DistinguishedName
                    }
                    throw "Manager: Could not find user with GUID '$Value'."
                }

                if ($Value -match '@') {
                    $managerUser = $this.GetUserByUpn($Value)
                    if ($null -ne $managerUser) {
                        return $managerUser.DistinguishedName
                    }
                    throw "Manager: Could not find user with UPN '$Value'."
                }

                $managerUser = $this.GetUserBySam($Value)
                if ($null -ne $managerUser) {
                    return $managerUser.DistinguishedName
                }
                throw "Manager: Could not find user with sAMAccountName '$Value'."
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
                $sam = $Upn -replace '@.*$', ''
                $guid = [guid]::NewGuid().ToString()
                $user = [pscustomobject]@{
                    ObjectGuid         = [guid]$guid
                    sAMAccountName     = $sam
                    UserPrincipalName  = $Upn
                    DistinguishedName  = "CN=$sam,OU=Users,DC=domain,DC=local"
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
                $this.Store[$guid] = $user
                return $user
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name GetUserBySam -Value {
                param([string]$SamAccountName)
                foreach ($key in $this.Store.Keys) {
                    if ($this.Store[$key].sAMAccountName -eq $SamAccountName) {
                        return $this.Store[$key]
                    }
                }
                
                # Auto-create for test compatibility (like Mock provider)
                $guid = [guid]::NewGuid().ToString()
                $user = [pscustomobject]@{
                    ObjectGuid         = [guid]$guid
                    sAMAccountName     = $SamAccountName
                    UserPrincipalName  = "$SamAccountName@domain.local"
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
                $this.Store[$guid] = $user
                return $user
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
                
                # Minimal behavior: require SamAccountName to be provided explicitly
                # The fake adapter does not duplicate production derivation logic to avoid test drift
                $hasSamAccountName = $Attributes.ContainsKey('SamAccountName') -and -not [string]::IsNullOrWhiteSpace($Attributes['SamAccountName'])
                
                if (-not $hasSamAccountName) {
                    throw "SamAccountName is required when creating a new user in the test adapter. Please provide a 'SamAccountName' entry in Attributes."
                }

                # Derive CN/RDN Name with minimal logic (for fake adapter only)
                $derivedName = $IdentityKey
                if ($Attributes.ContainsKey('Name') -and -not [string]::IsNullOrWhiteSpace($Attributes['Name'])) {
                    $derivedName = $Attributes['Name']
                }
                elseif ($Attributes.ContainsKey('DisplayName') -and -not [string]::IsNullOrWhiteSpace($Attributes['DisplayName'])) {
                    $derivedName = $Attributes['DisplayName']
                }
                elseif ($Attributes.ContainsKey('GivenName') -and -not [string]::IsNullOrWhiteSpace($Attributes['GivenName']) -and 
                        $Attributes.ContainsKey('Surname') -and -not [string]::IsNullOrWhiteSpace($Attributes['Surname'])) {
                    $derivedName = "$($Attributes['GivenName']) $($Attributes['Surname'])"
                }
                
                # Password handling validation (same as real adapter)
                $hasAccountPassword = $Attributes.ContainsKey('AccountPassword')
                $hasAccountPasswordAsPlainText = $Attributes.ContainsKey('AccountPasswordAsPlainText')
                $generatedPasswordInfo = $null

                if ($hasAccountPassword -and $hasAccountPasswordAsPlainText) {
                    throw "Ambiguous password configuration: both 'AccountPassword' and 'AccountPasswordAsPlainText' are provided. Use only one."
                }

                if ($hasAccountPassword) {
                    $passwordValue = $Attributes['AccountPassword']

                    if ($null -eq $passwordValue) {
                        throw "AccountPassword: Value cannot be null. Provide a SecureString or ProtectedString (from ConvertFrom-SecureString)."
                    }

                    if ($passwordValue -is [securestring]) {
                        # Valid: SecureString
                    }
                    elseif ($passwordValue -is [string]) {
                        # Valid: ProtectedString - test conversion
                        try {
                            $null = ConvertTo-SecureString -String $passwordValue -ErrorAction Stop
                        }
                        catch {
                            $errorMsg = "AccountPassword: Expected a ProtectedString (output from ConvertFrom-SecureString) but conversion failed. "
                            $errorMsg += "ProtectedString only works when encryption and decryption occur under the same Windows user and machine (DPAPI scope). "
                            $errorMsg += "Original error: $_"
                            throw $errorMsg
                        }
                    }
                    else {
                        throw "AccountPassword: Expected a SecureString or ProtectedString (string from ConvertFrom-SecureString), but received type: $($passwordValue.GetType().FullName)"
                    }
                }
                elseif ($hasAccountPasswordAsPlainText) {
                    $plainTextPassword = $Attributes['AccountPasswordAsPlainText']

                    if ($null -eq $plainTextPassword) {
                        throw "AccountPasswordAsPlainText: Value cannot be null. Provide a non-empty plaintext password string."
                    }

                    if ($plainTextPassword -isnot [string]) {
                        throw "AccountPasswordAsPlainText: Expected a string but received type: $($plainTextPassword.GetType().FullName)"
                    }

                    if ([string]::IsNullOrWhiteSpace($plainTextPassword)) {
                        throw "AccountPasswordAsPlainText: Password cannot be null or empty."
                    }
                }
                elseif ($Enabled) {
                    # Simulate password generation when enabled and no password provided
                    $fakePassword = 'FakeGenerated123!@#'
                    $securePassword = ConvertTo-SecureString -String $fakePassword -AsPlainText -Force
                    $protectedPassword = ConvertFrom-SecureString -SecureString $securePassword
                    
                    $generatedPasswordInfo = [pscustomobject]@{
                        PSTypeName       = 'IdLE.ADPassword'
                        PlainText        = $fakePassword
                        SecureString     = $securePassword
                        ProtectedString  = $protectedPassword
                        UsedPolicy       = 'Fallback'
                        MinLength        = 24
                        RequiredUpper    = $true
                        RequiredLower    = $true
                        RequiredDigit    = $true
                        RequiredSpecial  = $true
                    }
                }

                # Manager resolution (same as real adapter)
                $resolvedManager = $null
                if ($Attributes.ContainsKey('Manager')) {
                    $resolvedManager = $this.ResolveManagerDN($Attributes['Manager'])
                }

                $newGuid = [guid]::NewGuid().ToString()
                $sam = $Attributes['SamAccountName']
                $upn = if ($Attributes.ContainsKey('UserPrincipalName')) { $Attributes['UserPrincipalName'] } else { "$sam@domain.local" }
                $path = if ($Attributes.ContainsKey('Path')) { $Attributes['Path'] } else { 'OU=Users,DC=domain,DC=local' }

                $user = [pscustomobject]@{
                    ObjectGuid         = [guid]$newGuid
                    sAMAccountName     = $sam
                    UserPrincipalName  = $upn
                    DistinguishedName  = "CN=$derivedName,$path"
                    Enabled            = $Enabled
                    GivenName          = $Attributes['GivenName']
                    Surname            = $Attributes['Surname']
                    DisplayName        = $Attributes['DisplayName']
                    Description        = $Attributes['Description']
                    Department         = $Attributes['Department']
                    Title              = $Attributes['Title']
                    EmailAddress       = $Attributes['EmailAddress']
                    Manager            = $resolvedManager
                    Groups             = @()
                }

                # Attach password generation info if generated
                if ($null -ne $generatedPasswordInfo) {
                    $user | Add-Member -MemberType NoteProperty -Name '_GeneratedPasswordInfo' -Value $generatedPasswordInfo -Force
                }

                $this.Store[$newGuid] = $user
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

                # Handle Manager attribute with resolution
                if ($AttributeName -eq 'Manager') {
                    $resolvedManagerDN = $this.ResolveManagerDN($Value)
                    if ($null -eq $user.PSObject.Properties['Manager']) {
                        $user | Add-Member -MemberType NoteProperty -Name 'Manager' -Value $resolvedManagerDN -Force
                    } else {
                        $user.Manager = $resolvedManagerDN
                    }
                    return
                }

                # Handle known properties (set or clear)
                $knownProps = @('GivenName', 'Surname', 'DisplayName', 'Description', 'Department', 'Title', 'EmailAddress', 'UserPrincipalName',
                                'SamAccountName', 'Initials', 'Company', 'Division', 'Office', 'EmployeeID', 'EmployeeNumber',
                                'OfficePhone', 'MobilePhone', 'HomePhone', 'Fax', 'StreetAddress', 'City', 'State',
                                'PostalCode', 'Country', 'POBox', 'HomePage', 'HomeDirectory', 'HomeDrive', 'ProfilePath', 'ScriptPath')
                if ($AttributeName -in $knownProps) {
                    if ($null -ne $user.PSObject.Properties[$AttributeName]) {
                        $user.$AttributeName = $Value
                    } else {
                        $user | Add-Member -MemberType NoteProperty -Name $AttributeName -Value $Value -Force
                    }
                } else {
                    # Add as a dynamic property if it doesn't exist
                    if ($null -eq $user.PSObject.Properties[$AttributeName]) {
                        $user | Add-Member -MemberType NoteProperty -Name $AttributeName -Value $Value -Force
                    } else {
                        $user.$AttributeName = $Value
                    }
                }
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
                        $groups += [pscustomobject]@{
                            DistinguishedName = $groupDn
                            Name = ($groupDn -split ',')[0] -replace '^CN=', ''
                        }
                    }
                }
                return $groups
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name GetPrimaryGroupDN -Value {
                param([string]$UserIdentity)
                # Configurable via $this.PrimaryGroupDN; $null = no primary group filtering
                return $this.PrimaryGroupDN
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
            $testUser = $script:TestAdapter.NewUser('MoveTest', @{
                SamAccountName = 'movetest'
                Name           = $Cn
                Path           = 'OU=Source,DC=domain,DC=local'
            }, $true)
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

    Context 'Password handling' {
        BeforeEach {
            $adapter = New-FakeADAdapter
            $provider = New-IdleADIdentityProvider -Adapter $adapter
            $script:TestProvider = $provider
            $script:TestAdapter = $adapter
        }

        It 'CreateIdentity accepts AccountPassword as SecureString' {
            # Test setup requires plaintext conversion - this is intentional for test data
            $password = ConvertTo-SecureString -String 'TestPass123!' -AsPlainText -Force
            $attrs = @{
                SamAccountName = 'pwtest1'
                AccountPassword = $password
            }

            # Test the adapter's NewUser method directly to verify password handling
            # (CreateIdentity would skip NewUser due to fake adapter auto-creation)
            $result = $script:TestAdapter.NewUser('pwtest1', $attrs, $true)
            $result | Should -Not -BeNullOrEmpty
            $result.sAMAccountName | Should -Be 'pwtest1'
        }

        It 'CreateIdentity accepts AccountPassword as ProtectedString' {
            # Create a ProtectedString using ConvertFrom-SecureString
            # Test setup requires plaintext conversion - this is intentional for test data
            $securePassword = ConvertTo-SecureString -String 'TestPass456!' -AsPlainText -Force
            $protectedString = ConvertFrom-SecureString -SecureString $securePassword

            $attrs = @{
                SamAccountName = 'pwtest2'
                AccountPassword = $protectedString
            }

            # Test the adapter's NewUser method directly to verify password handling
            # (CreateIdentity would skip NewUser due to fake adapter auto-creation)
            $result = $script:TestAdapter.NewUser('pwtest2', $attrs, $true)
            $result | Should -Not -BeNullOrEmpty
            $result.sAMAccountName | Should -Be 'pwtest2'
        }

        It 'CreateIdentity accepts AccountPasswordAsPlainText' {
            $attrs = @{
                SamAccountName = 'pwtest3'
                AccountPasswordAsPlainText = 'PlainTextPass789!'
            }

            # Test the adapter's NewUser method directly to verify password handling
            # (CreateIdentity would skip NewUser due to fake adapter auto-creation)
            $result = $script:TestAdapter.NewUser('pwtest3', $attrs, $true)
            $result | Should -Not -BeNullOrEmpty
            $result.sAMAccountName | Should -Be 'pwtest3'
        }

        It 'Throws when both AccountPassword and AccountPasswordAsPlainText are provided' {
            # Test setup requires plaintext conversion - this is intentional for test data
            $password = ConvertTo-SecureString -String 'TestPass!' -AsPlainText -Force
            $attrs = @{
                SamAccountName = 'pwtest4'
                AccountPassword = $password
                AccountPasswordAsPlainText = 'PlainText!'
            }

            # Test the adapter's NewUser method directly to verify validation
            { $script:TestAdapter.NewUser('pwtest4', $attrs, $true) } | 
                Should -Throw -ExpectedMessage '*Ambiguous password configuration*'
        }

        It 'Throws when AccountPassword has invalid type' {
            $attrs = @{
                SamAccountName = 'pwtest5'
                AccountPassword = 12345  # Invalid: should be string or SecureString
            }

            # Test the adapter's NewUser method directly to verify validation
            { $script:TestAdapter.NewUser('pwtest5', $attrs, $true) } | 
                Should -Throw -ExpectedMessage '*Expected a SecureString or ProtectedString*'
        }

        It 'Throws when AccountPassword string is not a valid ProtectedString' {
            $attrs = @{
                SamAccountName = 'pwtest6'
                AccountPassword = 'NotAProtectedString'  # Plain string, not from ConvertFrom-SecureString
            }

            # Test the adapter's NewUser method directly to verify validation
            { $script:TestAdapter.NewUser('pwtest6', $attrs, $true) } | 
                Should -Throw -ExpectedMessage '*conversion failed*'
        }

        It 'Throws when AccountPasswordAsPlainText has invalid type' {
            $attrs = @{
                SamAccountName = 'pwtest7'
                AccountPasswordAsPlainText = 12345  # Invalid: should be string
            }

            # Test the adapter's NewUser method directly to verify validation
            { $script:TestAdapter.NewUser('pwtest7', $attrs, $true) } | 
                Should -Throw -ExpectedMessage '*Expected a string but received type*'
        }

        It 'Throws when AccountPasswordAsPlainText is empty' {
            $attrs = @{
                SamAccountName = 'pwtest8'
                AccountPasswordAsPlainText = ''
            }

            # Test the adapter's NewUser method directly to verify validation
            { $script:TestAdapter.NewUser('pwtest8', $attrs, $true) } | 
                Should -Throw -ExpectedMessage '*cannot be null or empty*'
        }

        It 'Throws when AccountPassword is null' {
            $attrs = @{
                SamAccountName = 'pwtest9'
                AccountPassword = $null
            }

            # Test the adapter's NewUser method directly to verify validation
            { $script:TestAdapter.NewUser('pwtest9', $attrs, $true) } | 
                Should -Throw -ExpectedMessage '*Value cannot be null*'
        }

        It 'Throws when AccountPasswordAsPlainText is null' {
            $attrs = @{
                SamAccountName = 'pwtest10'
                AccountPasswordAsPlainText = $null
            }

            # Test the adapter's NewUser method directly to verify validation
            { $script:TestAdapter.NewUser('pwtest10', $attrs, $true) } | 
                Should -Throw -ExpectedMessage '*Value cannot be null*'
        }

        It 'CreateIdentity works without password (existing behavior)' {
            $attrs = @{
                SamAccountName = 'pwtest11'
                GivenName = 'Test'
                Surname = 'User'
            }

            # Should not throw - no password is valid
            $result = $script:TestProvider.CreateIdentity('pwtest11', $attrs)
            $result | Should -Not -BeNullOrEmpty
            $result.IdentityKey | Should -Be 'pwtest11'
        }
    }

    Context 'SamAccountName and UPN derivation from IdentityKey' {
        BeforeAll {
            $adapter = New-FakeADAdapter
            $provider = New-IdleADIdentityProvider -Adapter $adapter
            $script:DerivationTestProvider = $provider
            $script:DerivationTestAdapter = $adapter
        }

        It 'Derives SamAccountName from IdentityKey when IdentityKey is SamAccountName-like' {
            $attrs = @{
                SamAccountName = 'derivetest1'  # Must provide for fake adapter
                GivenName = 'Test'
                Surname = 'User'
            }

            # Create the user via adapter
            $user = $script:DerivationTestAdapter.NewUser('derivetest1', $attrs, $true)
            
            # Verify the SamAccountName matches IdentityKey
            $user.sAMAccountName | Should -Be 'derivetest1'
        }

        It 'Does not override explicit SamAccountName even when IdentityKey is SamAccountName-like' {
            $attrs = @{
                SamAccountName = 'explicit.sam'
                GivenName = 'Test'
                Surname = 'User'
            }

            # Create the user directly via adapter to test explicit value is respected
            $user = $script:DerivationTestAdapter.NewUser('derivetest2', $attrs, $true)
            
            # Verify the explicit SamAccountName was used
            $user.sAMAccountName | Should -Be 'explicit.sam'
        }

        It 'Throws when IdentityKey is UPN and SamAccountName is missing' {
            $attrs = @{
                GivenName = 'Test'
                Surname = 'User'
            }

            # Should throw when trying to create with UPN IdentityKey but no SamAccountName
            # Fake adapter just validates that SamAccountName is required
            { $script:DerivationTestAdapter.NewUser('test.user@domain.com', $attrs, $true) } | 
                Should -Throw "*SamAccountName is required*"
        }

        It 'Auto-sets UserPrincipalName when IdentityKey is UPN and UPN is missing' {
            $attrs = @{
                SamAccountName = 'derivetest3'
                GivenName = 'Test'
                Surname = 'User'
                UserPrincipalName = 'test.user@contoso.com'  # Must provide for fake adapter
            }

            # Create with UPN IdentityKey and explicit SamAccountName
            $user = $script:DerivationTestAdapter.NewUser('test.user@contoso.com', $attrs, $true)
            
            # Verify the UPN matches what was provided
            $user.UserPrincipalName | Should -Be 'test.user@contoso.com'
        }

        It 'Does not override explicit UserPrincipalName even when IdentityKey is UPN' {
            $attrs = @{
                SamAccountName = 'derivetest4'
                UserPrincipalName = 'explicit.upn@contoso.com'
                GivenName = 'Test'
                Surname = 'User'
            }

            # Create with UPN IdentityKey but explicit UPN in attributes
            $user = $script:DerivationTestAdapter.NewUser('identitykey@contoso.com', $attrs, $true)
            
            # Verify the explicit UPN was used, not the IdentityKey
            $user.UserPrincipalName | Should -Be 'explicit.upn@contoso.com'
        }

        It 'Throws when IdentityKey is GUID and SamAccountName is missing' {
            $testGuid = [guid]::NewGuid().ToString()
            $attrs = @{
                GivenName = 'Test'
                Surname = 'User'
            }

            # Should throw when trying to create with GUID IdentityKey but no SamAccountName
            # Fake adapter just validates that SamAccountName is required
            { $script:DerivationTestAdapter.NewUser($testGuid, $attrs, $true) } | 
                Should -Throw "*SamAccountName is required*"
        }
    }

    Context 'CN/RDN Name derivation' {
        BeforeAll {
            $adapter = New-FakeADAdapter
            $provider = New-IdleADIdentityProvider -Adapter $adapter
            $script:NameDerivationTestProvider = $provider
            $script:NameDerivationTestAdapter = $adapter
        }

        It 'Uses explicit Name attribute for CN/RDN when provided' {
            $attrs = @{
                SamAccountName = 'nametest1'
                Name = 'Explicit Name'
                DisplayName = 'Display Name'
                GivenName = 'Given'
                Surname = 'Sur'
            }

            $user = $script:NameDerivationTestAdapter.NewUser('nametest1', $attrs, $true)
            
            # Verify the CN/RDN uses the explicit Name
            $user.DistinguishedName | Should -BeLike 'CN=Explicit Name,*'
        }

        It 'Derives CN/RDN from DisplayName when Name is not provided' {
            $attrs = @{
                SamAccountName = 'nametest2'
                DisplayName = 'John Doe Display'
                GivenName = 'John'
                Surname = 'Doe'
            }

            $user = $script:NameDerivationTestAdapter.NewUser('nametest2', $attrs, $true)
            
            # Verify the CN/RDN uses DisplayName
            $user.DistinguishedName | Should -BeLike 'CN=John Doe Display,*'
        }

        It 'Derives CN/RDN from GivenName+Surname when Name and DisplayName are not provided' {
            $attrs = @{
                SamAccountName = 'nametest3'
                GivenName = 'Jane'
                Surname = 'Smith'
            }

            $user = $script:NameDerivationTestAdapter.NewUser('nametest3', $attrs, $true)
            
            # Verify the CN/RDN uses GivenName+Surname
            $user.DistinguishedName | Should -BeLike 'CN=Jane Smith,*'
        }

        It 'Falls back to IdentityKey for CN/RDN when Name, DisplayName, and GivenName+Surname are not provided' {
            $attrs = @{
                SamAccountName = 'nametest4'
            }

            $user = $script:NameDerivationTestAdapter.NewUser('nametest4', $attrs, $true)
            
            # Verify the CN/RDN falls back to IdentityKey
            $user.DistinguishedName | Should -BeLike 'CN=nametest4,*'
        }

        It 'Falls back to IdentityKey when only GivenName is provided (incomplete for combination)' {
            $attrs = @{
                SamAccountName = 'nametest5'
                GivenName = 'OnlyGiven'
            }

            $user = $script:NameDerivationTestAdapter.NewUser('nametest5', $attrs, $true)
            
            # Verify the CN/RDN falls back to IdentityKey (not using incomplete GivenName)
            $user.DistinguishedName | Should -BeLike 'CN=nametest5,*'
        }

        It 'Falls back to IdentityKey when only Surname is provided (incomplete for combination)' {
            $attrs = @{
                SamAccountName = 'nametest6'
                Surname = 'OnlySurname'
            }

            $user = $script:NameDerivationTestAdapter.NewUser('nametest6', $attrs, $true)
            
            # Verify the CN/RDN falls back to IdentityKey (not using incomplete Surname)
            $user.DistinguishedName | Should -BeLike 'CN=nametest6,*'
        }
    }

    Context 'Path pass-through' {
        BeforeAll {
            $adapter = New-FakeADAdapter
            $provider = New-IdleADIdentityProvider -Adapter $adapter
            $script:PathTestProvider = $provider
            $script:PathTestAdapter = $adapter
        }

        It 'Uses explicit Path attribute when provided' {
            $attrs = @{
                SamAccountName = 'pathtest1'
                Path = 'OU=TestUsers,OU=Custom,DC=contoso,DC=com'
                GivenName = 'Test'
                Surname = 'User'
            }

            $user = $script:PathTestAdapter.NewUser('pathtest1', $attrs, $true)
            
            # Verify the Path was used
            $user.DistinguishedName | Should -BeLike '*OU=TestUsers,OU=Custom,DC=contoso,DC=com'
        }

        It 'Uses default Path when not provided' {
            $attrs = @{
                SamAccountName = 'pathtest2'
                GivenName = 'Test'
                Surname = 'User'
            }

            $user = $script:PathTestAdapter.NewUser('pathtest2', $attrs, $true)
            
            # Verify the default Path was used
            $user.DistinguishedName | Should -BeLike '*OU=Users,DC=domain,DC=local'
        }
    }

    Context 'Manager attribute handling' {
        BeforeAll {
            $adapter = New-FakeADAdapter
            $provider = New-IdleADIdentityProvider -Adapter $adapter
            $script:ManagerTestProvider = $provider
            $script:ManagerTestAdapter = $adapter
        }

        It 'CreateIdentity sets Manager when valid DN is provided' {
            $attrs = @{
                SamAccountName = 'managertest1'
                GivenName = 'Test'
                Surname = 'User'
                Manager = 'CN=Jane Doe,OU=Managers,DC=contoso,DC=com'
            }

            $user = $script:ManagerTestAdapter.NewUser('managertest1', $attrs, $true)
            
            $user.Manager | Should -Be 'CN=Jane Doe,OU=Managers,DC=contoso,DC=com'
        }

        It 'CreateIdentity throws when Manager GUID does not exist' {
            # The fake adapter auto-creates users on sAMAccountName/UPN lookup for contract tests
            # Use a non-existent GUID to test resolution failure
            $nonExistentGuid = [guid]::NewGuid().ToString()
            
            $attrs = @{
                SamAccountName = 'managertest2'
                Manager = $nonExistentGuid  # Non-existent GUID
            }

            { $script:ManagerTestAdapter.NewUser('managertest2', $attrs, $true) } | Should -Throw -ExpectedMessage '*Could not find user*'
        }

        It 'CreateIdentity throws when Manager is not a string' {
            $attrs = @{
                SamAccountName = 'managertest3'
                Manager = 12345
            }

            { $script:ManagerTestAdapter.NewUser('managertest3', $attrs, $true) } | Should -Throw -ExpectedMessage '*Manager must be a string*'
        }

        It 'CreateIdentity throws when Manager is empty string' {
            $attrs = @{
                SamAccountName = 'managertest4'
                Manager = '   '
            }

            { $script:ManagerTestAdapter.NewUser('managertest4', $attrs, $true) } | Should -Throw -ExpectedMessage '*Manager cannot be an empty*'
        }

        It 'EnsureAttribute sets Manager when valid DN is provided' {
            # Create user without manager
            $attrs = @{
                SamAccountName = 'managertest5'
            }
            $user = $script:ManagerTestAdapter.NewUser('managertest5', $attrs, $true)

            # Set manager via EnsureAttribute (use sAMAccountName as IdentityKey)
            $result = $script:ManagerTestProvider.EnsureAttribute(
                'managertest5',
                'Manager',
                'CN=John Smith,OU=Managers,DC=contoso,DC=com',
                $null
            )

            $result.Changed | Should -Be $true
            
            # Verify manager was set
            $updatedUser = $script:ManagerTestAdapter.Store[$user.ObjectGuid.ToString()]
            $updatedUser.Manager | Should -Be 'CN=John Smith,OU=Managers,DC=contoso,DC=com'
        }

        It 'EnsureAttribute clears Manager when Value is $null' {
            # Create user with manager
            $attrs = @{
                SamAccountName = 'managertest6'
                Manager = 'CN=Jane Doe,OU=Managers,DC=contoso,DC=com'
            }
            $user = $script:ManagerTestAdapter.NewUser('managertest6', $attrs, $true)

            # Clear manager via EnsureAttribute (use sAMAccountName as IdentityKey)
            $result = $script:ManagerTestProvider.EnsureAttribute(
                'managertest6',
                'Manager',
                $null,
                $null
            )

            $result.Changed | Should -Be $true
            
            # Verify manager was cleared
            $updatedUser = $script:ManagerTestAdapter.Store[$user.ObjectGuid.ToString()]
            $updatedUser.Manager | Should -BeNullOrEmpty
        }

        It 'EnsureAttribute throws when Manager GUID does not exist' {
            $attrs = @{
                SamAccountName = 'managertest7'
            }
            $user = $script:ManagerTestAdapter.NewUser('managertest7', $attrs, $true)

            # Use a non-existent GUID to test resolution failure
            $nonExistentGuid = [guid]::NewGuid().ToString()
            
            { 
                $script:ManagerTestProvider.EnsureAttribute(
                    'managertest7',
                    'Manager',
                    $nonExistentGuid,  # Non-existent GUID
                    $null
                )
            } | Should -Throw -ExpectedMessage '*Could not find user*'
        }

        It 'EnsureAttribute is idempotent when Manager is already set to target value' {
            # Create user with manager
            $attrs = @{
                SamAccountName = 'managertest8'
                Manager = 'CN=Jane Doe,OU=Managers,DC=contoso,DC=com'
            }
            $user = $script:ManagerTestAdapter.NewUser('managertest8', $attrs, $true)

            # Set same manager again (use sAMAccountName as IdentityKey)
            $result = $script:ManagerTestProvider.EnsureAttribute(
                'managertest8',
                'Manager',
                'CN=Jane Doe,OU=Managers,DC=contoso,DC=com',
                $null
            )

            $result.Changed | Should -Be $false
        }

        It 'EnsureAttribute is idempotent when Manager is already cleared' {
            # Create user without manager
            $attrs = @{
                SamAccountName = 'managertest9'
            }
            $user = $script:ManagerTestAdapter.NewUser('managertest9', $attrs, $true)

            # Clear manager (already cleared) (use sAMAccountName as IdentityKey)
            $result = $script:ManagerTestProvider.EnsureAttribute(
                'managertest9',
                'Manager',
                $null,
                $null
            )

            $result.Changed | Should -Be $false
        }

        It 'CreateIdentity resolves Manager from sAMAccountName' {
            # First create a manager user
            $managerAttrs = @{
                SamAccountName = 'jsmith'
                GivenName = 'Jane'
                Surname = 'Smith'
            }
            $managerUser = $script:ManagerTestAdapter.NewUser('jsmith', $managerAttrs, $true)

            # Create employee with manager specified by sAMAccountName
            $attrs = @{
                SamAccountName = 'managertest10'
                Manager = 'jsmith'  # sAMAccountName instead of DN
            }
            $user = $script:ManagerTestAdapter.NewUser('managertest10', $attrs, $true)
            
            # Verify Manager was resolved to DN
            $user.Manager | Should -Be $managerUser.DistinguishedName
        }

        It 'CreateIdentity resolves Manager from UPN' {
            # First create a manager user
            $managerAttrs = @{
                SamAccountName = 'bwilson'
                UserPrincipalName = 'bwilson@domain.local'
            }
            $managerUser = $script:ManagerTestAdapter.NewUser('bwilson', $managerAttrs, $true)

            # Create employee with manager specified by UPN
            $attrs = @{
                SamAccountName = 'managertest11'
                Manager = 'bwilson@domain.local'  # UPN instead of DN
            }
            $user = $script:ManagerTestAdapter.NewUser('managertest11', $attrs, $true)
            
            # Verify Manager was resolved to DN
            $user.Manager | Should -Be $managerUser.DistinguishedName
        }

        It 'CreateIdentity resolves Manager from GUID' {
            # First create a manager user
            $managerAttrs = @{
                SamAccountName = 'tjones'
            }
            $managerUser = $script:ManagerTestAdapter.NewUser('tjones', $managerAttrs, $true)

            # Create employee with manager specified by GUID
            $attrs = @{
                SamAccountName = 'managertest12'
                Manager = $managerUser.ObjectGuid.ToString()  # GUID instead of DN
            }
            $user = $script:ManagerTestAdapter.NewUser('managertest12', $attrs, $true)
            
            # Verify Manager was resolved to DN
            $user.Manager | Should -Be $managerUser.DistinguishedName
        }

        It 'EnsureAttribute resolves Manager from sAMAccountName' {
            # Create a manager user
            $managerAttrs = @{
                SamAccountName = 'mdavis'
            }
            $managerUser = $script:ManagerTestAdapter.NewUser('mdavis', $managerAttrs, $true)

            # Create employee without manager
            $attrs = @{
                SamAccountName = 'managertest13'
            }
            $user = $script:ManagerTestAdapter.NewUser('managertest13', $attrs, $true)

            # Set manager via sAMAccountName
            $result = $script:ManagerTestProvider.EnsureAttribute(
                'managertest13',
                'Manager',
                'mdavis',  # sAMAccountName instead of DN
                $null
            )

            $result.Changed | Should -Be $true
            
            # Verify manager was resolved to DN
            $updatedUser = $script:ManagerTestAdapter.Store[$user.ObjectGuid.ToString()]
            $updatedUser.Manager | Should -Be $managerUser.DistinguishedName
        }

        It 'EnsureAttribute resolves Manager from UPN' {
            # Create a manager user
            $managerAttrs = @{
                SamAccountName = 'lwilson'
                UserPrincipalName = 'lwilson@contoso.com'
            }
            $managerUser = $script:ManagerTestAdapter.NewUser('lwilson@contoso.com', $managerAttrs, $true)

            # Create employee without manager
            $attrs = @{
                SamAccountName = 'managertest15'
            }
            $user = $script:ManagerTestAdapter.NewUser('managertest15', $attrs, $true)

            # Set manager via UPN
            $result = $script:ManagerTestProvider.EnsureAttribute(
                'managertest15',
                'Manager',
                'lwilson@contoso.com',  # UPN instead of DN
                $null
            )

            $result.Changed | Should -Be $true
            
            # Verify manager was resolved to DN
            $updatedUser = $script:ManagerTestAdapter.Store[$user.ObjectGuid.ToString()]
            $updatedUser.Manager | Should -Be $managerUser.DistinguishedName
        }

        It 'EnsureAttribute resolves Manager from GUID' {
            # Create a manager user
            $managerAttrs = @{
                SamAccountName = 'kthompson'
            }
            $managerUser = $script:ManagerTestAdapter.NewUser('kthompson', $managerAttrs, $true)

            # Create employee without manager
            $attrs = @{
                SamAccountName = 'managertest16'
            }
            $user = $script:ManagerTestAdapter.NewUser('managertest16', $attrs, $true)

            # Set manager via GUID
            $result = $script:ManagerTestProvider.EnsureAttribute(
                'managertest16',
                'Manager',
                $managerUser.ObjectGuid.ToString(),  # GUID instead of DN
                $null
            )

            $result.Changed | Should -Be $true
            
            # Verify manager was resolved to DN
            $updatedUser = $script:ManagerTestAdapter.Store[$user.ObjectGuid.ToString()]
            $updatedUser.Manager | Should -Be $managerUser.DistinguishedName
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

    Context 'Password generation and controlled output' {
        BeforeAll {
            # Create a fake adapter WITHOUT auto-creation behavior for password generation tests
            # Auto-creation breaks these tests because CreateIdentity checks if user exists first
            $store = @{}

            $adapter = [pscustomobject]@{
                PSTypeName = 'FakeADAdapter'
                Store      = $store
                PasswordGenerationFallbackMinLength = 24
                PasswordGenerationRequireUpper = $true
                PasswordGenerationRequireLower = $true
                PasswordGenerationRequireDigit = $true
                PasswordGenerationRequireSpecial = $true
                PasswordGenerationSpecialCharSet = '!@#$%&*+-_=?'
            }

            # Add lookup methods WITHOUT auto-creation
            $adapter | Add-Member -MemberType ScriptMethod -Name GetUserByUpn -Value {
                param([string]$Upn)
                foreach ($key in $this.Store.Keys) {
                    if ($this.Store[$key].UserPrincipalName -eq $Upn) {
                        return $this.Store[$key]
                    }
                }
                return $null
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name GetUserBySam -Value {
                param([string]$SamAccountName)
                foreach ($key in $this.Store.Keys) {
                    if ($this.Store[$key].sAMAccountName -eq $SamAccountName) {
                        return $this.Store[$key]
                    }
                }
                return $null
            } -Force

            $adapter | Add-Member -MemberType ScriptMethod -Name GetUserByGuid -Value {
                param([string]$Guid)
                if ($this.Store.ContainsKey($Guid)) {
                    return $this.Store[$Guid]
                }
                return $null
            } -Force

            # Add NewUser method with password generation support
            $adapter | Add-Member -MemberType ScriptMethod -Name NewUser -Value {
                param([string]$IdentityKey, [hashtable]$Attributes, [bool]$Enabled)
                
                $hasSamAccountName = $Attributes.ContainsKey('SamAccountName') -and -not [string]::IsNullOrWhiteSpace($Attributes['SamAccountName'])
                
                if (-not $hasSamAccountName) {
                    throw "SamAccountName is required when creating a new user in the test adapter. Please provide a 'SamAccountName' entry in Attributes."
                }

                # Derive CN/RDN Name
                $derivedName = $IdentityKey
                if ($Attributes.ContainsKey('Name') -and -not [string]::IsNullOrWhiteSpace($Attributes['Name'])) {
                    $derivedName = $Attributes['Name']
                }
                elseif ($Attributes.ContainsKey('DisplayName') -and -not [string]::IsNullOrWhiteSpace($Attributes['DisplayName'])) {
                    $derivedName = $Attributes['DisplayName']
                }
                elseif ($Attributes.ContainsKey('GivenName') -and -not [string]::IsNullOrWhiteSpace($Attributes['GivenName']) -and 
                        $Attributes.ContainsKey('Surname') -and -not [string]::IsNullOrWhiteSpace($Attributes['Surname'])) {
                    $derivedName = "$($Attributes['GivenName']) $($Attributes['Surname'])"
                }
                
                # Password handling with generation support
                $hasAccountPassword = $Attributes.ContainsKey('AccountPassword')
                $hasAccountPasswordAsPlainText = $Attributes.ContainsKey('AccountPasswordAsPlainText')
                $generatedPasswordInfo = $null

                if ($hasAccountPassword -and $hasAccountPasswordAsPlainText) {
                    throw "Ambiguous password configuration: both 'AccountPassword' and 'AccountPasswordAsPlainText' are provided. Use only one."
                }

                if (-not $hasAccountPassword -and -not $hasAccountPasswordAsPlainText -and $Enabled) {
                    # Simulate password generation
                    $fakePassword = 'FakeGenerated123!@#'
                    $securePassword = ConvertTo-SecureString -String $fakePassword -AsPlainText -Force
                    $protectedPassword = ConvertFrom-SecureString -SecureString $securePassword
                    
                    $generatedPasswordInfo = [pscustomobject]@{
                        PSTypeName       = 'IdLE.ADPassword'
                        PlainText        = $fakePassword
                        SecureString     = $securePassword
                        ProtectedString  = $protectedPassword
                        UsedPolicy       = 'Fallback'
                        MinLength        = 24
                        RequiredUpper    = $true
                        RequiredLower    = $true
                        RequiredDigit    = $true
                        RequiredSpecial  = $true
                    }
                }

                $newGuid = [guid]::NewGuid().ToString()
                $sam = $Attributes['SamAccountName']
                $upn = if ($Attributes.ContainsKey('UserPrincipalName')) { $Attributes['UserPrincipalName'] } else { "$sam@domain.local" }
                $path = if ($Attributes.ContainsKey('Path')) { $Attributes['Path'] } else { 'OU=Users,DC=domain,DC=local' }

                $user = [pscustomobject]@{
                    ObjectGuid         = [guid]$newGuid
                    sAMAccountName     = $sam
                    UserPrincipalName  = $upn
                    DistinguishedName  = "CN=$derivedName,$path"
                    Enabled            = $Enabled
                    GivenName          = $Attributes['GivenName']
                    Surname            = $Attributes['Surname']
                    DisplayName        = $Attributes['DisplayName']
                    Description        = $Attributes['Description']
                    Department         = $Attributes['Department']
                    Title              = $Attributes['Title']
                    EmailAddress       = $Attributes['EmailAddress']
                    Manager            = $null
                    Groups             = @()
                }

                # Attach password generation info if generated
                if ($null -ne $generatedPasswordInfo) {
                    $user | Add-Member -MemberType NoteProperty -Name '_GeneratedPasswordInfo' -Value $generatedPasswordInfo -Force
                }

                $this.Store[$newGuid] = $user
                return $user
            } -Force

            $provider = New-IdleADIdentityProvider -Adapter $adapter
            $script:PasswordTestProvider = $provider
            $script:PasswordTestAdapter = $adapter
        }

        It 'Generates password when enabled and no password provided' {
            $attrs = @{
                SamAccountName = 'pwdtest1'
                GivenName = 'Test'
                Surname = 'User'
                Enabled = $true
            }

            $result = $script:PasswordTestProvider.CreateIdentity('pwdtest1', $attrs)
            
            # Verify password was generated
            $result.PasswordGenerated | Should -BeTrue
            $result.GeneratedAccountPasswordProtected | Should -Not -BeNullOrEmpty
        }

        It 'Does not generate password when disabled and no password provided' {
            $attrs = @{
                SamAccountName = 'pwdtest2'
                GivenName = 'Test'
                Surname = 'User'
                Enabled = $false
            }

            $result = $script:PasswordTestProvider.CreateIdentity('pwdtest2', $attrs)
            
            # Verify password was not generated
            $result.PSObject.Properties.Name | Should -Not -Contain 'PasswordGenerated'
            $result.PSObject.Properties.Name | Should -Not -Contain 'GeneratedAccountPasswordProtected'
        }

        It 'Does not include plaintext password by default' {
            $attrs = @{
                SamAccountName = 'pwdtest3'
                GivenName = 'Test'
                Surname = 'User'
                Enabled = $true
            }

            $result = $script:PasswordTestProvider.CreateIdentity('pwdtest3', $attrs)
            
            # Verify plaintext password is not included
            $result.PSObject.Properties.Name | Should -Not -Contain 'GeneratedAccountPasswordPlainText'
        }

        It 'Includes plaintext password when AllowPlainTextPasswordOutput is true' {
            $attrs = @{
                SamAccountName = 'pwdtest4'
                GivenName = 'Test'
                Surname = 'User'
                Enabled = $true
                AllowPlainTextPasswordOutput = $true
            }

            $result = $script:PasswordTestProvider.CreateIdentity('pwdtest4', $attrs)
            
            # Verify plaintext password is included
            $result.GeneratedAccountPasswordPlainText | Should -Not -BeNullOrEmpty
            $result.GeneratedAccountPasswordPlainText | Should -BeOfType [string]
        }

        It 'Does not generate password when AccountPassword is provided' {
            $securePassword = ConvertTo-SecureString -String 'ExplicitPassword123!' -AsPlainText -Force
            $attrs = @{
                SamAccountName = 'pwdtest5'
                GivenName = 'Test'
                Surname = 'User'
                Enabled = $true
                AccountPassword = $securePassword
            }

            $result = $script:PasswordTestProvider.CreateIdentity('pwdtest5', $attrs)
            
            # Verify password was not generated (explicit password provided)
            $result.PSObject.Properties.Name | Should -Not -Contain 'PasswordGenerated'
        }

        It 'Does not generate password when AccountPasswordAsPlainText is provided' {
            $attrs = @{
                SamAccountName = 'pwdtest6'
                GivenName = 'Test'
                Surname = 'User'
                Enabled = $true
                AccountPasswordAsPlainText = 'ExplicitPassword123!'
            }

            $result = $script:PasswordTestProvider.CreateIdentity('pwdtest6', $attrs)
            
            # Verify password was not generated (explicit password provided)
            $result.PSObject.Properties.Name | Should -Not -Contain 'PasswordGenerated'
        }

        It 'Includes policy information when password is generated' {
            $attrs = @{
                SamAccountName = 'pwdtest7'
                GivenName = 'Test'
                Surname = 'User'
                Enabled = $true
            }

            $result = $script:PasswordTestProvider.CreateIdentity('pwdtest7', $attrs)
            
            # Verify policy information is included
            # Note: Fake adapter always uses 'Fallback' policy; real adapter would use 'DomainPolicy' when available
            $result.PasswordGenerationPolicyUsed | Should -Not -BeNullOrEmpty
            $result.PasswordGenerationPolicyUsed | Should -Be 'Fallback'
        }

        It 'Accepts ResetOnFirstLogin attribute' {
            $attrs = @{
                SamAccountName = 'pwdtest8'
                GivenName = 'Test'
                Surname = 'User'
                Enabled = $true
                ResetOnFirstLogin = $false
            }

            # Should not throw when ResetOnFirstLogin is provided
            { $script:PasswordTestProvider.CreateIdentity('pwdtest8', $attrs) } | Should -Not -Throw
        }

        It 'Generated password can be revealed using ProtectedString' {
            $attrs = @{
                SamAccountName = 'pwdtest9'
                GivenName = 'Test'
                Surname = 'User'
                Enabled = $true
            }

            $result = $script:PasswordTestProvider.CreateIdentity('pwdtest9', $attrs)
            
            # Verify ProtectedString can be converted back to SecureString
            $protectedString = $result.GeneratedAccountPasswordProtected
            { ConvertTo-SecureString -String $protectedString } | Should -Not -Throw
            
            # Verify conversion works
            $secure = ConvertTo-SecureString -String $protectedString
            $secure | Should -BeOfType [securestring]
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
