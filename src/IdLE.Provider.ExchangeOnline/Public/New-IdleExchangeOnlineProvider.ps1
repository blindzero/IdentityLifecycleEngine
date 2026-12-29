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
    $session = [pscustomobject]@{ AccessToken = $token; Organization = 'contoso.onmicrosoft.com' }
    $plan = New-IdlePlan -WorkflowPath './workflow.psd1' -Request $request -Providers @{
        ExchangeOnline = New-IdleExchangeOnlineProvider
        AuthSessionBroker = New-IdleAuthSession -DefaultAuthSession $session -AuthSessionType 'OAuth'
    }

    .EXAMPLE
    # Use the connection of the host, for example with a certificate
    Connect-ExchangeOnline -CertificateThumbprint $thumbprint -AppId $appId -Organization 'contoso.onmicrosoft.com'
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

    # Run prerequisites check at construction for early diagnostic output only.
    # The connection is checked at the first operation: only the auth session tells if the host must open it.
    Write-Verbose "Provider.ExchangeOnline.Init.Start: Checking prerequisites (ProviderName=ExchangeOnlineProvider)"
    $prereqs = Test-IdleExchangeOnlinePrerequisites -SkipConnection
    Write-Verbose "Provider.ExchangeOnline.Prerequisites.ModuleImport: ExchangeOnlineManagement module available=$(-not ($prereqs.MissingRequired -contains 'ExchangeOnlineManagement'))"
    Write-Verbose "Provider.ExchangeOnline.CommandAvailability: Get-EXOMailbox=$(-not ($prereqs.MissingRequired -contains 'Get-EXOMailbox'))"
    if (-not $prereqs.IsHealthy) {
        foreach ($missing in $prereqs.MissingRequired) {
            Write-Warning "ExchangeOnline provider prerequisite check: Required component '$missing' is not available."
        }
        foreach ($note in $prereqs.Notes) {
            Write-Warning "ExchangeOnline provider prerequisite check: $note"
        }
    }
    Write-Verbose "Provider.ExchangeOnline.Init.End: IsHealthy=$($prereqs.IsHealthy)"

    if ($null -eq $Adapter) {
        $Adapter = New-IdleExchangeOnlineAdapter
    }

    # Returns the prefix of the commands for the auth session, or $null for the connection that the host opened.
    $openConnection = {
        param(
            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $session = ConvertTo-IdleExchangeOnlineSession -AuthSession $AuthSession

        # Validate prerequisites only when using the real (default) adapter
        # Skip validation if a fake adapter is injected for tests
        # Check TypeNames collection (PSTypeName in hashtable adds to TypeNames, not as a property)
        $isRealAdapter = ($this.Adapter.PSObject.TypeNames -contains 'IdLE.ExchangeOnlineAdapter')

        if ($isRealAdapter) {
            # Re-check prerequisites on each operation so the provider can recover
            # if Connect-ExchangeOnline is called after the provider was created.
            $prereqCheck = Test-IdleExchangeOnlinePrerequisites -SkipConnection:($null -ne $session)
            if (-not $prereqCheck.IsHealthy) {
                $missingList = $prereqCheck.MissingRequired -join ', '
                $errorMsg = "ExchangeOnline provider operation cannot proceed. Required prerequisite(s) missing: $missingList"
                if ($prereqCheck.Notes.Count -gt 0) {
                    $errorMsg += "`n" + ($prereqCheck.Notes -join "`n")
                }
                throw $errorMsg
            }
        }

        if ($null -eq $session) {
            return $null
        }

        return $this.Adapter.Connect($session)
    }

    $normalizeMailboxType = {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $RecipientTypeDetails
        )

        # Map Exchange RecipientTypeDetails to simplified types
        switch -Regex ($RecipientTypeDetails) {
            '^UserMailbox$|^LinkedMailbox$|^RemoteUserMailbox$' { return 'User' }
            '^SharedMailbox$|^RemoteSharedMailbox$' { return 'Shared' }
            '^RoomMailbox$|^RemoteRoomMailbox$' { return 'Room' }
            '^EquipmentMailbox$|^RemoteEquipmentMailbox$' { return 'Equipment' }
            default { return $RecipientTypeDetails }
        }
    }

    $provider = [pscustomobject]@{
        PSTypeName = 'IdLE.Provider.ExchangeOnlineProvider'
        Name       = 'ExchangeOnlineProvider'
        Adapter    = $Adapter
        EventSink  = $null
    }

    $provider | Add-Member -MemberType ScriptMethod -Name OpenConnection -Value $openConnection -Force
    $provider | Add-Member -MemberType ScriptMethod -Name NormalizeMailboxType -Value $normalizeMailboxType -Force

    $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value {
        $caps = @(
            'IdLE.Mailbox.Info.Read'
            'IdLE.Mailbox.Type.Ensure'
            'IdLE.Mailbox.OutOfOffice.Ensure'
            'IdLE.Mailbox.Permissions.Ensure'
        )

        return $caps
    } -Force

    # GetMailbox: Retrieve mailbox details
    $provider | Add-Member -MemberType ScriptMethod -Name GetMailbox -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $connection = $this.OpenConnection($AuthSession)

        $mailbox = $this.Adapter.GetMailbox($IdentityKey, $connection)

        if ($null -eq $mailbox) {
            throw "Mailbox '$IdentityKey' not found."
        }

        # Normalize mailbox type
        $normalizedType = $this.NormalizeMailboxType($mailbox['RecipientTypeDetails'])

        # Return structured mailbox data
        return [pscustomobject]@{
            PSTypeName           = 'IdLE.Mailbox'
            IdentityKey          = [string]$mailbox['PrimarySmtpAddress']
            PrimarySmtpAddress   = [string]$mailbox['PrimarySmtpAddress']
            UserPrincipalName    = [string]$mailbox['UserPrincipalName']
            DisplayName          = [string]$mailbox['DisplayName']
            Type                 = $normalizedType
            RecipientType        = [string]$mailbox['RecipientType']
            RecipientTypeDetails = [string]$mailbox['RecipientTypeDetails']
            Guid                 = [string]$mailbox['Guid']
        }
    } -Force

    # EnsureMailboxType: Idempotent mailbox type conversion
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

        $connection = $this.OpenConnection($AuthSession)

        # Get current mailbox state
        $mailbox = $this.GetMailbox($IdentityKey, $AuthSession)
        $currentType = $mailbox.Type

        # Check idempotency
        if ($currentType -eq $DesiredType) {
            return [pscustomobject]@{
                PSTypeName  = 'IdLE.ProviderResult'
                Operation   = 'EnsureMailboxType'
                IdentityKey = $mailbox.PrimarySmtpAddress
                Changed     = $false
                Type        = $DesiredType
            }
        }

        # Perform conversion
        $this.Adapter.SetMailboxType($mailbox.PrimarySmtpAddress, $DesiredType, $connection)

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'EnsureMailboxType'
            IdentityKey = $mailbox.PrimarySmtpAddress
            Changed     = $true
            Type        = $DesiredType
        }
    } -Force

    # GetOutOfOffice: Retrieve Out of Office configuration
    $provider | Add-Member -MemberType ScriptMethod -Name GetOutOfOffice -Value {
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdentityKey,

            [Parameter()]
            [AllowNull()]
            [object] $AuthSession
        )

        $connection = $this.OpenConnection($AuthSession)

        # Verify mailbox exists first
        $mailbox = $this.GetMailbox($IdentityKey, $AuthSession)

        $config = $this.Adapter.GetMailboxAutoReplyConfiguration($mailbox.PrimarySmtpAddress, $connection)

        if ($null -eq $config) {
            throw "Out of Office configuration for mailbox '$IdentityKey' not found."
        }

        # Map AutoReplyState to simplified Mode
        $mode = switch ($config['AutoReplyState']) {
            'Disabled' { 'Disabled' }
            'Enabled' { 'Enabled' }
            'Scheduled' { 'Scheduled' }
            default { 'Disabled' }
        }

        return [pscustomobject]@{
            PSTypeName       = 'IdLE.MailboxOutOfOffice'
            IdentityKey      = $mailbox.PrimarySmtpAddress
            Mode             = $mode
            Start            = $config['StartTime']
            End              = $config['EndTime']
            InternalMessage  = $config['InternalMessage']
            ExternalMessage  = $config['ExternalMessage']
            ExternalAudience = $config['ExternalAudience']
        }
    } -Force

    # EnsureOutOfOffice: Idempotent Out of Office configuration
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

        $connection = $this.OpenConnection($AuthSession)

        # Validate Config shape
        if (-not $Config.ContainsKey('Mode')) {
            throw "OutOfOffice Config must contain 'Mode' key (Disabled, Enabled, or Scheduled)."
        }

        $mode = $Config['Mode']
        if ($mode -notin @('Disabled', 'Enabled', 'Scheduled')) {
            throw "OutOfOffice Config Mode must be 'Disabled', 'Enabled', or 'Scheduled'. Got: $mode"
        }

        if ($mode -eq 'Scheduled') {
            if (-not $Config.ContainsKey('Start') -or -not $Config.ContainsKey('End')) {
                throw "OutOfOffice Config Mode 'Scheduled' requires 'Start' and 'End' keys."
            }
        }

        # Verify mailbox exists first
        $mailbox = $this.GetMailbox($IdentityKey, $AuthSession)

        # Get current config for idempotency check
        $currentConfig = $this.GetOutOfOffice($mailbox.PrimarySmtpAddress, $AuthSession)

        # Idempotency check with message normalization for stable comparison
        # Check all fields independently to detect any configuration drift
        $changed = $false
        
        # Check mode
        if ($currentConfig.Mode -ne $mode) {
            $changed = $true
        }
        
        # Check internal message with normalization
        if ($Config.ContainsKey('InternalMessage')) {
            # Use normalization to handle server-side HTML canonicalization
            $normalizedCurrent = Format-IdleExchangeOnlineAutoReplyMessage -Message $currentConfig.InternalMessage
            $normalizedDesired = Format-IdleExchangeOnlineAutoReplyMessage -Message $Config['InternalMessage']
            if ($normalizedCurrent -ne $normalizedDesired) {
                $changed = $true
            }
        }
        
        # Check external message with normalization
        if ($Config.ContainsKey('ExternalMessage')) {
            # Use normalization to handle server-side HTML canonicalization
            $normalizedCurrent = Format-IdleExchangeOnlineAutoReplyMessage -Message $currentConfig.ExternalMessage
            $normalizedDesired = Format-IdleExchangeOnlineAutoReplyMessage -Message $Config['ExternalMessage']
            if ($normalizedCurrent -ne $normalizedDesired) {
                $changed = $true
            }
        }
        
        # Check external audience
        if ($Config.ContainsKey('ExternalAudience') -and $currentConfig.ExternalAudience -ne $Config['ExternalAudience']) {
            $changed = $true
        }
        
        # Check scheduled mode dates
        if ($mode -eq 'Scheduled') {
            # Compare dates (allow small tolerance for serialization differences)
            # Tolerance: 60 seconds to account for rounding during serialization/deserialization
            $dateComparisonToleranceSeconds = 60
            $startDiff = [Math]::Abs(($currentConfig.Start - [DateTime]$Config['Start']).TotalSeconds)
            $endDiff = [Math]::Abs(($currentConfig.End - [DateTime]$Config['End']).TotalSeconds)
            if ($startDiff -gt $dateComparisonToleranceSeconds -or $endDiff -gt $dateComparisonToleranceSeconds) {
                $changed = $true
            }
        }

        if (-not $changed) {
            return [pscustomobject]@{
                PSTypeName  = 'IdLE.ProviderResult'
                Operation   = 'EnsureOutOfOffice'
                IdentityKey = $mailbox.PrimarySmtpAddress
                Changed     = $false
            }
        }

        # Perform update
        $this.Adapter.SetMailboxAutoReplyConfiguration($mailbox.PrimarySmtpAddress, $Config, $connection)

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'EnsureOutOfOffice'
            IdentityKey = $mailbox.PrimarySmtpAddress
            Changed     = $true
        }
    } -Force

    # TestDelegate: Check if the user of a permission entry is in the current list, and report entries that cannot be resolved
    $provider | Add-Member -MemberType ScriptMethod -Name TestDelegate -Value {
        param($MailboxSmtp, [string[]] $CurrentEntries, $Permission, $Connection, $Cache, $ReportedEntries)

        $delegate = Test-IdleExchangeOnlineDelegate -Adapter $this.Adapter -CurrentEntry $CurrentEntries -AssignedUser ([string]$Permission.AssignedUser) -ConnectionPrefix $Connection -Cache $Cache

        $hasEventSink = ($this.PSObject.Properties.Name -contains 'EventSink' -and $null -ne $this.EventSink)
        foreach ($entry in $delegate.Unresolved) {
            if ($ReportedEntries.Add("$($Permission.Right)|$entry") -and $hasEventSink) {
                $null = $this.EventSink.WriteEvent(
                    'IdLE.Provider.ExchangeOnline.DelegateNotResolved',
                    "$($Permission.Right) delegate '$entry' of '$MailboxSmtp' cannot be resolved and was not compared",
                    'EnsureMailboxPermissions',
                    @{ MailboxSmtp = $MailboxSmtp; Right = [string]$Permission.Right; Delegate = $entry },
                    'Warning'
                )
            }
        }

        return $delegate.IsPresent
    } -Force

    # EnsureMailboxPermissions: Idempotent mailbox delegate permissions convergence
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

        $connection = $this.OpenConnection($AuthSession)

        # Verify mailbox exists first
        $mailbox = $this.GetMailbox($IdentityKey, $AuthSession)
        $mailboxSmtp = $mailbox.PrimarySmtpAddress

        $changed = $false

        # Helper: emit diagnostic event if EventSink is available
        $hasEventSink = ($this.PSObject.Properties.Name -contains 'EventSink' -and $null -ne $this.EventSink)

        # Resolved recipients and reported entries, shared by all rights
        $recipientCache = @{}
        $reportedEntries = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

        # --- FullAccess ---
        $desiredFullAccess = @($Permissions | Where-Object { $_.Right -eq 'FullAccess' })
        if ($desiredFullAccess.Count -gt 0) {
            $currentPerms = $this.Adapter.GetMailboxPermissions($mailboxSmtp, $connection)

            # Normalize current delegates (case-insensitive)
            $filteredFullAccessPerms = $currentPerms | Where-Object { $_.AccessRight -eq 'FullAccess' -and -not $_.IsInherited }
            $currentFullAccessUsers = @($filteredFullAccessPerms | ForEach-Object { $_.User.ToLowerInvariant() })

            if ($hasEventSink) {
                $null = $this.EventSink.WriteEvent(
                    'IdLE.Provider.ExchangeOnline.PermissionsEvaluated',
                    "FullAccess current state evaluated for '$mailboxSmtp'",
                    'EnsureMailboxPermissions',
                    @{ MailboxSmtp = $mailboxSmtp; Right = 'FullAccess'; CurrentUsers = $currentFullAccessUsers }
                )
            }

            foreach ($entry in $desiredFullAccess) {
                $isPresent = $this.TestDelegate($mailboxSmtp, $currentFullAccessUsers, $entry, $connection, $recipientCache, $reportedEntries)

                if ($entry.Ensure -eq 'Present' -and -not $isPresent) {
                    if ($hasEventSink) {
                        $null = $this.EventSink.WriteEvent(
                            'IdLE.Provider.ExchangeOnline.PermissionChanging',
                            "Granting FullAccess on '$mailboxSmtp' to '$($entry.AssignedUser)'",
                            'EnsureMailboxPermissions',
                            @{ MailboxSmtp = $mailboxSmtp; Right = 'FullAccess'; User = [string]$entry.AssignedUser; Action = 'Add' }
                        )
                    }
                    $this.Adapter.AddMailboxPermission($mailboxSmtp, [string]$entry.AssignedUser, $connection)
                    $changed = $true
                }
                elseif ($entry.Ensure -eq 'Absent' -and $isPresent) {
                    if ($hasEventSink) {
                        $null = $this.EventSink.WriteEvent(
                            'IdLE.Provider.ExchangeOnline.PermissionChanging',
                            "Revoking FullAccess on '$mailboxSmtp' from '$($entry.AssignedUser)'",
                            'EnsureMailboxPermissions',
                            @{ MailboxSmtp = $mailboxSmtp; Right = 'FullAccess'; User = [string]$entry.AssignedUser; Action = 'Remove' }
                        )
                    }
                    $this.Adapter.RemoveMailboxPermission($mailboxSmtp, [string]$entry.AssignedUser, $connection)
                    $changed = $true
                }
            }
        }

        # --- SendAs ---
        $desiredSendAs = @($Permissions | Where-Object { $_.Right -eq 'SendAs' })
        if ($desiredSendAs.Count -gt 0) {
            $currentRecipientPerms = $this.Adapter.GetRecipientPermissions($mailboxSmtp, $connection)

            $filteredSendAsPerms = $currentRecipientPerms | Where-Object { $_.AccessRight -match 'SendAs' -and -not $_.IsInherited }
            $currentSendAsTrustees = @($filteredSendAsPerms | ForEach-Object { $_.Trustee.ToLowerInvariant() })

            if ($hasEventSink) {
                $null = $this.EventSink.WriteEvent(
                    'IdLE.Provider.ExchangeOnline.PermissionsEvaluated',
                    "SendAs current state evaluated for '$mailboxSmtp'",
                    'EnsureMailboxPermissions',
                    @{ MailboxSmtp = $mailboxSmtp; Right = 'SendAs'; CurrentUsers = $currentSendAsTrustees }
                )
            }

            foreach ($entry in $desiredSendAs) {
                $isPresent = $this.TestDelegate($mailboxSmtp, $currentSendAsTrustees, $entry, $connection, $recipientCache, $reportedEntries)

                if ($entry.Ensure -eq 'Present' -and -not $isPresent) {
                    if ($hasEventSink) {
                        $null = $this.EventSink.WriteEvent(
                            'IdLE.Provider.ExchangeOnline.PermissionChanging',
                            "Granting SendAs on '$mailboxSmtp' to '$($entry.AssignedUser)'",
                            'EnsureMailboxPermissions',
                            @{ MailboxSmtp = $mailboxSmtp; Right = 'SendAs'; User = [string]$entry.AssignedUser; Action = 'Add' }
                        )
                    }
                    $this.Adapter.AddRecipientPermission($mailboxSmtp, [string]$entry.AssignedUser, $connection)
                    $changed = $true
                }
                elseif ($entry.Ensure -eq 'Absent' -and $isPresent) {
                    if ($hasEventSink) {
                        $null = $this.EventSink.WriteEvent(
                            'IdLE.Provider.ExchangeOnline.PermissionChanging',
                            "Revoking SendAs on '$mailboxSmtp' from '$($entry.AssignedUser)'",
                            'EnsureMailboxPermissions',
                            @{ MailboxSmtp = $mailboxSmtp; Right = 'SendAs'; User = [string]$entry.AssignedUser; Action = 'Remove' }
                        )
                    }
                    $this.Adapter.RemoveRecipientPermission($mailboxSmtp, [string]$entry.AssignedUser, $connection)
                    $changed = $true
                }
            }
        }

        # --- SendOnBehalf ---
        $desiredSendOnBehalf = @($Permissions | Where-Object { $_.Right -eq 'SendOnBehalf' })
        if ($desiredSendOnBehalf.Count -gt 0) {
            $currentDelegates = $this.Adapter.GetMailboxSendOnBehalf($mailboxSmtp, $connection)
            $currentDelegatesLower = @($currentDelegates | ForEach-Object { $_.ToLowerInvariant() })

            if ($hasEventSink) {
                $null = $this.EventSink.WriteEvent(
                    'IdLE.Provider.ExchangeOnline.PermissionsEvaluated',
                    "SendOnBehalf current state evaluated for '$mailboxSmtp'",
                    'EnsureMailboxPermissions',
                    @{ MailboxSmtp = $mailboxSmtp; Right = 'SendOnBehalf'; CurrentUsers = $currentDelegatesLower }
                )
            }

            $delegatesToAdd = @()
            $delegatesToRemove = @()
            foreach ($entry in $desiredSendOnBehalf) {
                $isPresent = $this.TestDelegate($mailboxSmtp, $currentDelegatesLower, $entry, $connection, $recipientCache, $reportedEntries)

                if ($entry.Ensure -eq 'Present' -and -not $isPresent) {
                    if ($hasEventSink) {
                        $null = $this.EventSink.WriteEvent(
                            'IdLE.Provider.ExchangeOnline.PermissionChanging',
                            "Granting SendOnBehalf on '$mailboxSmtp' to '$($entry.AssignedUser)'",
                            'EnsureMailboxPermissions',
                            @{ MailboxSmtp = $mailboxSmtp; Right = 'SendOnBehalf'; User = [string]$entry.AssignedUser; Action = 'Add' }
                        )
                    }
                    $delegatesToAdd += [string]$entry.AssignedUser
                }
                elseif ($entry.Ensure -eq 'Absent' -and $isPresent) {
                    if ($hasEventSink) {
                        $null = $this.EventSink.WriteEvent(
                            'IdLE.Provider.ExchangeOnline.PermissionChanging',
                            "Revoking SendOnBehalf on '$mailboxSmtp' from '$($entry.AssignedUser)'",
                            'EnsureMailboxPermissions',
                            @{ MailboxSmtp = $mailboxSmtp; Right = 'SendOnBehalf'; User = [string]$entry.AssignedUser; Action = 'Remove' }
                        )
                    }
                    $delegatesToRemove += [string]$entry.AssignedUser
                }
            }

            if ($delegatesToAdd.Count -gt 0 -or $delegatesToRemove.Count -gt 0) {
                $this.Adapter.SetMailboxSendOnBehalf($mailboxSmtp, $delegatesToAdd, $delegatesToRemove, $connection)
                $changed = $true
            }
        }

        if ($hasEventSink) {
            $null = $this.EventSink.WriteEvent(
                'IdLE.Provider.ExchangeOnline.PermissionsEnsured',
                "EnsureMailboxPermissions completed for '$mailboxSmtp': Changed=$changed",
                'EnsureMailboxPermissions',
                @{ MailboxSmtp = $mailboxSmtp; Changed = $changed }
            )
        }

        return [pscustomobject]@{
            PSTypeName  = 'IdLE.ProviderResult'
            Operation   = 'EnsureMailboxPermissions'
            IdentityKey = $mailboxSmtp
            Changed     = $changed
        }
    } -Force

    return $provider
}
