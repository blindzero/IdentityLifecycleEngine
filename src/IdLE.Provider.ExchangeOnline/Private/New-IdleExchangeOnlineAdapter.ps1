# Prefix of a connection -> time when its token expires. For the whole module: each plan can have its own provider,
# but the connections are shared by all providers in the process.
$script:IdleExchangeOnlineTokenExpiry = @{}

function New-IdleExchangeOnlineAdapter {
    <#
    .SYNOPSIS
    Creates an internal adapter that wraps Exchange Online Management cmdlets.

    .DESCRIPTION
    This adapter provides a testable boundary between the provider and Exchange Online cmdlets.
    Unit tests can inject a fake adapter without requiring a real Exchange Online environment.

    The adapter wraps ExchangeOnlineManagement module cmdlets for maximum compatibility.

    .PARAMETER UseRestApi
    (Reserved for future use) Switch to indicate use of Graph API REST calls instead of cmdlets.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [switch] $UseRestApi
    )

    $adapter = [pscustomobject]@{
        PSTypeName = 'IdLE.ExchangeOnlineAdapter'
        UseRestApi = [bool]$UseRestApi
    }

    # Helper to safely invoke cmdlets with error handling
    $invokeSafely = {
        param(
            [Parameter(Mandatory)]
            [string] $CommandName,

            [Parameter()]
            [hashtable] $Parameters = @{},

            # Prefix of the connection from Connect(). Empty: the connection that the host opened.
            [Parameter()]
            [AllowNull()]
            [string] $ConnectionPrefix
        )

        # Regex patterns for sanitizing error messages (defined inside scriptblock for reliable scoping)
        $bearerTokenPattern = 'Bearer\s+[^\s]+'
        $tokenAssignmentPattern = 'token[^\s]*\s*=\s*[^\s,;]+'

        # Transient EXO error patterns: server-side 5xx errors and throttling (429)
        $transientErrorPattern = 'server[\s-]+side[\s-]+error|throttl|too[\s-]+many[\s-]+requests|service[\s-]+unavailable|temporarily[\s-]+unavailable|bad[\s-]+gateway'

        try {
            $connectionCommand = $CommandName
            if (-not [string]::IsNullOrEmpty($ConnectionPrefix)) {
                $connectionCommand = $CommandName.Replace('-', "-$ConnectionPrefix")

                # Exchange Online offers only the commands that the roles of the account allow.
                if ($null -eq (Get-Command -Name $connectionCommand -ErrorAction SilentlyContinue)) {
                    throw "The command is not available for this auth session. Check the Exchange roles of the account."
                }
            }

            $result = & $connectionCommand @Parameters
            return $result
        }
        catch {
            # Build error message without exposing sensitive data
            $errorMessage = "Exchange Online command '$CommandName' failed"
            $isTransient = $false
            if ($_.Exception.Message) {
                # Sanitize error message to avoid leaking tokens/secrets
                $sanitized = $_.Exception.Message -replace $bearerTokenPattern, 'Bearer <REDACTED>'
                $sanitized = $sanitized -replace $tokenAssignmentPattern, 'token=<REDACTED>'
                if ($Parameters.ContainsKey('AccessToken')) {
                    $sanitized = $sanitized.Replace([string]$Parameters.AccessToken, '<REDACTED>')
                }
                $errorMessage += " | $sanitized"

                # Mark retryable server-side and throttling errors as transient so the
                # plan executor's Invoke-IdleWithRetry can retry the enclosing step.
                if ($_.Exception.Message -imatch $transientErrorPattern) {
                    $isTransient = $true
                }
            }

            $ex = [System.Exception]::new($errorMessage, $_.Exception)
            if ($isTransient) {
                $ex.Data['Idle.IsTransient'] = $true
            }
            throw $ex
        }
    }

    $adapter | Add-Member -MemberType ScriptMethod -Name InvokeSafely -Value $invokeSafely -Force

    # Connect: open a connection for an auth session, or reuse it. Returns the prefix of its commands.
    # Every session has its own connection with its own command names. So a step cannot run with the permissions of
    # another session, and the connection of the host stays as it is.
    $adapter | Add-Member -MemberType ScriptMethod -Name Connect -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [hashtable] $Session
        )

        # The same session always gets the same prefix. A new token is a new session.
        $text = 'AccessToken', 'Organization', 'UserPrincipalName' | ForEach-Object { [string]$Session[$_] }
        # SHA256.HashData and Convert.ToHexString do not exist in PowerShell 7.0.
        $sha256 = [System.Security.Cryptography.SHA256]::Create()
        try { $hash = $sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($text -join "`n")) } finally { $sha256.Dispose() }
        $prefix = 'IdLE' + [System.BitConverter]::ToString($hash).Replace('-', '').Substring(0, 12)

        $connections = @(Get-ConnectionInformation | Where-Object { [string]$_.ModulePrefix -match '^IdLE[0-9A-F]{12}$' })

        # A host that runs for a long time gets new tokens. Close the connections of the provider with an old one.
        foreach ($connection in $connections) {
            $expiry = $script:IdleExchangeOnlineTokenExpiry[[string]$connection.ModulePrefix]
            if ($null -ne $expiry -and $expiry -lt [datetimeoffset]::UtcNow) {
                Disconnect-ExchangeOnline -ModulePrefix $connection.ModulePrefix -Confirm:$false -ErrorAction SilentlyContinue
                $script:IdleExchangeOnlineTokenExpiry.Remove([string]$connection.ModulePrefix)
            }
            elseif ($connection.ModulePrefix -eq $prefix) {
                return $prefix
            }
        }

        $params = @{
            Prefix                = $prefix
            # Only the commands of this adapter, so that a connection needs less time and memory.
            CommandName           = @(
                'Get-Mailbox', 'Set-Mailbox', 'Get-MailboxAutoReplyConfiguration', 'Set-MailboxAutoReplyConfiguration'
                'Get-Recipient', 'Get-MailboxPermission', 'Add-MailboxPermission', 'Remove-MailboxPermission'
                'Get-RecipientPermission', 'Add-RecipientPermission', 'Remove-RecipientPermission'
            )
            ShowBanner            = $false
            SkipLoadingFormatData = $true
            ErrorAction           = 'Stop'
        }
        foreach ($name in $Session.Keys) { $params[$name] = $Session[$name] }

        $null = $this.InvokeSafely('Connect-ExchangeOnline', $params, $null)
        $script:IdleExchangeOnlineTokenExpiry[$prefix] = Get-IdleExchangeOnlineTokenExpiry -AccessToken $Session.AccessToken
        return $prefix
    } -Force

    # GetMailbox: Retrieve mailbox details by identity (UPN or SMTP address)
    $adapter | Add-Member -MemberType ScriptMethod -Name GetMailbox -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $MailboxIdentity,

            [Parameter()]
            [AllowNull()]
            [string] $ConnectionPrefix
        )

        try {
            $params = @{
                Identity    = $MailboxIdentity
                ErrorAction = 'Stop'
            }

            $mailbox = $this.InvokeSafely('Get-Mailbox', $params, $ConnectionPrefix)

            if ($null -eq $mailbox) {
                return $null
            }

            # Normalize output to hashtable
            return @{
                Identity             = $mailbox.Identity
                PrimarySmtpAddress   = $mailbox.PrimarySmtpAddress
                UserPrincipalName    = $mailbox.UserPrincipalName
                DisplayName          = $mailbox.DisplayName
                RecipientType        = $mailbox.RecipientType
                RecipientTypeDetails = $mailbox.RecipientTypeDetails
                Guid                 = $mailbox.Guid
            }
        }
        catch {
            if ($_.Exception.Message -match 'couldn''t be found|not found|does not exist') {
                return $null
            }
            throw
        }
    } -Force

    # SetMailboxType: Convert mailbox type (User <-> Shared)
    $adapter | Add-Member -MemberType ScriptMethod -Name SetMailboxType -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $MailboxIdentity,

            [Parameter(Mandatory)]
            [ValidateSet('User', 'Shared', 'Room', 'Equipment')]
            [string] $Type,

            [Parameter()]
            [AllowNull()]
            [string] $ConnectionPrefix
        )

        $params = @{
            Identity    = $MailboxIdentity
            ErrorAction = 'Stop'
        }

        # Map type to RecipientTypeDetails
        switch ($Type) {
            'User' {
                $params['Type'] = 'Regular'
            }
            'Shared' {
                $params['Type'] = 'Shared'
            }
            'Room' {
                $params['Type'] = 'Room'
            }
            'Equipment' {
                $params['Type'] = 'Equipment'
            }
        }

        $null = $this.InvokeSafely('Set-Mailbox', $params, $ConnectionPrefix)
    } -Force
    $adapter | Add-Member -MemberType ScriptMethod -Name GetMailboxAutoReplyConfiguration -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $MailboxIdentity,

            [Parameter()]
            [AllowNull()]
            [string] $ConnectionPrefix
        )

        try {
            $params = @{
                Identity    = $MailboxIdentity
                ErrorAction = 'Stop'
            }

            $config = $this.InvokeSafely('Get-MailboxAutoReplyConfiguration', $params, $ConnectionPrefix)

            if ($null -eq $config) {
                return $null
            }

            # Normalize output to hashtable
            return @{
                Identity                  = $config.Identity
                AutoReplyState            = $config.AutoReplyState
                StartTime                 = $config.StartTime
                EndTime                   = $config.EndTime
                InternalMessage           = $config.InternalMessage
                ExternalMessage           = $config.ExternalMessage
                ExternalAudience          = $config.ExternalAudience
                CreateOOFEvent            = $config.CreateOOFEvent
                OOFEventSubject           = $config.OOFEventSubject
                DeclineAllEventsForScheduledOOF = $config.DeclineAllEventsForScheduledOOF
            }
        }
        catch {
            if ($_.Exception.Message -match 'couldn''t be found|not found|does not exist') {
                return $null
            }
            throw
        }
    } -Force

    # SetMailboxAutoReplyConfiguration: Update Out of Office settings
    $adapter | Add-Member -MemberType ScriptMethod -Name SetMailboxAutoReplyConfiguration -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $MailboxIdentity,

            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [hashtable] $Config,

            [Parameter()]
            [AllowNull()]
            [string] $ConnectionPrefix
        )

        $params = @{
            Identity    = $MailboxIdentity
            ErrorAction = 'Stop'
        }

        # Map config keys to cmdlet parameters
        if ($Config.ContainsKey('Mode')) {
            $mode = $Config['Mode']
            switch ($mode) {
                'Disabled' { $params['AutoReplyState'] = 'Disabled' }
                'Enabled' { $params['AutoReplyState'] = 'Enabled' }
                'Scheduled' { $params['AutoReplyState'] = 'Scheduled' }
                default { throw "Invalid Mode value: $mode. Expected Disabled, Enabled, or Scheduled." }
            }
        }

        if ($Config.ContainsKey('Start')) {
            $params['StartTime'] = $Config['Start']
        }

        if ($Config.ContainsKey('End')) {
            $params['EndTime'] = $Config['End']
        }

        if ($Config.ContainsKey('InternalMessage')) {
            $params['InternalMessage'] = $Config['InternalMessage']
        }

        if ($Config.ContainsKey('ExternalMessage')) {
            $params['ExternalMessage'] = $Config['ExternalMessage']
        }

        if ($Config.ContainsKey('ExternalAudience')) {
            $params['ExternalAudience'] = $Config['ExternalAudience']
        }

        $null = $this.InvokeSafely('Set-MailboxAutoReplyConfiguration', $params, $ConnectionPrefix)
    } -Force

    # GetMailboxPermissions: Get FullAccess permissions for a mailbox
    $adapter | Add-Member -MemberType ScriptMethod -Name GetMailboxPermissions -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $MailboxIdentity,

            [Parameter()]
            [AllowNull()]
            [string] $ConnectionPrefix
        )

        try {
            $params = @{
                Identity    = $MailboxIdentity
                ErrorAction = 'Stop'
            }

            $permissions = $this.InvokeSafely('Get-MailboxPermission', $params, $ConnectionPrefix)

            if ($null -eq $permissions) {
                return @()
            }

            # Normalize output: filter out NT AUTHORITY, SELF, and SID-only entries.
            # - NT AUTHORITY\*: built-in system accounts (e.g. NT AUTHORITY\SELF from inheritance)
            # - *\SELF: owner self-permission added automatically by Exchange
            # - S-1-*: unresolved SIDs that should not be managed as named delegates
            # Deny entries are skipped too: they do not grant access.
            $result = @()
            foreach ($perm in $permissions) {
                if ($perm.Deny) {
                    continue
                }
                $user = [string]$perm.User
                if ($user -match '^NT AUTHORITY\\|\\SELF$|^S-1-') {
                    continue
                }
                foreach ($right in $perm.AccessRights) {
                    $result += @{
                        MailboxIdentity = $MailboxIdentity
                        User            = $user
                        AccessRight     = [string]$right
                        IsInherited     = [bool]$perm.IsInherited
                    }
                }
            }
            return $result
        }
        catch {
            if ($_.Exception.Message -match 'couldn''t be found|not found|does not exist') {
                return @()
            }
            throw
        }
    } -Force

    # AddMailboxPermission: Grant FullAccess to a mailbox
    $adapter | Add-Member -MemberType ScriptMethod -Name AddMailboxPermission -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $MailboxIdentity,

            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $User,

            [Parameter()]
            [AllowNull()]
            [string] $ConnectionPrefix
        )

        $params = @{
            Identity     = $MailboxIdentity
            User         = $User
            AccessRights = 'FullAccess'
            ErrorAction  = 'Stop'
        }

        $null = $this.InvokeSafely('Add-MailboxPermission', $params, $ConnectionPrefix)
    } -Force

    # RemoveMailboxPermission: Revoke FullAccess from a mailbox
    $adapter | Add-Member -MemberType ScriptMethod -Name RemoveMailboxPermission -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $MailboxIdentity,

            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $User,

            [Parameter()]
            [AllowNull()]
            [string] $ConnectionPrefix
        )

        $params = @{
            Identity     = $MailboxIdentity
            User         = $User
            AccessRights = 'FullAccess'
            Confirm      = $false
            ErrorAction  = 'Stop'
        }

        $null = $this.InvokeSafely('Remove-MailboxPermission', $params, $ConnectionPrefix)
    } -Force

    # GetRecipientPermissions: Get SendAs permissions for a mailbox
    $adapter | Add-Member -MemberType ScriptMethod -Name GetRecipientPermissions -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $MailboxIdentity,

            [Parameter()]
            [AllowNull()]
            [string] $ConnectionPrefix
        )

        try {
            $params = @{
                Identity    = $MailboxIdentity
                ErrorAction = 'Stop'
            }

            $permissions = $this.InvokeSafely('Get-RecipientPermission', $params, $ConnectionPrefix)

            if ($null -eq $permissions) {
                return @()
            }

            # Normalize output: filter out NT AUTHORITY entries.
            # Get-RecipientPermission only returns NT AUTHORITY\SELF for built-in system entries;
            # unlike Get-MailboxPermission it does not return unresolved SIDs or \SELF owner entries.
            # Deny entries are skipped too: they do not grant access.
            $result = @()
            foreach ($perm in $permissions) {
                if ([string]$perm.AccessControlType -eq 'Deny') {
                    continue
                }
                $trustee = [string]$perm.Trustee
                if ($trustee -match '^NT AUTHORITY\\') {
                    continue
                }
                $result += @{
                    MailboxIdentity = $MailboxIdentity
                    Trustee         = $trustee
                    AccessControlType = [string]$perm.AccessControlType
                    AccessRight     = [string]($perm.AccessRights -join ',')
                    IsInherited     = [bool]$perm.IsInherited
                }
            }
            return $result
        }
        catch {
            if ($_.Exception.Message -match 'couldn''t be found|not found|does not exist') {
                return @()
            }
            throw
        }
    } -Force

    # AddRecipientPermission: Grant SendAs to a mailbox
    $adapter | Add-Member -MemberType ScriptMethod -Name AddRecipientPermission -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $MailboxIdentity,

            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $Trustee,

            [Parameter()]
            [AllowNull()]
            [string] $ConnectionPrefix
        )

        $params = @{
            Identity     = $MailboxIdentity
            Trustee      = $Trustee
            AccessRights = 'SendAs'
            Confirm      = $false
            ErrorAction  = 'Stop'
        }

        $null = $this.InvokeSafely('Add-RecipientPermission', $params, $ConnectionPrefix)
    } -Force

    # RemoveRecipientPermission: Revoke SendAs from a mailbox
    $adapter | Add-Member -MemberType ScriptMethod -Name RemoveRecipientPermission -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $MailboxIdentity,

            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $Trustee,

            [Parameter()]
            [AllowNull()]
            [string] $ConnectionPrefix
        )

        $params = @{
            Identity     = $MailboxIdentity
            Trustee      = $Trustee
            AccessRights = 'SendAs'
            Confirm      = $false
            ErrorAction  = 'Stop'
        }

        $null = $this.InvokeSafely('Remove-RecipientPermission', $params, $ConnectionPrefix)
    } -Force

    # GetMailboxSendOnBehalf: Get the GrantSendOnBehalfTo list for a mailbox
    $adapter | Add-Member -MemberType ScriptMethod -Name GetMailboxSendOnBehalf -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $MailboxIdentity,

            [Parameter()]
            [AllowNull()]
            [string] $ConnectionPrefix
        )

        try {
            $params = @{
                Identity    = $MailboxIdentity
                ErrorAction = 'Stop'
            }

            $mailbox = $this.InvokeSafely('Get-Mailbox', $params, $ConnectionPrefix)

            if ($null -eq $mailbox) {
                return @()
            }

            # GrantSendOnBehalfTo returns a MultiValuedProperty - normalize to string array
            $result = @()
            foreach ($entry in $mailbox.GrantSendOnBehalfTo) {
                $result += [string]$entry
            }
            return $result
        }
        catch {
            if ($_.Exception.Message -match 'couldn''t be found|not found|does not exist') {
                return @()
            }
            throw
        }
    } -Force

    # SetMailboxSendOnBehalf: Add and remove delegates in the GrantSendOnBehalfTo list, other entries are not touched
    $adapter | Add-Member -MemberType ScriptMethod -Name SetMailboxSendOnBehalf -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $MailboxIdentity,

            [Parameter()]
            [AllowNull()]
            [string[]] $Add,

            [Parameter()]
            [AllowNull()]
            [string[]] $Remove,

            [Parameter()]
            [AllowNull()]
            [string] $ConnectionPrefix
        )

        $changes = @{}
        if ($null -ne $Add -and $Add.Count -gt 0) { $changes['Add'] = $Add }
        if ($null -ne $Remove -and $Remove.Count -gt 0) { $changes['Remove'] = $Remove }

        $params = @{
            Identity            = $MailboxIdentity
            GrantSendOnBehalfTo = $changes
            ErrorAction         = 'Stop'
        }

        $null = $this.InvokeSafely('Set-Mailbox', $params, $ConnectionPrefix)
    } -Force

    # ResolveRecipient: Get the identifiers of a recipient, or $null if it is not found or not unique
    $adapter | Add-Member -MemberType ScriptMethod -Name ResolveRecipient -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $RecipientIdentity,

            [Parameter()]
            [AllowNull()]
            [string] $ConnectionPrefix
        )

        try {
            # Exchange can return all recipients for an identity that does not exist, so more than one result means
            # "not found". ResultSize limits the output and causes a warning in this case.
            $params = @{
                Identity      = $RecipientIdentity
                ResultSize    = 2
                WarningAction = 'SilentlyContinue'
                ErrorAction   = 'Stop'
            }

            $recipients = @($this.InvokeSafely('Get-Recipient', $params, $ConnectionPrefix))
            if ($recipients.Count -ne 1 -or $null -eq $recipients[0]) {
                return $null
            }

            $identifiers = @{}
            foreach ($name in 'Guid', 'ExternalDirectoryObjectId', 'PrimarySmtpAddress', 'WindowsLiveID') {
                $property = $recipients[0].PSObject.Properties[$name]
                if ($null -ne $property -and -not [string]::IsNullOrEmpty([string]$property.Value)) {
                    $identifiers[$name] = [string]$property.Value
                }
            }
            return $identifiers
        }
        catch {
            if ($_.Exception.Message -match 'couldn''t be found|not found|does not exist') {
                return $null
            }
            throw
        }
    } -Force

    return $adapter
}
