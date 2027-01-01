Set-StrictMode -Version Latest

# Runs the provider with the real adapter. Only the Exchange Online cmdlets are replaced.
# These tests check the calls of the adapter and its handling of errors, not how Exchange Online behaves.

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\_testHelpers.ps1')
    Import-IdleTestModule

    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module (Join-Path -Path $repoRoot -ChildPath 'src' 'IdLE.Provider.ExchangeOnline' 'IdLE.Provider.ExchangeOnline.psm1') -Force

    InModuleScope 'IdLE.Provider.ExchangeOnline' {
        # A parameter or value that is not declared here fails. All of them exist in the documentation of the cmdlets.
        function script:Get-Mailbox { [CmdletBinding()] param($Identity) }
        function script:Set-Mailbox { [CmdletBinding()] param($Identity, [ValidateSet('Regular', 'Room', 'Equipment', 'Shared')] $Type, $GrantSendOnBehalfTo) }
        function script:Get-MailboxAutoReplyConfiguration { [CmdletBinding()] param($Identity) }
        function script:Set-MailboxAutoReplyConfiguration {
            [CmdletBinding()]
            param(
                $Identity,
                [ValidateSet('Enabled', 'Disabled', 'Scheduled')] $AutoReplyState,
                [datetime] $StartTime,
                [datetime] $EndTime,
                $InternalMessage,
                $ExternalMessage,
                [ValidateSet('None', 'Known', 'All')] $ExternalAudience
            )
        }
        function script:Get-Recipient { [CmdletBinding()] param($Identity, $ResultSize) }
        function script:Get-MailboxPermission { [CmdletBinding()] param($Identity) }
        function script:Add-MailboxPermission { [CmdletBinding()] param($Identity, $User, $AccessRights, $Confirm) }
        function script:Remove-MailboxPermission { [CmdletBinding()] param($Identity, $User, $AccessRights, $Confirm) }
        function script:Get-RecipientPermission { [CmdletBinding()] param($Identity) }
        function script:Add-RecipientPermission { [CmdletBinding()] param($Identity, $Trustee, $AccessRights, $Confirm) }
        function script:Remove-RecipientPermission { [CmdletBinding()] param($Identity, $Trustee, $AccessRights, $Confirm) }
    }

    $script:Commands = @(
        'Get-Mailbox', 'Set-Mailbox', 'Get-MailboxAutoReplyConfiguration', 'Set-MailboxAutoReplyConfiguration'
        'Get-Recipient', 'Get-MailboxPermission', 'Add-MailboxPermission', 'Remove-MailboxPermission'
        'Get-RecipientPermission', 'Add-RecipientPermission', 'Remove-RecipientPermission'
    )

    function Get-TestError {
        param([scriptblock] $Action)

        try { $null = & $Action } catch { return $_.Exception }
        return $null
    }

    function Test-TransientError {
        param([System.Exception] $Exception)

        & (Get-Module -Name 'IdLE.Core') { param($e) Test-IdleTransientError -Exception $e } $Exception
    }

    # Returns the parameters of a call as text, e.g. 'Type=Shared'.
    function Get-TestCall {
        param([string] $Command)

        foreach ($call in @($script:Calls | Where-Object { $_.Command -eq $Command })) {
            @($call.Parameters.Keys | Where-Object { $_ -ne 'ErrorAction' } | Sort-Object | ForEach-Object {
                    '{0}={1}' -f $_, (@($call.Parameters[$_]) -join ',')
                }) -join ';'
        }
    }
}

AfterAll {
    $commands = $script:Commands
    InModuleScope 'IdLE.Provider.ExchangeOnline' -Parameters @{ Commands = $commands } {
        param($Commands)
        $Commands | ForEach-Object { Remove-Item -Path "Function:\$_" }
    }
}

Describe 'Exchange Online provider with the real adapter' {
    BeforeEach {
        $script:Calls = [System.Collections.Generic.List[object]]::new()
        $script:FailOn = $null
        $script:Failure = $null

        # What the Get cmdlets return.
        $script:Data = @{
            'Get-Mailbox'                       = [pscustomobject]@{
                Identity             = 'Ann'
                PrimarySmtpAddress   = 'ann@contoso.com'
                UserPrincipalName    = 'ann@contoso.com'
                DisplayName          = 'Ann'
                RecipientType        = 'UserMailbox'
                RecipientTypeDetails = 'UserMailbox'
                Guid                 = [guid]'11111111-1111-4111-8111-111111111111'
                GrantSendOnBehalfTo  = @('old@contoso.com')
            }
            'Get-MailboxAutoReplyConfiguration' = [pscustomobject]@{
                Identity                        = 'Ann'
                AutoReplyState                  = 'Disabled'
                StartTime                       = [datetime]'2026-01-01'
                EndTime                         = [datetime]'2026-01-02'
                InternalMessage                 = $null
                ExternalMessage                 = $null
                ExternalAudience                = 'All'
                CreateOOFEvent                  = $false
                OOFEventSubject                 = $null
                DeclineAllEventsForScheduledOOF = $false
            }
            'Get-MailboxPermission'             = @(
                [pscustomobject]@{ User = 'NT AUTHORITY\SELF'; AccessRights = @('FullAccess', 'ReadPermission'); IsInherited = $false; Deny = $false }
                [pscustomobject]@{ User = 'S-1-5-21-1'; AccessRights = @('FullAccess'); IsInherited = $false; Deny = $false }
                [pscustomobject]@{ User = 'inherited@contoso.com'; AccessRights = @('FullAccess'); IsInherited = $true; Deny = $false }
                [pscustomobject]@{ User = 'reader@contoso.com'; AccessRights = @('ReadPermission'); IsInherited = $false; Deny = $false }
                [pscustomobject]@{ User = 'Old@contoso.com'; AccessRights = @('FullAccess'); IsInherited = $false; Deny = $false }
                [pscustomobject]@{ User = 'Old Group'; AccessRights = @('FullAccess'); IsInherited = $false; Deny = $false }
                [pscustomobject]@{ User = 'denied@contoso.com'; AccessRights = @('FullAccess'); IsInherited = $false; Deny = $true }
            )
            'Get-RecipientPermission'           = @(
                [pscustomobject]@{ Trustee = 'NT AUTHORITY\SELF'; AccessControlType = 'Allow'; AccessRights = @('SendAs'); IsInherited = $false }
                [pscustomobject]@{ Trustee = 'Old@contoso.com'; AccessControlType = 'Allow'; AccessRights = @('SendAs'); IsInherited = $false }
                [pscustomobject]@{ Trustee = 'aaaaaaaa-0000-4000-8000-000000000002'; AccessControlType = 'Allow'; AccessRights = @('SendAs'); IsInherited = $false }
                [pscustomobject]@{ Trustee = 'denied@contoso.com'; AccessControlType = 'Deny'; AccessRights = @('SendAs'); IsInherited = $false }
            )
        }

        # Recipients that Get-Recipient knows. A recipient is found by each of its values.
        $script:Recipients = @(
            @{ Name = 'aaaaaaaa-0000-4000-8000-000000000001'; ExternalDirectoryObjectId = 'aaaaaaaa-0000-4000-8000-000000000001'; Guid = 'bbbbbbbb-0000-4000-8000-000000000001'; PrimarySmtpAddress = 'old@contoso.com'; WindowsLiveID = 'old.upn@contoso.com' }
            @{ Name = 'Old Group'; ExternalDirectoryObjectId = 'aaaaaaaa-0000-4000-8000-000000000002'; Guid = 'bbbbbbbb-0000-4000-8000-000000000002'; PrimarySmtpAddress = 'group@contoso.com'; WindowsLiveID = '' }
            @{ Name = 'New'; ExternalDirectoryObjectId = 'aaaaaaaa-0000-4000-8000-000000000003'; Guid = 'bbbbbbbb-0000-4000-8000-000000000003'; PrimarySmtpAddress = 'new@contoso.com'; WindowsLiveID = 'new@contoso.com' }
        )

        Mock -ModuleName 'IdLE.Provider.ExchangeOnline' -CommandName Test-IdleExchangeOnlinePrerequisites -MockWith {
            [pscustomobject]@{ IsHealthy = $true; MissingRequired = @(); MissingOptional = @(); Notes = @() }
        }
        foreach ($cmdlet in $script:Commands) {
            $mock = {
                $script:Calls.Add([pscustomobject]@{ Command = '{0}'; Parameters = @{} + $PesterBoundParameters })
                if ($script:FailOn -eq '{0}') { throw $script:Failure }
                $script:Data['{0}']
            }.ToString().Replace('{0}', $cmdlet)
            Mock -ModuleName 'IdLE.Provider.ExchangeOnline' -CommandName $cmdlet -MockWith ([scriptblock]::Create($mock))
        }

        Mock -ModuleName 'IdLE.Provider.ExchangeOnline' -CommandName Get-Recipient -MockWith {
            $script:Calls.Add([pscustomobject]@{ Command = 'Get-Recipient'; Parameters = @{} + $PesterBoundParameters })
            if ($script:FailOn -eq 'Get-Recipient') { throw $script:Failure }
            $found = @($script:Recipients | Where-Object { $_.Values -contains $Identity })
            # Exchange Online can return all recipients for an identity that does not exist.
            if ($found.Count -eq 0) { $found = @($script:Recipients | Select-Object -First $ResultSize) }
            $found | ForEach-Object { [pscustomobject]$_ }
        }

        $script:Provider = New-IdleExchangeOnlineProvider
    }

    It 'reads a mailbox' {
        $mailbox = $script:Provider.GetMailbox('ann', $null)

        $mailbox.PrimarySmtpAddress | Should -Be 'ann@contoso.com'
        $mailbox.Type | Should -Be 'User'
        $mailbox.Guid | Should -Be '11111111-1111-4111-8111-111111111111'
        Get-TestCall -Command 'Get-Mailbox' | Should -Be 'Identity=ann'
    }

    It 'converts the mailbox to <Desired> with -Type <Expected>' -ForEach @(
        @{ Current = 'SharedMailbox'; Desired = 'User'; Expected = 'Regular' }
        @{ Current = 'UserMailbox'; Desired = 'Shared'; Expected = 'Shared' }
        @{ Current = 'UserMailbox'; Desired = 'Room'; Expected = 'Room' }
        @{ Current = 'UserMailbox'; Desired = 'Equipment'; Expected = 'Equipment' }
    ) {
        $script:Data['Get-Mailbox'].RecipientTypeDetails = $Current

        $result = $script:Provider.EnsureMailboxType('ann', $Desired, $null)

        $result.Changed | Should -BeTrue
        Get-TestCall -Command 'Set-Mailbox' | Should -Be "Identity=ann@contoso.com;Type=$Expected"
    }

    It 'sets a scheduled auto-reply' {
        $config = @{
            Mode             = 'Scheduled'
            Start            = '2026-03-01T08:00:00'
            End              = '2026-03-31T18:00:00'
            InternalMessage  = 'in'
            ExternalMessage  = 'out'
            ExternalAudience = 'Known'
        }

        $script:Provider.EnsureOutOfOffice('ann', $config, $null).Changed | Should -BeTrue

        $parameters = @($script:Calls | Where-Object { $_.Command -eq 'Set-MailboxAutoReplyConfiguration' })[0].Parameters
        $parameters.Identity | Should -Be 'ann@contoso.com'
        $parameters.AutoReplyState | Should -Be 'Scheduled'
        $parameters.StartTime | Should -Be ([datetime]'2026-03-01T08:00:00')
        $parameters.EndTime | Should -Be ([datetime]'2026-03-31T18:00:00')
        $parameters.InternalMessage | Should -Be 'in'
        $parameters.ExternalMessage | Should -Be 'out'
        $parameters.ExternalAudience | Should -Be 'Known'
    }

    It 'sets only the configured auto-reply values' {
        $script:Data['Get-MailboxAutoReplyConfiguration'].AutoReplyState = 'Enabled'

        $script:Provider.EnsureOutOfOffice('ann', @{ Mode = 'Disabled' }, $null).Changed | Should -BeTrue

        Get-TestCall -Command 'Set-MailboxAutoReplyConfiguration' | Should -Be 'AutoReplyState=Disabled;Identity=ann@contoso.com'
    }

    It 'changes <Right> of <User> (<Ensure>) with <Command>' -ForEach @(
        @{ Right = 'FullAccess'; User = 'new@contoso.com'; Ensure = 'Present'; Command = 'Add-MailboxPermission'; Expected = 'AccessRights=FullAccess;Confirm=False;Identity=ann@contoso.com;User=new@contoso.com' }
        @{ Right = 'FullAccess'; User = 'inherited@contoso.com'; Ensure = 'Present'; Command = 'Add-MailboxPermission'; Expected = 'AccessRights=FullAccess;Confirm=False;Identity=ann@contoso.com;User=inherited@contoso.com' }
        @{ Right = 'FullAccess'; User = 'reader@contoso.com'; Ensure = 'Present'; Command = 'Add-MailboxPermission'; Expected = 'AccessRights=FullAccess;Confirm=False;Identity=ann@contoso.com;User=reader@contoso.com' }
        @{ Right = 'FullAccess'; User = 'old@contoso.com'; Ensure = 'Absent'; Command = 'Remove-MailboxPermission'; Expected = 'AccessRights=FullAccess;Confirm=False;Identity=ann@contoso.com;User=old@contoso.com' }
        @{ Right = 'SendAs'; User = 'new@contoso.com'; Ensure = 'Present'; Command = 'Add-RecipientPermission'; Expected = 'AccessRights=SendAs;Confirm=False;Identity=ann@contoso.com;Trustee=new@contoso.com' }
        @{ Right = 'SendAs'; User = 'old@contoso.com'; Ensure = 'Absent'; Command = 'Remove-RecipientPermission'; Expected = 'AccessRights=SendAs;Confirm=False;Identity=ann@contoso.com;Trustee=old@contoso.com' }
        @{ Right = 'FullAccess'; User = 'group@contoso.com'; Ensure = 'Absent'; Command = 'Remove-MailboxPermission'; Expected = 'AccessRights=FullAccess;Confirm=False;Identity=ann@contoso.com;User=group@contoso.com' }
        @{ Right = 'SendAs'; User = 'group@contoso.com'; Ensure = 'Absent'; Command = 'Remove-RecipientPermission'; Expected = 'AccessRights=SendAs;Confirm=False;Identity=ann@contoso.com;Trustee=group@contoso.com' }
        @{ Right = 'FullAccess'; User = 'denied@contoso.com'; Ensure = 'Present'; Command = 'Add-MailboxPermission'; Expected = 'AccessRights=FullAccess;Confirm=False;Identity=ann@contoso.com;User=denied@contoso.com' }
        @{ Right = 'SendAs'; User = 'denied@contoso.com'; Ensure = 'Present'; Command = 'Add-RecipientPermission'; Expected = 'AccessRights=SendAs;Confirm=False;Identity=ann@contoso.com;Trustee=denied@contoso.com' }
    ) {
        $permission = @{ AssignedUser = $User; Right = $Right; Ensure = $Ensure }

        $script:Provider.EnsureMailboxPermissions('ann', @($permission), $null).Changed | Should -BeTrue

        Get-TestCall -Command $Command | Should -Be $Expected
        @($script:Calls | Where-Object { $_.Command -match '^(Add|Remove|Set)-' }).Count | Should -Be 1
    }

    It 'returns only its result if a command has an output' {
        foreach ($command in 'Set-Mailbox', 'Add-MailboxPermission', 'Add-RecipientPermission', 'Set-MailboxAutoReplyConfiguration') {
            $script:Data[$command] = [pscustomobject]@{ Identity = 'Ann' }
        }
        $permissions = foreach ($right in 'FullAccess', 'SendAs', 'SendOnBehalf') { @{ AssignedUser = 'new@contoso.com'; Right = $right; Ensure = 'Present' } }

        @($script:Provider.EnsureMailboxPermissions('ann', $permissions, $null)).Changed | Should -Be @($true)
        @($script:Provider.EnsureMailboxType('ann', 'Shared', $null)).Changed | Should -Be @($true)
        @($script:Provider.EnsureOutOfOffice('ann', @{ Mode = 'Enabled' }, $null)).Changed | Should -Be @($true)
    }

    It 'checks the connection and reads the mailbox once in <Method>' -ForEach @(
        @{ Method = 'GetMailbox'; Arguments = @() }
        @{ Method = 'EnsureMailboxType'; Arguments = @('Shared') }
        @{ Method = 'GetOutOfOffice'; Arguments = @() }
        @{ Method = 'EnsureOutOfOffice'; Arguments = @(@{ Mode = 'Enabled' }) }
        @{ Method = 'EnsureMailboxPermissions'; Arguments = @(, @(@{ AssignedUser = 'new@contoso.com'; Right = 'SendOnBehalf'; Ensure = 'Present' })) }
    ) {
        $null = $script:Provider.$Method.Invoke(@('ann') + $Arguments + $null)

        @($script:Calls | Where-Object { $_.Command -eq 'Get-Mailbox' }).Count | Should -Be 1
        # The other call is from New-IdleExchangeOnlineProvider.
        Should -Invoke -ModuleName 'IdLE.Provider.ExchangeOnline' -CommandName Test-IdleExchangeOnlinePrerequisites -Times 2 -Exactly
    }

    It 'does not change <Right> of <User> (<Ensure>)' -ForEach @(
        @{ Right = 'FullAccess'; User = 'old@contoso.com'; Ensure = 'Present' }
        @{ Right = 'FullAccess'; User = 'new@contoso.com'; Ensure = 'Absent' }
        @{ Right = 'SendAs'; User = 'old@contoso.com'; Ensure = 'Present' }
        @{ Right = 'SendAs'; User = 'new@contoso.com'; Ensure = 'Absent' }
        @{ Right = 'FullAccess'; User = 'group@contoso.com'; Ensure = 'Present' }
        @{ Right = 'SendAs'; User = 'group@contoso.com'; Ensure = 'Present' }
        @{ Right = 'FullAccess'; User = 'denied@contoso.com'; Ensure = 'Absent' }
    ) {
        $permission = @{ AssignedUser = $User; Right = $Right; Ensure = $Ensure }

        $script:Provider.EnsureMailboxPermissions('ann', @($permission), $null).Changed | Should -BeFalse

        @($script:Calls | Where-Object { $_.Command -match '^(Add|Remove|Set)-' }).Count | Should -Be 0
    }

    It 'finds a SendOnBehalf delegate that is returned as <Form>' -ForEach @(
        @{ Form = 'address'; Entry = 'Old@contoso.com' }
        @{ Form = 'object ID'; Entry = 'aaaaaaaa-0000-4000-8000-000000000001' }
        @{ Form = 'Exchange GUID'; Entry = 'bbbbbbbb-0000-4000-8000-000000000001' }
    ) {
        $script:Data['Get-Mailbox'].GrantSendOnBehalfTo = @('Old Group', $Entry)

        foreach ($user in 'old@contoso.com', 'old.upn@contoso.com') {
            $script:Calls.Clear()
            $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = $user; Right = 'SendOnBehalf'; Ensure = 'Present' }), $null).Changed | Should -BeFalse
            @($script:Calls | Where-Object { $_.Command -eq 'Set-Mailbox' }).Count | Should -Be 0

            $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = $user; Right = 'SendOnBehalf'; Ensure = 'Absent' }), $null).Changed | Should -BeTrue
            $change = @($script:Calls | Where-Object { $_.Command -eq 'Set-Mailbox' })[0].Parameters.GrantSendOnBehalfTo
            $change.Keys | Should -Be @('Remove')
            $change.Remove | Should -Be @($user)
        }
    }

    It 'adds and removes SendOnBehalf delegates in one call and keeps the others' {
        $script:Data['Get-Mailbox'].GrantSendOnBehalfTo = @('Old Group', 'old@contoso.com')

        $script:Provider.EnsureMailboxPermissions('ann', @(
                @{ AssignedUser = 'new@contoso.com'; Right = 'SendOnBehalf'; Ensure = 'Present' }
                @{ AssignedUser = 'old@contoso.com'; Right = 'SendOnBehalf'; Ensure = 'Absent' }
            ), $null).Changed | Should -BeTrue

        $setCalls = @($script:Calls | Where-Object { $_.Command -eq 'Set-Mailbox' })
        $setCalls.Count | Should -Be 1
        $setCalls[0].Parameters.GrantSendOnBehalfTo.Add | Should -Be @('new@contoso.com')
        $setCalls[0].Parameters.GrantSendOnBehalfTo.Remove | Should -Be @('old@contoso.com')
    }

    It 'does not resolve delegates if the text matches' {
        $null = $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'old@contoso.com'; Right = 'FullAccess'; Ensure = 'Present' }), $null)

        @($script:Calls | Where-Object { $_.Command -eq 'Get-Recipient' }).Count | Should -Be 0
    }

    It 'reports a delegate that cannot be resolved once and keeps it' {
        $script:Data['Get-Mailbox'].GrantSendOnBehalfTo = @('Deleted User')
        $events = [System.Collections.Generic.List[object]]::new()
        $sink = [pscustomobject]@{ Events = $events }
        $sink | Add-Member -MemberType ScriptMethod -Name WriteEvent -Value {
            param($Type, $Message, $StepName, $Data, $Level)
            $this.Events.Add([pscustomobject]@{ Type = $Type; Data = $Data; Level = $Level })
        }
        $script:Provider.EventSink = $sink

        $script:Provider.EnsureMailboxPermissions('ann', @(
                @{ AssignedUser = 'old@contoso.com'; Right = 'SendOnBehalf'; Ensure = 'Absent' }
                @{ AssignedUser = 'new@contoso.com'; Right = 'SendOnBehalf'; Ensure = 'Absent' }
            ), $null).Changed | Should -BeFalse

        $warnings = @($events | Where-Object { $_.Type -eq 'IdLE.Provider.ExchangeOnline.DelegateNotResolved' })
        $warnings.Count | Should -Be 1
        $warnings[0].Level | Should -Be 'Warning'
        $warnings[0].Data.Delegate | Should -Be 'deleted user'
        @($script:Calls | Where-Object { $_.Command -eq 'Set-Mailbox' }).Count | Should -Be 0
    }

    It 'treats a mailbox that is not found as missing' {
        $script:FailOn = 'Get-Mailbox'
        $script:Failure = "The operation couldn't be performed because object 'ann' couldn't be found on 'DC01.PROD.OUTLOOK.COM'."

        $exception = Get-TestError -Action { $script:Provider.GetMailbox('ann', $null) }

        $exception.GetBaseException().Message | Should -Be "Mailbox 'ann' not found."
    }

    # Exchange Online also reports "not found" if the account has no permission. An empty list would mean that the
    # delegate has no access, and the step would report success.
    It 'fails if <Command> reports that the mailbox is not found' -ForEach @(
        @{ Command = 'Get-MailboxPermission'; Right = 'FullAccess' }
        @{ Command = 'Get-RecipientPermission'; Right = 'SendAs' }
    ) {
        $script:FailOn = $Command
        $script:Failure = "The operation couldn't be performed because object 'ann' couldn't be found on 'DC01.PROD.OUTLOOK.COM'."

        $exception = Get-TestError -Action { $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'old@contoso.com'; Right = $Right; Ensure = 'Absent' }), $null) }

        $exception.Message | Should -BeLike "*'$Command' failed*couldn't be found*"
    }

    It 'reports an error of <Command> and changes nothing after it' -ForEach @(
        @{ Command = 'Get-Mailbox'; Action = { $script:Provider.GetMailbox('ann', $null) } }
        @{ Command = 'Set-Mailbox'; Action = { $script:Provider.EnsureMailboxType('ann', 'Shared', $null) } }
        @{ Command = 'Get-MailboxAutoReplyConfiguration'; Action = { $script:Provider.EnsureOutOfOffice('ann', @{ Mode = 'Enabled' }, $null) } }
        @{ Command = 'Set-MailboxAutoReplyConfiguration'; Action = { $script:Provider.EnsureOutOfOffice('ann', @{ Mode = 'Enabled' }, $null) } }
        @{ Command = 'Get-MailboxPermission'; Action = { $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'new@contoso.com'; Right = 'FullAccess'; Ensure = 'Present' }), $null) } }
        @{ Command = 'Add-MailboxPermission'; Action = { $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'new@contoso.com'; Right = 'FullAccess'; Ensure = 'Present' }), $null) } }
        @{ Command = 'Remove-MailboxPermission'; Action = { $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'old@contoso.com'; Right = 'FullAccess'; Ensure = 'Absent' }), $null) } }
        @{ Command = 'Get-Recipient'; Action = { $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'new@contoso.com'; Right = 'SendOnBehalf'; Ensure = 'Present' }), $null) } }
        @{ Command = 'Get-RecipientPermission'; Action = { $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'new@contoso.com'; Right = 'SendAs'; Ensure = 'Present' }), $null) } }
        @{ Command = 'Add-RecipientPermission'; Action = { $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'new@contoso.com'; Right = 'SendAs'; Ensure = 'Present' }), $null) } }
        @{ Command = 'Remove-RecipientPermission'; Action = { $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'old@contoso.com'; Right = 'SendAs'; Ensure = 'Absent' }), $null) } }
    ) {
        $script:FailOn = $Command
        foreach ($case in @(
                @{ Message = 'The server is throttling requests.'; Transient = $true }
                @{ Message = 'A server side error has occurred because of which the operation could not be completed.'; Transient = $true }
                @{ Message = 'Access is denied. Bearer abc.def'; Transient = $false }
            )) {
            $script:Calls.Clear()
            $script:Failure = $case.Message

            $exception = Get-TestError -Action $Action

            $exception | Should -Not -BeNullOrEmpty
            Test-TransientError -Exception $exception | Should -Be $case.Transient
            $exception.Message | Should -BeLike "*'$Command' failed*"
            $exception.Message | Should -Not -BeLike '*abc.def*'
            $script:Calls[-1].Command | Should -Be $Command
        }
    }
}
