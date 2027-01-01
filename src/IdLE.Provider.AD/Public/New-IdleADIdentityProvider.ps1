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

    $prerequisites = Test-IdleADPrerequisites
    foreach ($missing in $prerequisites.MissingRequired) {
        Write-Warning "AD provider prerequisite check: Required component '$missing' is not available."
    }
    foreach ($note in $prerequisites.Notes) {
        Write-Warning "AD provider prerequisite check: $note"
    }

    if ($null -eq $Adapter) {
        $Adapter = New-IdleADAdapter
    }

    $provider = [pscustomobject]@{
        PSTypeName      = 'IdLE.Provider.ADIdentityProvider'
        Name            = 'ADIdentityProvider'
        Adapter         = $Adapter
        AllowDelete     = [bool]$AllowDelete
        # The engine sets this property for each run. Without it, the provider writes no events.
        EventSink       = $null
        # Parameters of New-IdleADPassword
        PasswordOptions = @{
            FallbackMinLength      = $PasswordGenerationFallbackMinLength
            FallbackRequireUpper   = $PasswordGenerationRequireUpper
            FallbackRequireLower   = $PasswordGenerationRequireLower
            FallbackRequireDigit   = $PasswordGenerationRequireDigit
            FallbackRequireSpecial = $PasswordGenerationRequireSpecial
            FallbackSpecialCharSet = $PasswordGenerationSpecialCharSet
        }
    }

    # Every method calls Adapter.Connect once and uses the returned adapter for all commands. No method calls another one.

    $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value {
        $capabilities = @(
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
            $capabilities += 'IdLE.Identity.Delete'
        }
        return $capabilities
    }

    $provider | Add-Member -MemberType ScriptMethod -Name GetIdentity -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $user = Get-IdleADUser -Adapter $this.Adapter.Connect($AuthSession) -IdentityKey $IdentityKey

        $attributes = @{}
        foreach ($name in 'GivenName', 'Surname', 'DisplayName', 'Description', 'Department', 'Title', 'EmailAddress', 'UserPrincipalName', 'sAMAccountName', 'DistinguishedName') {
            if ($null -ne $user.$name) { $attributes[$name] = $user.$name }
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.Identity'
            IdentityKey = $IdentityKey
            Enabled     = [bool]$user.Enabled
            Attributes  = $attributes
        }
    }

    $provider | Add-Member -MemberType ScriptMethod -Name ListIdentities -Value {
        param(
            [Parameter()]
            [hashtable] $Filter,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $adFilter = '*'
        if ($null -ne $Filter -and -not [string]::IsNullOrWhiteSpace($Filter['Search'])) {
            $search = ConvertTo-IdleADFilterValue -Value $Filter['Search']
            $adFilter = "sAMAccountName -like '$search*' -or UserPrincipalName -like '$search*'"
        }

        $users = $this.Adapter.Connect($AuthSession).Invoke('Get-ADUser', @{ Filter = $adFilter })
        return @(foreach ($user in $users) { $user.ObjectGuid.ToString() })
    }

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

        Assert-IdleADAttribute -Operation 'CreateIdentity' -Attributes $Attributes

        $result = [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'CreateIdentity'
            IdentityKey = $IdentityKey
            Changed     = $false
        }

        $directory = $this.Adapter.Connect($AuthSession)
        if ($null -ne (Get-IdleADUser -Adapter $directory -IdentityKey $IdentityKey -AllowNotFound)) {
            return $result
        }

        $parameters = Get-IdleADNewUserParameter -Adapter $directory -IdentityKey $IdentityKey -Attributes $Attributes
        $parameters['Enabled'] = -not $Attributes.ContainsKey('Enabled') -or [bool]$Attributes['Enabled']

        $password = ConvertTo-IdleADAccountPassword -Attributes $Attributes
        $generated = $null
        if ($null -eq $password -and $parameters['Enabled']) {
            $passwordOptions = $this.PasswordOptions
            $generated = New-IdleADPassword -Credential $directory.Credential @passwordOptions
            $password = $generated.SecureString
        }
        if ($null -ne $password) {
            $parameters['AccountPassword'] = $password
            $parameters['ChangePasswordAtLogon'] = -not $Attributes.ContainsKey('ResetOnFirstLogin') -or [bool]$Attributes['ResetOnFirstLogin']
        }

        $null = $directory.Invoke('New-ADUser', $parameters)
        $result.Changed = $true

        if ($null -ne $this.EventSink) {
            $null = $this.EventSink.WriteEvent('IdLE.Provider.AD.AttributesRequested', 'Attributes requested during identity creation', 'CreateIdentity', @{
                    IdentityKey = $IdentityKey
                    Requested   = @($Attributes.PSBase.Keys)
                })
        }

        if ($null -ne $generated) {
            $output = [ordered]@{ GeneratedAccountPasswordProtected = $generated.ProtectedString }
            if ([bool]$Attributes['AllowPlainTextPasswordOutput']) {
                $output['GeneratedAccountPasswordPlainText'] = $generated.PlainText
            }
            $output['PasswordGenerated'] = $true
            $output['PasswordGenerationPolicyUsed'] = $generated.UsedPolicy
            $result | Add-Member -NotePropertyMembers $output
        }

        return $result
    }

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

        $directory = $this.Adapter.Connect($AuthSession)
        $user = Get-IdleADUser -Adapter $directory -IdentityKey $IdentityKey -AllowNotFound

        $changed = $null -ne $user
        if ($changed) {
            try {
                $null = $directory.Invoke('Remove-ADUser', @{ Identity = $user.DistinguishedName; Confirm = $false })
            }
            catch {
                # Somebody else deleted the user after the lookup.
                if (-not (Test-IdleADNotFoundError -Exception $_.Exception)) { throw }
                $changed = $false
            }
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'DeleteIdentity'
            IdentityKey = $IdentityKey
            Changed     = $changed
        }
    }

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

        $attributes = @{ $Name = $Value }
        Assert-IdleADAttribute -Operation 'EnsureAttributes' -Attributes $attributes

        $isContainer = $Name -eq 'OtherAttributes'
        if ($isContainer) {
            $attributes = if ($null -ne $Value) { $Value } else { @{} }
        }

        $directory = $this.Adapter.Connect($AuthSession)
        $user = Get-IdleADUser -Adapter $directory -IdentityKey $IdentityKey
        $ldapNames = Get-IdleADLdapAttributeName

        $changed = $false
        foreach ($attribute in $attributes.PSBase.Keys) {
            $newValue = $attributes[$attribute]
            if ($Name -eq 'Manager' -and $null -ne $newValue) {
                # The directory stores the distinguished name, so resolve the value before the comparison.
                $newValue = Resolve-IdleADManager -Adapter $directory -Value $newValue
            }

            $currentValue = $null
            if ($user.PSObject.Properties.Name -contains $attribute) {
                $currentValue = $user.$attribute
            }

            $isDifferent = if ($null -eq $currentValue -or $null -eq $newValue) { $null -ne $currentValue -or $null -ne $newValue } else { $currentValue -ne $newValue }
            if (-not $isDifferent) { continue }

            $parameters = @{ Identity = $user.DistinguishedName }
            if ($null -eq $newValue) {
                $parameters['Clear'] = if ($ldapNames.ContainsKey($attribute)) { $ldapNames[$attribute] } else { $attribute }
            }
            elseif ($ldapNames.ContainsKey($attribute)) {
                $parameters[$attribute] = $newValue
            }
            else {
                $parameters['Replace'] = @{ $attribute = $newValue }
            }
            $null = $directory.Invoke('Set-ADUser', $parameters)
            $changed = $true

            if ($null -ne $this.EventSink) {
                $data = @{ IdentityKey = $IdentityKey; AttributeName = $attribute }
                # A custom attribute can contain a secret, and only its name is known. So write no values.
                if (-not $isContainer) {
                    $data['OldValue'] = $currentValue
                    $data['NewValue'] = $newValue
                }
                $null = $this.EventSink.WriteEvent('IdLE.Provider.AD.AttributeChanged', "Attribute '$attribute' changed", 'EnsureAttribute', $data)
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
    }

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

        $directory = $this.Adapter.Connect($AuthSession)
        $user = Get-IdleADUser -Adapter $directory -IdentityKey $IdentityKey

        # A name can contain escaped characters, for example CN=Power\, Max. The first comma without a backslash ends it.
        $currentContainer = $user.DistinguishedName -replace '^CN=(?:\\.|[^,\\])+,', ''

        $changed = $currentContainer -ne $TargetContainer
        if ($changed) {
            $null = $directory.Invoke('Move-ADObject', @{ Identity = $user.DistinguishedName; TargetPath = $TargetContainer })
        }

        return [pscustomobject]@{
            PSTypeName      = 'IdLE.ProviderResult'
            Operation       = 'MoveIdentity'
            IdentityKey     = $IdentityKey
            Changed         = $changed
            TargetContainer = $TargetContainer
        }
    }

    $provider | Add-Member -MemberType ScriptMethod -Name DisableIdentity -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $directory = $this.Adapter.Connect($AuthSession)
        $user = Get-IdleADUser -Adapter $directory -IdentityKey $IdentityKey

        $changed = $user.Enabled -ne $false
        if ($changed) {
            $null = $directory.Invoke('Set-ADUser', @{ Identity = $user.DistinguishedName; Enabled = $false })
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'DisableIdentity'
            IdentityKey = $IdentityKey
            Changed     = $changed
        }
    }

    $provider | Add-Member -MemberType ScriptMethod -Name EnableIdentity -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $directory = $this.Adapter.Connect($AuthSession)
        $user = Get-IdleADUser -Adapter $directory -IdentityKey $IdentityKey

        $changed = $user.Enabled -ne $true
        if ($changed) {
            $null = $directory.Invoke('Set-ADUser', @{ Identity = $user.DistinguishedName; Enabled = $true })
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'EnableIdentity'
            IdentityKey = $IdentityKey
            Changed     = $changed
        }
    }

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

        # A prune with an unsupported Kind must fail, and not find nothing to remove.
        if (-not [string]::IsNullOrEmpty($Kind)) {
            $null = Get-IdleADEntitlementKind -Kind $Kind
        }

        $user = Get-IdleADUser -Adapter $this.Adapter.Connect($AuthSession) -IdentityKey $IdentityKey

        # Not Get-ADPrincipalGroupMembership: on some domain controllers it fails for every account with "The server was unable to
        # process the request due to an internal error", while Get-ADUser works.
        # MemberOf never contains the primary group, which Active Directory does not allow to remove.
        return @(
            foreach ($groupDn in $user.MemberOf) {
                [pscustomobject]@{
                    PSTypeName = 'IdLE.Entitlement'
                    Kind       = 'Group'
                    Id         = [string]$groupDn
                }
            }
        )
    }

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

        $normalized = ConvertTo-IdleADEntitlement -Value $Entitlement

        $directory = $this.Adapter.Connect($AuthSession)
        $user = Get-IdleADUser -Adapter $directory -IdentityKey $IdentityKey
        $groupDn = Resolve-IdleADGroup -Adapter $directory -GroupId $normalized.Id

        $changed = -not (Test-IdleADGroupMember -User $user -GroupDn $groupDn)
        if ($changed) {
            $null = $directory.Invoke('Add-ADGroupMember', @{ Identity = $groupDn; Members = $user.DistinguishedName })
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'GrantEntitlement'
            IdentityKey = $IdentityKey
            Changed     = $changed
            Entitlement = $normalized
        }
    }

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

        $normalized = ConvertTo-IdleADEntitlement -Value $Entitlement

        $directory = $this.Adapter.Connect($AuthSession)
        $user = Get-IdleADUser -Adapter $directory -IdentityKey $IdentityKey
        $groupDn = Resolve-IdleADGroup -Adapter $directory -GroupId $normalized.Id

        $changed = Test-IdleADGroupMember -User $user -GroupDn $groupDn
        if ($changed) {
            $null = $directory.Invoke('Remove-ADGroupMember', @{ Identity = $groupDn; Members = $user.DistinguishedName; Confirm = $false })
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'RevokeEntitlement'
            IdentityKey = $IdentityKey
            Changed     = $changed
            Entitlement = $normalized
        }
    }

    $provider | Add-Member -MemberType ScriptMethod -Name ResolveEntitlement -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object] $Entitlement,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $normalized = ConvertTo-IdleADEntitlement -Value $Entitlement
        $normalized.Id = Resolve-IdleADGroup -Adapter $this.Adapter.Connect($AuthSession) -GroupId $normalized.Id
        return $normalized
    }

    return $provider
}
