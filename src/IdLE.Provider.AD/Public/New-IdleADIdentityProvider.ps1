function New-IdleADIdentityProvider {
    <#
    .SYNOPSIS
    Creates an Active Directory identity provider for IdLE.

    .DESCRIPTION
    This provider integrates with on-premises Active Directory environments.
    It requires the ActiveDirectory PowerShell module (RSAT) and runs on Windows only.

    The provider supports common identity operations (Create, Read, Disable, Enable, Move, Delete)
    and group entitlement management (List, Grant, Revoke).
    The only supported entitlement Kind is 'Group'; any other Kind is rejected.

    Identity addressing supports:
    - GUID (ObjectGuid) - 36 hex characters with hyphens (D-format) or 32 hex characters (N-format)
    - UPN (UserPrincipalName) - contains @
    - sAMAccountName - default fallback

    Authentication:
    Provider methods accept an optional AuthSession parameter for runtime credential
    selection via the AuthSessionBroker. This enables multi-role scenarios (e.g.,
    Tier0 vs. Admin) without embedding credentials in the provider or workflow.

    An AuthSessionBroker in Providers is required. With the session type 'HostProcess', the provider
    uses integrated authentication (the account of the host process). To select a credential per step, use
    With.AuthSessionName and With.AuthSessionOptions in step definitions.

    .PARAMETER AllowDelete
    Opt-in flag to enable the IdLE.Identity.Delete capability.
    When $true, the provider advertises the Delete capability and allows identity deletion.
    Default is $false for safety.

    .PARAMETER PasswordGenerationFallbackMinLength
    Fallback minimum password length when domain policy cannot be read. Default is 24.

    .PARAMETER PasswordGenerationRequireUpper
    Fallback requirement for uppercase characters in generated passwords. Default is $true.

    .PARAMETER PasswordGenerationRequireLower
    Fallback requirement for lowercase characters in generated passwords. Default is $true.

    .PARAMETER PasswordGenerationRequireDigit
    Fallback requirement for digit characters in generated passwords. Default is $true.

    .PARAMETER PasswordGenerationRequireSpecial
    Fallback requirement for special characters in generated passwords. Default is $true.

    .PARAMETER PasswordGenerationSpecialCharSet
    Set of special characters to use in generated passwords. Default is '!@#$%&*+-_=?'.

    .PARAMETER Adapter
    Internal parameter for dependency injection during testing. Allows unit tests to inject
    a fake AD adapter without requiring a real Active Directory environment.

    .EXAMPLE
    # Use integrated authentication: the account of the host process
    $authSessionBroker = New-IdleAuthSession -AuthSessionType 'HostProcess'
    $plan = New-IdlePlan -WorkflowPath './workflow.psd1' -Request $request -Providers @{
        Identity = New-IdleADIdentityProvider
        AuthSessionBroker = $authSessionBroker
    }

    .EXAMPLE
    # Custom password generation fallback configuration
    $provider = New-IdleADIdentityProvider -PasswordGenerationFallbackMinLength 32 -PasswordGenerationSpecialCharSet '!@#$%^&*()'

    .EXAMPLE
    # Multi-role scenario with New-IdleAuthSession (recommended)
    $tier0Credential = Get-Credential -Message "Enter Tier0 admin credentials"
    $adminCredential = Get-Credential -Message "Enter regular admin credentials"
    $authSessionBroker = New-IdleAuthSession -SessionMap @{
        @{ Role = 'Tier0' } = $tier0Credential
        @{ Role = 'Admin' } = $adminCredential
    } -DefaultAuthSession $adminCredential -AuthSessionType 'Credential'
    $provider = New-IdleADIdentityProvider
    $plan = New-IdlePlan -WorkflowPath './workflow.psd1' -Request $request -Providers @{
        Identity = $provider
        AuthSessionBroker = $authSessionBroker
    }
    # Workflow steps can specify different auth contexts:
    # With.AuthSessionName = 'ActiveDirectory'
    # With.AuthSessionOptions = @{ Role = 'Tier0' }

    .EXAMPLE
    # Custom broker for advanced scenarios (vault integration, MFA)
    $authSessionBroker = [pscustomobject]@{}
    $authSessionBroker | Add-Member -MemberType ScriptMethod -Name AcquireAuthSession -Value {
        param($Name, $Options)
        if ($Options.Role -eq 'Tier0') {
            return Get-SecretFromVault -Name 'AD-Tier0'
        }
        return Get-SecretFromVault -Name 'AD-Admin'
    }
    $provider = New-IdleADIdentityProvider
    $plan = New-IdlePlan -WorkflowPath './workflow.psd1' -Request $request -Providers @{
        Identity = $provider
        AuthSessionBroker = $authSessionBroker
    }
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', 'PasswordGenerationSpecialCharSet', Justification = 'This parameter specifies allowed special characters for password generation, not a password value.')]
    [CmdletBinding()]
    param(
        [Parameter()]
        [switch] $AllowDelete,

        [Parameter()]
        [int] $PasswordGenerationFallbackMinLength = 24,

        [Parameter()]
        [bool] $PasswordGenerationRequireUpper = $true,

        [Parameter()]
        [bool] $PasswordGenerationRequireLower = $true,

        [Parameter()]
        [bool] $PasswordGenerationRequireDigit = $true,

        [Parameter()]
        [bool] $PasswordGenerationRequireSpecial = $true,

        [Parameter()]
        [string] $PasswordGenerationSpecialCharSet = '!@#$%&*+-_=?',

        [Parameter()]
        [AllowNull()]
        [object] $Adapter
    )

    # Check prerequisites and emit warnings if required components are missing
    $prereqs = Test-IdleADPrerequisites
    if (-not $prereqs.IsHealthy) {
        foreach ($missing in $prereqs.MissingRequired) {
            Write-Warning "AD provider prerequisite check: Required component '$missing' is not available."
        }
        foreach ($note in $prereqs.Notes) {
            Write-Warning "AD provider prerequisite check: $note"
        }
    }

    if ($null -eq $Adapter) {
        $Adapter = New-IdleADAdapter -PasswordGenerationFallbackMinLength $PasswordGenerationFallbackMinLength `
            -PasswordGenerationRequireUpper $PasswordGenerationRequireUpper `
            -PasswordGenerationRequireLower $PasswordGenerationRequireLower `
            -PasswordGenerationRequireDigit $PasswordGenerationRequireDigit `
            -PasswordGenerationRequireSpecial $PasswordGenerationRequireSpecial `
            -PasswordGenerationSpecialCharSet $PasswordGenerationSpecialCharSet
    }

    $convertToEntitlement = {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object] $Value
        )

        return ConvertTo-IdleADEntitlement -Value $Value
    }

    $testEntitlementEquals = {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object] $A,

            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object] $B
        )

        $aEnt = $this.ConvertToEntitlement($A)
        $bEnt = $this.ConvertToEntitlement($B)

        if ($aEnt.Kind -ne $bEnt.Kind) {
            return $false
        }

        return [string]::Equals($aEnt.Id, $bEnt.Id, [System.StringComparison]::OrdinalIgnoreCase)
    }

    $resolveIdentity = {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $adapter = $this.GetEffectiveAdapter($AuthSession)

        # Try GUID format first (most deterministic)
        $guid = [System.Guid]::Empty
        if ([System.Guid]::TryParse($IdentityKey, [ref]$guid)) {
            $user = $adapter.GetUserByGuid($guid.ToString())
            if ($null -ne $user) {
                return $user
            }
            throw "Identity with GUID '$IdentityKey' not found."
        }

        # Try UPN format (contains @)
        if ($IdentityKey -match '@') {
            $user = $adapter.GetUserByUpn($IdentityKey)
            if ($null -ne $user) {
                return $user
            }
            throw "Identity with UPN '$IdentityKey' not found."
        }

        # Fallback to sAMAccountName
        $user = $adapter.GetUserBySam($IdentityKey)
        if ($null -ne $user) {
            return $user
        }
        throw "Identity with sAMAccountName '$IdentityKey' not found."
    }

    $resolveGroup = {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $GroupId,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $adapter = $this.GetEffectiveAdapter($AuthSession)

        # Try as GUID first (most deterministic)
        $guid = [System.Guid]::Empty
        if ([System.Guid]::TryParse($GroupId, [ref]$guid)) {
            $group = $adapter.GetGroupById($guid.ToString())
            if ($null -ne $group) { return $group.DistinguishedName }
            throw "Group with GUID '$GroupId' not found."
        }

        # Looks like a DN (contains = and ,) — use direct lookup
        if ($GroupId -match '=' -and $GroupId -match ',') {
            $group = $adapter.GetGroupById($GroupId)
            if ($null -ne $group) { return $group.DistinguishedName }
            throw "Group with DN '$GroupId' not found."
        }

        # Fallback: treat as sAMAccountName (Get-ADGroup -Identity accepts sAMAccountName)
        $group = $adapter.GetGroupById($GroupId)
        if ($null -ne $group) { return $group.DistinguishedName }
        throw "Group with sAMAccountName '$GroupId' not found."
    }

    $provider = [pscustomobject]@{
        PSTypeName  = 'IdLE.Provider.ADIdentityProvider'
        Name        = 'ADIdentityProvider'
        Adapter     = $Adapter
        AllowDelete = [bool]$AllowDelete
        # The engine sets this property for each run. Without it, the provider writes no events.
        EventSink   = $null
        PasswordGenerationFallbackMinLength = $PasswordGenerationFallbackMinLength
        PasswordGenerationRequireUpper = $PasswordGenerationRequireUpper
        PasswordGenerationRequireLower = $PasswordGenerationRequireLower
        PasswordGenerationRequireDigit = $PasswordGenerationRequireDigit
        PasswordGenerationRequireSpecial = $PasswordGenerationRequireSpecial
        PasswordGenerationSpecialCharSet = $PasswordGenerationSpecialCharSet
    }

    # Helper method to extract credential from AuthSession and create effective adapter
    $getEffectiveAdapter = {
        param(
            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        # The default adapter uses the account of the host process. The engine never passes $null: the broker
        # selects this account with the session type 'HostProcess'. $null is only for direct calls of the provider.
        # Only validate prerequisites for the default adapter if it's the real one (not injected for tests)
        # Check TypeNames collection (PSTypeName in hashtable adds to TypeNames, not as a property)
        if ($null -eq $AuthSession -or $AuthSession.PSObject.TypeNames -contains 'IdLE.HostProcessAuthSession') {
            $isRealAdapter = ($this.Adapter.PSObject.TypeNames -contains 'IdLE.ADAdapter')

            if ($isRealAdapter) {
                $prereqCheck = Test-IdleADPrerequisites
                if (-not $prereqCheck.IsHealthy) {
                    $missingList = $prereqCheck.MissingRequired -join ', '
                    $errorMsg = "AD provider operation cannot proceed. Required prerequisite(s) missing: $missingList"
                    if ($prereqCheck.Notes.Count -gt 0) {
                        $errorMsg += "`n" + ($prereqCheck.Notes -join "`n")
                    }
                    throw $errorMsg
                }
            }
            return $this.Adapter
        }

        $credential = $null
        if ($AuthSession -is [PSCredential]) {
            $credential = $AuthSession
        }
        elseif ($AuthSession.PSObject.Properties.Name -contains 'Credential') {
            $credential = $AuthSession.Credential
        }

        # Do not use the account of the host process if the session has another form.
        if ($credential -isnot [PSCredential]) {
            throw "AuthSession format not recognized. Expected: PSCredential, object with a Credential property, or the session type 'HostProcess'."
        }

        # Creating new adapter with credential - validate prerequisites
        $prereqCheck = Test-IdleADPrerequisites
        if (-not $prereqCheck.IsHealthy) {
            $missingList = $prereqCheck.MissingRequired -join ', '
            $errorMsg = "AD provider operation cannot proceed. Required prerequisite(s) missing: $missingList"
            if ($prereqCheck.Notes.Count -gt 0) {
                $errorMsg += "`n" + ($prereqCheck.Notes -join "`n")
            }
            throw $errorMsg
        }
        return New-IdleADAdapter -Credential $credential `
            -PasswordGenerationFallbackMinLength $this.PasswordGenerationFallbackMinLength `
            -PasswordGenerationRequireUpper $this.PasswordGenerationRequireUpper `
            -PasswordGenerationRequireLower $this.PasswordGenerationRequireLower `
            -PasswordGenerationRequireDigit $this.PasswordGenerationRequireDigit `
            -PasswordGenerationRequireSpecial $this.PasswordGenerationRequireSpecial `
            -PasswordGenerationSpecialCharSet $this.PasswordGenerationSpecialCharSet
    }

    $provider | Add-Member -MemberType ScriptMethod -Name GetEffectiveAdapter -Value $getEffectiveAdapter -Force
    $provider | Add-Member -MemberType ScriptMethod -Name ConvertToEntitlement -Value $convertToEntitlement -Force
    $provider | Add-Member -MemberType ScriptMethod -Name TestEntitlementEquals -Value $testEntitlementEquals -Force
    $provider | Add-Member -MemberType ScriptMethod -Name ResolveIdentity -Value $resolveIdentity -Force
    $provider | Add-Member -MemberType ScriptMethod -Name ResolveGroup -Value $resolveGroup -Force

    $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value {
        $caps = @(
            'IdLE.Identity.Read'
            'IdLE.Identity.List'
            'IdLE.Identity.Create'
            'IdLE.Identity.Attribute.Ensure'
            'IdLE.Identity.Move'
            'IdLE.Identity.Disable'
            'IdLE.Identity.Enable'
            'IdLE.Entitlement.List'
            'IdLE.Entitlement.Grant'
            'IdLE.Entitlement.Revoke'
            'IdLE.Entitlement.Prune'
        )

        if ($this.AllowDelete) {
            $caps += 'IdLE.Identity.Delete'
        }

        return $caps
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name GetIdentity -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        # Validate adapter is available
        $this.GetEffectiveAdapter($AuthSession) | Out-Null

        $user = $this.ResolveIdentity($IdentityKey, $AuthSession)

        $attributes = @{}
        if ($null -ne $user.GivenName) { $attributes['GivenName'] = $user.GivenName }
        if ($null -ne $user.Surname) { $attributes['Surname'] = $user.Surname }
        if ($null -ne $user.DisplayName) { $attributes['DisplayName'] = $user.DisplayName }
        if ($null -ne $user.Description) { $attributes['Description'] = $user.Description }
        if ($null -ne $user.Department) { $attributes['Department'] = $user.Department }
        if ($null -ne $user.Title) { $attributes['Title'] = $user.Title }
        if ($null -ne $user.EmailAddress) { $attributes['EmailAddress'] = $user.EmailAddress }
        if ($null -ne $user.UserPrincipalName) { $attributes['UserPrincipalName'] = $user.UserPrincipalName }
        if ($null -ne $user.sAMAccountName) { $attributes['sAMAccountName'] = $user.sAMAccountName }
        if ($null -ne $user.DistinguishedName) { $attributes['DistinguishedName'] = $user.DistinguishedName }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.Identity'
            IdentityKey = $IdentityKey
            Enabled     = [bool]$user.Enabled
            Attributes  = $attributes
        }
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name ListIdentities -Value {
        param(
            [Parameter()]
            [hashtable] $Filter,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $adapter = $this.GetEffectiveAdapter($AuthSession)

        $users = $adapter.ListUsers($Filter)
        $identityKeys = @()
        foreach ($user in $users) {
            $identityKeys += $user.ObjectGuid.ToString()
        }
        return $identityKeys
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name CreateIdentity -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [hashtable] $Attributes,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        # Validate attributes against contract (strict mode - will throw on unsupported attributes)
        $validationResult = Test-IdleADAttributeContract -Attributes $Attributes -Operation 'CreateIdentity'

        $adapter = $this.GetEffectiveAdapter($AuthSession)

        try {
            $existing = $this.ResolveIdentity($IdentityKey, $AuthSession)
            if ($null -ne $existing) {
                return [pscustomobject]@{
                    PSTypeName  = 'IdLE.ProviderResult'
                    Operation   = 'CreateIdentity'
                    IdentityKey = $IdentityKey
                    Changed     = $false
                }
            }
        }
        catch {
            # After any other error, it is not known whether the identity exists.
            if (-not (Test-IdleADNotFoundError -Exception $_.Exception)) {
                throw
            }
            Write-Verbose "Identity '$IdentityKey' does not exist, proceeding with creation"
        }

        $enabled = $true
        if ($Attributes.ContainsKey('Enabled')) {
            $enabled = [bool]$Attributes['Enabled']
        }

        # Extract AllowPlainTextPasswordOutput before passing to adapter
        $allowPlainTextOutput = $false
        if ($Attributes.ContainsKey('AllowPlainTextPasswordOutput')) {
            $allowPlainTextOutput = [bool]$Attributes['AllowPlainTextPasswordOutput']
        }

        $user = $adapter.NewUser($IdentityKey, $Attributes, $enabled)

        # Emit observability event
        if ($null -ne $this.EventSink) {
            $eventData = @{
                IdentityKey = $IdentityKey
                Requested   = $validationResult.Requested
            }
            $null = $this.EventSink.WriteEvent('IdLE.Provider.AD.AttributesRequested', 'Attributes requested during identity creation', 'CreateIdentity', $eventData)
        }

        # Build result with optional password generation info
        $result = [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'CreateIdentity'
            IdentityKey = $IdentityKey
            Changed     = $true
        }

        # Handle password generation output (if password was generated)
        # Objects of the ActiveDirectory module return a property for every name, so check that the adapter added this one.
        $passwordInfoProperty = $user.PSObject.Properties['_GeneratedPasswordInfo']
        if ($null -ne $passwordInfoProperty -and $passwordInfoProperty.MemberType -eq 'NoteProperty') {
            $passwordInfo = $passwordInfoProperty.Value
            
            # Always include ProtectedString for reveal path (DPAPI-scoped)
            $result | Add-Member -MemberType NoteProperty -Name 'GeneratedAccountPasswordProtected' -Value $passwordInfo.ProtectedString
            
            if ($allowPlainTextOutput) {
                # Include plaintext password only when explicitly requested
                $result | Add-Member -MemberType NoteProperty -Name 'GeneratedAccountPasswordPlainText' -Value $passwordInfo.PlainText
                Write-Verbose "AD Provider: Plaintext password output enabled (AllowPlainTextPasswordOutput=true)"
            }
            
            # Add metadata about password generation
            $result | Add-Member -MemberType NoteProperty -Name 'PasswordGenerated' -Value $true
            $result | Add-Member -MemberType NoteProperty -Name 'PasswordGenerationPolicyUsed' -Value $passwordInfo.UsedPolicy
            
            Write-Verbose "AD Provider: Password was generated using $($passwordInfo.UsedPolicy) policy"
        }

        return $result
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name DeleteIdentity -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        if (-not $this.AllowDelete) {
            throw "Delete capability is not enabled. Set AllowDelete = `$true when creating the provider."
        }

        $adapter = $this.GetEffectiveAdapter($AuthSession)

        try {
            $user = $this.ResolveIdentity($IdentityKey, $AuthSession)
            $adapter.DeleteUser($user.DistinguishedName)
            return [pscustomobject]@{
                PSTypeName  = 'IdLE.ProviderResult'
                Operation   = 'DeleteIdentity'
                IdentityKey = $IdentityKey
                Changed     = $true
            }
        }
        catch {
            # Idempotent delete: an identity that does not exist is not an error
            if (Test-IdleADNotFoundError -Exception $_.Exception) {
                return [pscustomobject]@{
                    PSTypeName  = 'IdLE.ProviderResult'
                    Operation   = 'DeleteIdentity'
                    IdentityKey = $IdentityKey
                    Changed     = $false
                }
            }
            throw
        }
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name EnsureAttribute -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $Name,

            [Parameter()]
            [AllowNull()]
            [object] $Value,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        # Validate attribute against contract (strict mode - will throw on unsupported attributes)
        $null = Test-IdleADAttributeContract -Operation 'EnsureAttributes' -AttributeName $Name

        $adapter = $this.GetEffectiveAdapter($AuthSession)

        $user = $this.ResolveIdentity($IdentityKey, $AuthSession)

        $currentValue = $null
        if ($user.PSObject.Properties.Name -contains $Name) {
            $currentValue = $user.$Name
        }

        $changed = $false

        # Handle OtherAttributes container: apply each sub-attribute individually
        if ($Name -eq 'OtherAttributes') {
            if ($null -ne $Value -and $Value -isnot [hashtable]) {
                throw "AD Provider: 'OtherAttributes' must be a hashtable. Received type: $($Value.GetType().FullName)"
            }
            if ($null -ne $Value -and $Value -is [hashtable]) {
                foreach ($ldapAttr in $Value.Keys) {
                    $ldapValue = $Value[$ldapAttr]
                    $currentLdapValue = $null
                    if ($user.PSObject.Properties.Name -contains $ldapAttr) {
                        $currentLdapValue = $user.$ldapAttr
                    }
                    $attrChanged = if ($null -eq $currentLdapValue -and $null -eq $ldapValue) {
                        $false
                    } elseif ($null -eq $currentLdapValue -or $null -eq $ldapValue) {
                        $true
                    } else {
                        $currentLdapValue -ne $ldapValue
                    }
                    if ($attrChanged) {
                        $adapter.SetUser($user.DistinguishedName, $ldapAttr, $ldapValue, $currentLdapValue)
                        $changed = $true

                        # A custom attribute can contain a secret, and only its name is known. So write no values.
                        if ($null -ne $this.EventSink) {
                            $null = $this.EventSink.WriteEvent('IdLE.Provider.AD.AttributeChanged', "Attribute '$ldapAttr' changed", 'EnsureAttribute', @{
                                    IdentityKey   = $IdentityKey
                                    AttributeName = $ldapAttr
                                })
                        }
                    }
                }
            }
        }
        else {
            # The directory stores the DN of the manager, so resolve the value before the comparison.
            $valueToSet = $Value
            if ($Name -eq 'Manager' -and $null -ne $Value) {
                $valueToSet = $adapter.ResolveManagerDN($Value)
            }

            # Use reference equality check that treats $null correctly
            $needsChange = if ($null -eq $currentValue -and $null -eq $valueToSet) {
                $false
            } elseif ($null -eq $currentValue -or $null -eq $valueToSet) {
                $true
            } else {
                $currentValue -ne $valueToSet
            }

            if ($needsChange) {
                $adapter.SetUser($user.DistinguishedName, $Name, $valueToSet, $currentValue)
                $changed = $true

                # Emit observability event
                if ($null -ne $this.EventSink) {
                    $eventData = @{
                        IdentityKey  = $IdentityKey
                        AttributeName = $Name
                        OldValue     = $currentValue
                        NewValue     = $valueToSet
                    }
                    $null = $this.EventSink.WriteEvent('IdLE.Provider.AD.AttributeChanged', "Attribute '$Name' changed", 'EnsureAttribute', $eventData)
                }
            }
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'EnsureAttribute'
            IdentityKey = $IdentityKey
            Changed     = $changed
            Name        = $Name
            Value       = $Value
        }
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name MoveIdentity -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $TargetContainer,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $adapter = $this.GetEffectiveAdapter($AuthSession)

        $user = $this.ResolveIdentity($IdentityKey, $AuthSession)

        # A name can contain escaped characters, for example CN=Power\, Max. The first comma without a backslash ends it.
        $currentOu = $user.DistinguishedName -replace '^CN=(?:\\.|[^,\\])+,', ''

        $changed = $false
        if ($currentOu -ne $TargetContainer) {
            $adapter.MoveObject($user.DistinguishedName, $TargetContainer)
            $changed = $true
        }

        return [pscustomobject]@{
            PSTypeName       = 'IdLE.ProviderResult'
            Operation        = 'MoveIdentity'
            IdentityKey      = $IdentityKey
            Changed          = $changed
            TargetContainer  = $TargetContainer
        }
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name DisableIdentity -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $adapter = $this.GetEffectiveAdapter($AuthSession)

        $user = $this.ResolveIdentity($IdentityKey, $AuthSession)

        $changed = $false
        if ($user.Enabled -ne $false) {
            $adapter.DisableUser($user.DistinguishedName)
            $changed = $true
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'DisableIdentity'
            IdentityKey = $IdentityKey
            Changed     = $changed
        }
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name EnableIdentity -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $adapter = $this.GetEffectiveAdapter($AuthSession)

        $user = $this.ResolveIdentity($IdentityKey, $AuthSession)

        $changed = $false
        if ($user.Enabled -ne $true) {
            $adapter.EnableUser($user.DistinguishedName)
            $changed = $true
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'EnableIdentity'
            IdentityKey = $IdentityKey
            Changed     = $changed
        }
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name ListEntitlements -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession,

            [Parameter()]
            [AllowNull()]
            [string] $Kind = $null
        )

        # Groups are the only Kind; validating here makes a prune with an unsupported Kind fail
        # instead of silently finding nothing to remove.
        if (-not [string]::IsNullOrEmpty($Kind)) {
            $null = Get-IdleADEntitlementKind -Kind $Kind
        }

        $adapter = $this.GetEffectiveAdapter($AuthSession)

        $user = $this.ResolveIdentity($IdentityKey, $AuthSession)

        $groups = $adapter.GetUserGroups($user.DistinguishedName)

        # Exclude the user's primary group — AD does not allow removing it via
        # group membership revocation; filtering here avoids spurious Skipped events.
        $primaryGroupDN = $adapter.GetPrimaryGroupDN($user.DistinguishedName)

        $result = @()
        foreach ($group in $groups) {
            if ($null -ne $primaryGroupDN -and $group.DistinguishedName -eq $primaryGroupDN) {
                continue
            }
            $result += [pscustomobject]@{
                PSTypeName = 'IdLE.Entitlement'
                Kind       = 'Group'
                Id         = $group.DistinguishedName
            }
        }

        return $result
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name GrantEntitlement -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object] $Entitlement,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $adapter = $this.GetEffectiveAdapter($AuthSession)

        $normalized = $this.ConvertToEntitlement($Entitlement)

        $user = $this.ResolveIdentity($IdentityKey, $AuthSession)
        $groupDn = $this.ResolveGroup($normalized.Id, $AuthSession)

        $changed = [bool]$adapter.AddGroupMember($groupDn, $user.DistinguishedName)

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'GrantEntitlement'
            IdentityKey = $IdentityKey
            Changed     = $changed
            Entitlement = $normalized
        }
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name RevokeEntitlement -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object] $Entitlement,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $adapter = $this.GetEffectiveAdapter($AuthSession)

        $normalized = $this.ConvertToEntitlement($Entitlement)

        $user = $this.ResolveIdentity($IdentityKey, $AuthSession)
        $groupDn = $this.ResolveGroup($normalized.Id, $AuthSession)

        $changed = [bool]$adapter.RemoveGroupMember($groupDn, $user.DistinguishedName)

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'RevokeEntitlement'
            IdentityKey = $IdentityKey
            Changed     = $changed
            Entitlement = $normalized
        }
    } -Force

    $provider | Add-Member -MemberType ScriptMethod -Name ResolveEntitlement -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object] $Entitlement,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        # ConvertToEntitlement rejects every Kind except 'Group'.
        $converted = $this.ConvertToEntitlement($Entitlement)
        return [pscustomobject]@{
            PSTypeName = 'IdLE.Entitlement'
            Kind       = $converted.Kind
            Id         = $this.ResolveGroup($converted.Id, $AuthSession)
        }
    } -Force

    return $provider
}
