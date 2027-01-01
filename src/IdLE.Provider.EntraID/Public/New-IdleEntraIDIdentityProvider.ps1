function New-IdleEntraIDIdentityProvider {
    <#
    .SYNOPSIS
    Creates a Microsoft Entra ID identity provider for IdLE.

    .DESCRIPTION
    This provider integrates with Microsoft Entra ID (formerly Azure Active Directory)
    via the Microsoft Graph API (v1.0). It supports both delegated and app-only authentication
    via the host-provided AuthSessionBroker pattern.

    The provider supports common identity operations (Create, Read, Disable, Enable, Delete)
    and entitlement management for groups and Administrative Units (List, Grant, Revoke).
    Supported entitlement Kinds are 'Group' and 'AdministrativeUnit'; any other Kind is rejected.

    Identity addressing supports:
    - objectId (GUID string) - most deterministic
    - UserPrincipalName (UPN) - contains @
    - mail - email address

    The canonical identity key for all outputs is the user objectId (GUID string).

    Authentication:
    Provider methods accept an optional AuthSession parameter for runtime credential
    selection via the AuthSessionBroker. The provider supports multiple auth session formats:
    - String access token (Bearer token)
    - Object with AccessToken property
    - Object with GetAccessToken() method
    - PSCredential (must contain AccessToken in password field for Graph API)

    By default, steps should use:
    - With.AuthSessionName = 'MicrosoftGraph'
    - With.AuthSessionOptions with routing keys, e.g. Role = 'Admin'

    .PARAMETER AllowDelete
    Opt-in flag to enable the IdLE.Identity.Delete capability.
    When $true, the provider advertises the Delete capability and allows identity deletion.
    Default is $false for safety.

    .PARAMETER Adapter
    Internal parameter for dependency injection during testing. Allows unit tests to inject
    a mock Graph adapter without requiring a real Entra ID environment.

    .EXAMPLE
    # Basic usage with delegated auth
    # Host obtains token via secure method (not shown here - see provider documentation)
    $accessToken = Get-SecureGraphToken
    $authSessionBroker = New-IdleAuthSession -DefaultAuthSession $accessToken -AuthSessionType 'OAuth'
    $provider = New-IdleEntraIDIdentityProvider
    $plan = New-IdlePlan -WorkflowPath './workflow.psd1' -Request $request -Providers @{
        Identity = $provider
        AuthSessionBroker = $authSessionBroker
    }

    .EXAMPLE
    # Multi-role scenario
    $tier0Token = Get-GraphTokenForTier0  # host-managed auth
    $adminToken = Get-GraphTokenForAdmin
    $authSessionBroker = New-IdleAuthSession -SessionMap @{
        @{ Role = 'Tier0' } = $tier0Token
        @{ Role = 'Admin' } = $adminToken
    } -DefaultAuthSession $adminToken -AuthSessionType 'OAuth'
    $provider = New-IdleEntraIDIdentityProvider
    $plan = New-IdlePlan -WorkflowPath './workflow.psd1' -Request $request -Providers @{
        Identity = $provider
        AuthSessionBroker = $authSessionBroker
    }
    # Workflow steps select the token with both keys. Without AuthSessionName, the options have no effect:
    # With.AuthSessionName = 'MicrosoftGraph'
    # With.AuthSessionOptions = @{ Role = 'Tier0' }

    .EXAMPLE
    # Enable delete capability (opt-in)
    $provider = New-IdleEntraIDIdentityProvider -AllowDelete

    .OUTPUTS
    PSCustomObject with IdLE provider contract methods

    .NOTES
    The permissions for Microsoft Graph are in docs/reference/providers/provider-entraID.md.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'Used only for generated passwords that need to be returned to caller; conversion is necessary for ProtectedString output')]
    param(
        [Parameter()]
        [switch] $AllowDelete,

        [Parameter()]
        [AllowNull()]
        [object] $Adapter
    )

    if ($null -eq $Adapter) {
        $Adapter = New-IdleEntraIDAdapter
    }

    $provider = [pscustomobject]@{
        PSTypeName  = 'IdLE.Provider.EntraIDIdentityProvider'
        Name        = 'EntraIDIdentityProvider'
        Adapter     = $Adapter
        AllowDelete = [bool]$AllowDelete
    }

    # Every method calls Adapter.Connect once and uses the returned adapter for all requests. No method calls another one.

    $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value {
        $capabilities = @(
            'IdLE.Identity.Read'
            'IdLE.Identity.List'
            'IdLE.Identity.Create'
            'IdLE.Identity.Attribute.Ensure'
            'IdLE.Identity.Disable'
            'IdLE.Identity.Enable'
            'IdLE.Identity.RevokeSessions'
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

        $user = Get-IdleEntraIDUser -Adapter $this.Adapter.Connect($AuthSession) -IdentityKey $IdentityKey

        $attributes = @{}
        foreach ($entry in (Get-IdleEntraIDUserAttributeName).GetEnumerator()) {
            $value = Get-IdleEntraIDGraphResponseProperty -InputObject $user -PropertyName $entry.Value
            if ($null -ne $value) { $attributes[$entry.Key] = $value }
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.Identity'
            IdentityKey = $IdentityKey
            Enabled     = [bool]$user.accountEnabled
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

        $path = '/users?$select=id'
        if ($null -ne $Filter -and -not [string]::IsNullOrWhiteSpace($Filter['Search'])) {
            $search = ConvertTo-IdleEntraIDFilterValue -Value $Filter['Search']
            $path += "&`$filter=startswith(userPrincipalName,'$search') or startswith(displayName,'$search')"
        }

        return @(foreach ($user in $this.Adapter.Connect($AuthSession).GetAll($path)) { $user.id })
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

        $result = [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'CreateIdentity'
            IdentityKey = $IdentityKey
            Changed     = $false
        }

        $graph = $this.Adapter.Connect($AuthSession)

        # Another key, for example an employee number, cannot be looked up. The UPN then comes from the attributes.
        $canLookUp = $IdentityKey.Contains('@') -or [guid]::TryParse($IdentityKey, [ref] [guid]::Empty)
        if ($canLookUp -and $null -ne (Get-IdleEntraIDUser -Adapter $graph -IdentityKey $IdentityKey -AllowNotFound)) {
            return $result
        }

        $user = @{
            accountEnabled    = -not $Attributes.ContainsKey('Enabled') -or [bool]$Attributes['Enabled']
            userPrincipalName = $IdentityKey
            displayName       = $IdentityKey
        }
        foreach ($entry in (Get-IdleEntraIDUserAttributeName).GetEnumerator()) {
            if ($Attributes.ContainsKey($entry.Key)) { $user[$entry.Value] = $Attributes[$entry.Key] }
        }
        $user['mailNickname'] = if ($Attributes.ContainsKey('MailNickname')) { $Attributes['MailNickname'] } else { $user['userPrincipalName'].Split('@')[0] }

        $generatedPassword = $null
        if ($Attributes.ContainsKey('PasswordProfile')) {
            $user['passwordProfile'] = $Attributes['PasswordProfile']
        }
        else {
            # A GUID fulfills the password policy of Entra ID.
            $generatedPassword = [guid]::NewGuid().ToString()
            $user['passwordProfile'] = @{
                password                      = $generatedPassword
                forceChangePasswordNextSignIn = -not $Attributes.ContainsKey('ForceChangePasswordNextSignIn') -or [bool]$Attributes['ForceChangePasswordNextSignIn']
            }
        }

        $null = $graph.Invoke('POST', '/users', $user)
        $result.Changed = $true

        if ($null -ne $generatedPassword) {
            $securePassword = ConvertTo-SecureString -String $generatedPassword -AsPlainText -Force
            $output = [ordered]@{ GeneratedAccountPasswordProtected = ConvertFrom-SecureString -SecureString $securePassword }
            if ([bool]$Attributes['AllowPlainTextPasswordOutput']) {
                $output['GeneratedAccountPasswordPlainText'] = $generatedPassword
            }
            $output['PasswordGenerated'] = $true
            $output['PasswordGenerationMethod'] = 'GUID'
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

        $graph = $this.Adapter.Connect($AuthSession)
        $user = Get-IdleEntraIDUser -Adapter $graph -IdentityKey $IdentityKey -AllowNotFound

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'DeleteIdentity'
            IdentityKey = $IdentityKey
            Changed     = $null -ne $user -and $graph.InvokeChange('DELETE', "/users/$($user.id)")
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

        $graph = $this.Adapter.Connect($AuthSession)
        $user = Get-IdleEntraIDUser -Adapter $graph -IdentityKey $IdentityKey

        # Names of Microsoft Graph are case-sensitive. Every other property has the same name with a small first letter.
        $graphName = (Get-IdleEntraIDUserAttributeName)[$Name]
        if ($null -eq $graphName) {
            $graphName = $Name.Substring(0, 1).ToLowerInvariant() + $Name.Substring(1)
        }

        # The lookup reads only common properties. Without the current value, clearing would look like "no change".
        $source = $user
        if ($null -eq $user.PSObject.Properties[$graphName]) {
            $source = $graph.Invoke('GET', "/users/$($user.id)?`$select=$([uri]::EscapeDataString($graphName))")
        }
        $currentValue = Get-IdleEntraIDGraphResponseProperty -InputObject $source -PropertyName $graphName

        $isEqual = if ($currentValue -is [System.Collections.ICollection] -or $Value -is [System.Collections.ICollection]) {
            # With a list on the left side, -eq filters the list. Graph returns an empty list for "no value".
            $currentList, $desiredList = foreach ($list in $currentValue, $Value) {
                ConvertTo-Json -InputObject @($list | Where-Object { $null -ne $_ }) -Depth 10 -Compress
            }
            $currentList -ceq $desiredList
        }
        else {
            # Use loose comparison for idempotency (handles type coercion)
            $currentValue -eq $Value
        }

        if (-not $isEqual) {
            $null = $graph.Invoke('PATCH', "/users/$($user.id)", @{ $graphName = $Value })
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'EnsureAttribute'
            IdentityKey = $IdentityKey
            Changed     = -not $isEqual
            Name        = $Name
            Value       = $Value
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

        $graph = $this.Adapter.Connect($AuthSession)
        $user = Get-IdleEntraIDUser -Adapter $graph -IdentityKey $IdentityKey

        $changed = $user.accountEnabled -ne $false
        if ($changed) {
            $null = $graph.Invoke('PATCH', "/users/$($user.id)", @{ accountEnabled = $false })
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

        $graph = $this.Adapter.Connect($AuthSession)
        $user = Get-IdleEntraIDUser -Adapter $graph -IdentityKey $IdentityKey

        $changed = $user.accountEnabled -ne $true
        if ($changed) {
            $null = $graph.Invoke('PATCH', "/users/$($user.id)", @{ accountEnabled = $true })
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'EnableIdentity'
            IdentityKey = $IdentityKey
            Changed     = $changed
        }
    }

    $provider | Add-Member -MemberType ScriptMethod -Name RevokeSessions -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $graph = $this.Adapter.Connect($AuthSession)
        $user = Get-IdleEntraIDUser -Adapter $graph -IdentityKey $IdentityKey

        # The value is $false if there were no active sessions.
        $response = $graph.Invoke('POST', "/users/$($user.id)/revokeSignInSessions")
        $value = Get-IdleEntraIDGraphResponseProperty -InputObject $response -PropertyName 'value'

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'RevokeSessions'
            IdentityKey = $IdentityKey
            Changed     = $null -eq $value -or [bool]$value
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

        # With Kind, the token needs only the permission for this kind.
        $kinds = if ([string]::IsNullOrEmpty($Kind)) { 'Group', 'AdministrativeUnit' } else { Get-IdleEntraIDEntitlementKind -Kind $Kind }

        $graph = $this.Adapter.Connect($AuthSession)
        $user = Get-IdleEntraIDUser -Adapter $graph -IdentityKey $IdentityKey
        $memberOf = "/users/$($user.id)/memberOf"

        $entitlements = @()
        if ($kinds -contains 'Group') {
            foreach ($group in $graph.GetAll("$memberOf/microsoft.graph.group?`$select=id,mail")) {
                $entitlements += [pscustomobject]@{
                    PSTypeName = 'IdLE.Entitlement'
                    Kind       = 'Group'
                    Id         = $group.id
                    Mail       = Get-IdleEntraIDGraphResponseProperty -InputObject $group -PropertyName 'mail'
                }
            }
        }
        if ($kinds -contains 'AdministrativeUnit') {
            foreach ($unit in $graph.GetAll("$memberOf/microsoft.graph.administrativeUnit?`$select=id")) {
                $entitlements += [pscustomobject]@{
                    PSTypeName = 'IdLE.Entitlement'
                    Kind       = 'AdministrativeUnit'
                    Id         = $unit.id
                }
            }
        }
        return $entitlements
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

        return Set-IdleEntraIDEntitlement -Adapter $this.Adapter.Connect($AuthSession) -Action Grant -IdentityKey $IdentityKey -Entitlement $Entitlement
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

        return Set-IdleEntraIDEntitlement -Adapter $this.Adapter.Connect($AuthSession) -Action Revoke -IdentityKey $IdentityKey -Entitlement $Entitlement
    }

    $provider | Add-Member -MemberType ScriptMethod -Name BulkGrantEntitlements -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object[]] $Entitlements,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        return Set-IdleEntraIDEntitlementBatch -Adapter $this.Adapter.Connect($AuthSession) -Action Grant -IdentityKey $IdentityKey -Entitlements $Entitlements
    }

    $provider | Add-Member -MemberType ScriptMethod -Name BulkRevokeEntitlements -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object[]] $Entitlements,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        return Set-IdleEntraIDEntitlementBatch -Adapter $this.Adapter.Connect($AuthSession) -Action Revoke -IdentityKey $IdentityKey -Entitlements $Entitlements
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

        $resolved = Resolve-IdleEntraIDEntitlement -Adapter $this.Adapter.Connect($AuthSession) -Entitlement $Entitlement
        return [pscustomobject]@{
            PSTypeName = 'IdLE.Entitlement'
            Kind       = $resolved.Kind
            Id         = $resolved.Id
        }
    }

    return $provider
}
