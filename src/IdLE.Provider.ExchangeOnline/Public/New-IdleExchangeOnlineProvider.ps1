function New-IdleExchangeOnlineProvider {
    <#
    .SYNOPSIS
    Creates an Exchange Online mailbox provider for IdLE.

    .DESCRIPTION
    This provider integrates with Exchange Online for mailbox lifecycle management operations.
    It supports mailbox reporting, type conversions, and Out of Office configuration management.

    The provider implements the mailbox-specific provider contract used by IdLE.Steps.Mailbox.

    Identity addressing:
    - UserPrincipalName (UPN) - preferred
    - Primary SMTP address (email)
    - Mailbox GUID (for deterministic operations)

    The canonical identity key for all outputs is the primary SMTP address.

    Authentication:
    An AuthSessionBroker in Providers is required. The auth session is an object with AccessToken, and Organization
    or UserPrincipalName. The provider opens its own connection for each session, so every step runs with the
    permissions of its session. With the session type 'HostProcess', the provider uses the connection that the host
    opened with Connect-ExchangeOnline.

    Prerequisites:
    - ExchangeOnlineManagement PowerShell module must be installed
    - App-only authentication with -CertificateThumbprint works only on Windows. Use -CertificateFilePath on other platforms.
    - With the session type 'HostProcess': an open connection before the provider is used

    .PARAMETER Adapter
    Internal parameter for dependency injection during testing. Allows unit tests to inject
    a fake adapter without requiring a real Exchange Online environment.

    .EXAMPLE
    # The host has an access token for https://outlook.office365.com/.default
    $session = [pscustomobject]@{ AccessToken = $token; Organization = 'example.onmicrosoft.com' }
    $plan = New-IdlePlan -WorkflowPath './workflow.psd1' -Request $request -Providers @{
        ExchangeOnline = New-IdleExchangeOnlineProvider
        AuthSessionBroker = New-IdleAuthSession -DefaultAuthSession $session -AuthSessionType 'OAuth'
    }

    .EXAMPLE
    # Use the connection of the host, for example with a certificate
    Connect-ExchangeOnline -CertificateThumbprint $thumbprint -AppId $appId -Organization 'example.onmicrosoft.com'
    $plan = New-IdlePlan -WorkflowPath './workflow.psd1' -Request $request -Providers @{
        ExchangeOnline = New-IdleExchangeOnlineProvider
        AuthSessionBroker = New-IdleAuthSession -AuthSessionType 'HostProcess'
    }

    .OUTPUTS
    PSCustomObject with IdLE mailbox provider contract methods

    .NOTES
    Requires Exchange Online Management module and appropriate permissions:
    - Exchange.ManageAsApp (app-only)
    - Exchange Administrator or Global Administrator role (delegated)
    - Required role: Mail Recipients (manage mailboxes)

    See the IdLE provider documentation for detailed setup.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $Adapter
    )

    # The connection is checked at the first operation: only the auth session tells if the host must open it.
    $prerequisites = Test-IdleExchangeOnlinePrerequisites -SkipConnection
    foreach ($missing in $prerequisites.MissingRequired) {
        Write-Warning "ExchangeOnline provider prerequisite check: Required component '$missing' is not available."
    }
    foreach ($note in $prerequisites.Notes) {
        Write-Warning "ExchangeOnline provider prerequisite check: $note"
    }

    if ($null -eq $Adapter) {
        $Adapter = New-IdleExchangeOnlineAdapter
    }

    $provider = [pscustomobject]@{
        PSTypeName = 'IdLE.Provider.ExchangeOnlineProvider'
        Name       = 'ExchangeOnlineProvider'
        Adapter    = $Adapter
        EventSink  = $null
    }

    # Every method calls Adapter.Connect once and uses this connection for all commands. No method calls another one.

    $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value {
        return @(
            'IdLE.Mailbox.Info.Read'
            'IdLE.Mailbox.Type.Ensure'
            'IdLE.Mailbox.OutOfOffice.Ensure'
            'IdLE.Mailbox.Permissions.Ensure'
        )
    }

    $provider | Add-Member -MemberType ScriptMethod -Name GetMailbox -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $mailbox = Get-IdleExchangeOnlineMailbox -Adapter $this.Adapter.Connect($AuthSession) -IdentityKey $IdentityKey

        return [pscustomobject]@{
            PSTypeName           = 'IdLE.Mailbox'
            IdentityKey          = [string]$mailbox.PrimarySmtpAddress
            PrimarySmtpAddress   = [string]$mailbox.PrimarySmtpAddress
            UserPrincipalName    = [string]$mailbox.UserPrincipalName
            DisplayName          = [string]$mailbox.DisplayName
            Type                 = Get-IdleExchangeOnlineMailboxType -Mailbox $mailbox
            RecipientType        = [string]$mailbox.RecipientType
            RecipientTypeDetails = [string]$mailbox.RecipientTypeDetails
            Guid                 = [string]$mailbox.Guid
        }
    }

    $provider | Add-Member -MemberType ScriptMethod -Name EnsureMailboxType -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter(Mandatory)]
            [ValidateSet('User', 'Shared', 'Room', 'Equipment')]
            [string] $DesiredType,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $exchange = $this.Adapter.Connect($AuthSession)
        $mailbox = Get-IdleExchangeOnlineMailbox -Adapter $exchange -IdentityKey $IdentityKey
        $address = [string]$mailbox.PrimarySmtpAddress

        $changed = (Get-IdleExchangeOnlineMailboxType -Mailbox $mailbox) -ne $DesiredType
        if ($changed) {
            $type = if ($DesiredType -eq 'User') { 'Regular' } else { $DesiredType }
            $null = $exchange.Invoke('Set-Mailbox', @{ Identity = $address; Type = $type })
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'EnsureMailboxType'
            IdentityKey = $address
            Changed     = $changed
            Type        = $DesiredType
        }
    }

    $provider | Add-Member -MemberType ScriptMethod -Name GetOutOfOffice -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $exchange = $this.Adapter.Connect($AuthSession)
        $mailbox = Get-IdleExchangeOnlineMailbox -Adapter $exchange -IdentityKey $IdentityKey
        return Get-IdleExchangeOnlineOutOfOffice -Adapter $exchange -Mailbox $mailbox
    }

    $provider | Add-Member -MemberType ScriptMethod -Name EnsureOutOfOffice -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [hashtable] $Config,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        if (-not $Config.ContainsKey('Mode')) {
            throw "OutOfOffice Config must contain 'Mode' key (Disabled, Enabled, or Scheduled)."
        }
        $mode = $Config['Mode']
        if ($mode -notin @('Disabled', 'Enabled', 'Scheduled')) {
            throw "OutOfOffice Config Mode must be 'Disabled', 'Enabled', or 'Scheduled'. Got: $mode"
        }
        if ($mode -eq 'Scheduled' -and (-not $Config.ContainsKey('Start') -or -not $Config.ContainsKey('End'))) {
            throw "OutOfOffice Config Mode 'Scheduled' requires 'Start' and 'End' keys."
        }

        $exchange = $this.Adapter.Connect($AuthSession)
        $mailbox = Get-IdleExchangeOnlineMailbox -Adapter $exchange -IdentityKey $IdentityKey
        $current = Get-IdleExchangeOnlineOutOfOffice -Adapter $exchange -Mailbox $mailbox

        $changed = $current.Mode -ne $mode
        if ($Config.ContainsKey('ExternalAudience') -and $current.ExternalAudience -ne $Config['ExternalAudience']) {
            $changed = $true
        }
        foreach ($name in 'InternalMessage', 'ExternalMessage') {
            if (-not $Config.ContainsKey($name)) { continue }
            # Exchange Online changes a text when it stores it. Not -ne, because it treats a non-breaking space like a space.
            $stored = Format-IdleExchangeOnlineAutoReplyMessage -Message $current.$name
            $desired = Format-IdleExchangeOnlineAutoReplyMessage -Message $Config[$name]
            if (-not $stored.Equals($desired, [System.StringComparison]::OrdinalIgnoreCase)) {
                $changed = $true
            }
        }
        if ($mode -eq 'Scheduled') {
            foreach ($name in 'Start', 'End') {
                # Exchange Online can round the time.
                if ([Math]::Abs(($current.$name - [datetime]$Config[$name]).TotalSeconds) -gt 60) {
                    $changed = $true
                }
            }
        }

        if ($changed) {
            $parameters = @{ Identity = $current.IdentityKey; AutoReplyState = $mode }
            foreach ($name in 'InternalMessage', 'ExternalMessage', 'ExternalAudience') {
                if ($Config.ContainsKey($name)) { $parameters[$name] = $Config[$name] }
            }
            foreach ($name in 'Start', 'End') {
                if ($Config.ContainsKey($name)) { $parameters["${name}Time"] = $Config[$name] }
            }
            $null = $exchange.Invoke('Set-MailboxAutoReplyConfiguration', $parameters)
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'EnsureOutOfOffice'
            IdentityKey = $current.IdentityKey
            Changed     = $changed
        }
    }

    $provider | Add-Member -MemberType ScriptMethod -Name EnsureMailboxPermissions -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object[]] $Permissions,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $events = $this.EventSink
        if ($null -eq $events) {
            $events = [pscustomobject]@{} | Add-Member -MemberType ScriptMethod -Name WriteEvent -Value { } -PassThru
        }

        $exchange = $this.Adapter.Connect($AuthSession)
        $mailbox = Get-IdleExchangeOnlineMailbox -Adapter $exchange -IdentityKey $IdentityKey
        $address = [string]$mailbox.PrimarySmtpAddress

        $changed = $false
        $recipientCache = @{}

        foreach ($right in 'FullAccess', 'SendAs', 'SendOnBehalf') {
            $entries = @($Permissions | Where-Object { $_.Right -eq $right })
            if ($entries.Count -eq 0) { continue }

            $delegates = @(Get-IdleExchangeOnlineDelegate -Adapter $exchange -Mailbox $mailbox -Right $right)
            $null = $events.WriteEvent(
                'IdLE.Provider.ExchangeOnline.PermissionsEvaluated',
                "$right current state evaluated for '$address'",
                'EnsureMailboxPermissions',
                @{ MailboxSmtp = $address; Right = $right; CurrentUsers = $delegates }
            )

            $reported = @()
            $sendOnBehalf = @{}
            foreach ($entry in $entries) {
                $user = [string]$entry.AssignedUser
                $match = Test-IdleExchangeOnlineDelegate -Adapter $exchange -CurrentEntry $delegates -AssignedUser $user -Cache $recipientCache

                foreach ($delegate in @($match.Unresolved | Where-Object { $_ -notin $reported })) {
                    $reported += $delegate
                    $null = $events.WriteEvent(
                        'IdLE.Provider.ExchangeOnline.DelegateNotResolved',
                        "$right delegate '$delegate' of '$address' cannot be resolved and was not compared",
                        'EnsureMailboxPermissions',
                        @{ MailboxSmtp = $address; Right = $right; Delegate = $delegate },
                        'Warning'
                    )
                }

                if ($entry.Ensure -eq 'Present' -and -not $match.IsPresent) {
                    $action = 'Add'
                    $message = "Granting $right on '$address' to '$user'"
                }
                elseif ($entry.Ensure -eq 'Absent' -and $match.IsPresent) {
                    $action = 'Remove'
                    $message = "Revoking $right on '$address' from '$user'"
                }
                else {
                    continue
                }

                $changed = $true
                $null = $events.WriteEvent(
                    'IdLE.Provider.ExchangeOnline.PermissionChanging',
                    $message,
                    'EnsureMailboxPermissions',
                    @{ MailboxSmtp = $address; Right = $right; User = $user; Action = $action }
                )
                switch ($right) {
                    'FullAccess' { $null = $exchange.Invoke("$action-MailboxPermission", @{ Identity = $address; User = $user; AccessRights = $right; Confirm = $false }) }
                    'SendAs' { $null = $exchange.Invoke("$action-RecipientPermission", @{ Identity = $address; Trustee = $user; AccessRights = $right; Confirm = $false }) }
                    'SendOnBehalf' {
                        if (-not $sendOnBehalf.ContainsKey($action)) { $sendOnBehalf[$action] = @() }
                        $sendOnBehalf[$action] += $user
                    }
                }
            }

            # One command for all changes. The other delegates in the list stay.
            if ($sendOnBehalf.Count -gt 0) {
                $null = $exchange.Invoke('Set-Mailbox', @{ Identity = $address; GrantSendOnBehalfTo = $sendOnBehalf })
            }
        }

        $null = $events.WriteEvent(
            'IdLE.Provider.ExchangeOnline.PermissionsEnsured',
            "EnsureMailboxPermissions completed for '$address': Changed=$changed",
            'EnsureMailboxPermissions',
            @{ MailboxSmtp = $address; Changed = $changed }
        )

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'EnsureMailboxPermissions'
            IdentityKey = $address
            Changed     = $changed
        }
    }

    return $provider
}
