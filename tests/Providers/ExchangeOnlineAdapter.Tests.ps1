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
        function script:Get-MailboxPermission { [CmdletBinding()] param($Identity) }
        function script:Add-MailboxPermission { [CmdletBinding()] param($Identity, $User, $AccessRights) }
        function script:Remove-MailboxPermission { [CmdletBinding()] param($Identity, $User, $AccessRights, $Confirm) }
        function script:Get-RecipientPermission { [CmdletBinding()] param($Identity) }
        function script:Add-RecipientPermission { [CmdletBinding()] param($Identity, $Trustee, $AccessRights, $Confirm) }
        function script:Remove-RecipientPermission { [CmdletBinding()] param($Identity, $Trustee, $AccessRights, $Confirm) }
    }

    $script:Commands = @(
        'Get-Mailbox', 'Set-Mailbox', 'Get-MailboxAutoReplyConfiguration', 'Set-MailboxAutoReplyConfiguration'
        'Get-MailboxPermission', 'Add-MailboxPermission', 'Remove-MailboxPermission'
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
            )
            'Get-RecipientPermission'           = @(
                [pscustomobject]@{ Trustee = 'NT AUTHORITY\SELF'; AccessControlType = 'Allow'; AccessRights = @('SendAs'); IsInherited = $false }
                [pscustomobject]@{ Trustee = 'Old@contoso.com'; AccessControlType = 'Allow'; AccessRights = @('SendAs'); IsInherited = $false }
            )
        }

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
        @{ Right = 'FullAccess'; User = 'new@contoso.com'; Ensure = 'Present'; Command = 'Add-MailboxPermission'; Expected = 'AccessRights=FullAccess;Identity=ann@contoso.com;User=new@contoso.com' }
        @{ Right = 'FullAccess'; User = 'inherited@contoso.com'; Ensure = 'Present'; Command = 'Add-MailboxPermission'; Expected = 'AccessRights=FullAccess;Identity=ann@contoso.com;User=inherited@contoso.com' }
        @{ Right = 'FullAccess'; User = 'reader@contoso.com'; Ensure = 'Present'; Command = 'Add-MailboxPermission'; Expected = 'AccessRights=FullAccess;Identity=ann@contoso.com;User=reader@contoso.com' }
        @{ Right = 'FullAccess'; User = 'old@contoso.com'; Ensure = 'Absent'; Command = 'Remove-MailboxPermission'; Expected = 'AccessRights=FullAccess;Confirm=False;Identity=ann@contoso.com;User=old@contoso.com' }
        @{ Right = 'SendAs'; User = 'new@contoso.com'; Ensure = 'Present'; Command = 'Add-RecipientPermission'; Expected = 'AccessRights=SendAs;Confirm=False;Identity=ann@contoso.com;Trustee=new@contoso.com' }
        @{ Right = 'SendAs'; User = 'old@contoso.com'; Ensure = 'Absent'; Command = 'Remove-RecipientPermission'; Expected = 'AccessRights=SendAs;Confirm=False;Identity=ann@contoso.com;Trustee=old@contoso.com' }
    ) {
        $permission = @{ AssignedUser = $User; Right = $Right; Ensure = $Ensure }

        $script:Provider.EnsureMailboxPermissions('ann', @($permission), $null).Changed | Should -BeTrue

        Get-TestCall -Command $Command | Should -Be $Expected
        @($script:Calls | Where-Object { $_.Command -match '^(Add|Remove|Set)-' }).Count | Should -Be 1
    }

    It 'does not change <Right> of <User> (<Ensure>)' -ForEach @(
        @{ Right = 'FullAccess'; User = 'old@contoso.com'; Ensure = 'Present' }
        @{ Right = 'FullAccess'; User = 'new@contoso.com'; Ensure = 'Absent' }
        @{ Right = 'SendAs'; User = 'old@contoso.com'; Ensure = 'Present' }
        @{ Right = 'SendAs'; User = 'new@contoso.com'; Ensure = 'Absent' }
    ) {
        $permission = @{ AssignedUser = $User; Right = $Right; Ensure = $Ensure }

        $script:Provider.EnsureMailboxPermissions('ann', @($permission), $null).Changed | Should -BeFalse

        @($script:Calls | Where-Object { $_.Command -match '^(Add|Remove|Set)-' }).Count | Should -Be 0
    }

    It 'treats a mailbox that is not found as missing' {
        $script:FailOn = 'Get-Mailbox'
        $script:Failure = "The operation couldn't be performed because object 'ann' couldn't be found on 'DC01.PROD.OUTLOOK.COM'."

        $exception = Get-TestError -Action { $script:Provider.GetMailbox('ann', $null) }

        $exception.GetBaseException().Message | Should -Be "Mailbox 'ann' not found."
    }

    It 'reports an error of <Command> and changes nothing after it' -ForEach @(
        @{ Command = 'Get-Mailbox'; Action = { $script:Provider.GetMailbox('ann', $null) } }
        @{ Command = 'Set-Mailbox'; Action = { $script:Provider.EnsureMailboxType('ann', 'Shared', $null) } }
        @{ Command = 'Get-MailboxAutoReplyConfiguration'; Action = { $script:Provider.EnsureOutOfOffice('ann', @{ Mode = 'Enabled' }, $null) } }
        @{ Command = 'Set-MailboxAutoReplyConfiguration'; Action = { $script:Provider.EnsureOutOfOffice('ann', @{ Mode = 'Enabled' }, $null) } }
        @{ Command = 'Get-MailboxPermission'; Action = { $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'new@contoso.com'; Right = 'FullAccess'; Ensure = 'Present' }), $null) } }
        @{ Command = 'Add-MailboxPermission'; Action = { $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'new@contoso.com'; Right = 'FullAccess'; Ensure = 'Present' }), $null) } }
        @{ Command = 'Remove-MailboxPermission'; Action = { $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'old@contoso.com'; Right = 'FullAccess'; Ensure = 'Absent' }), $null) } }
        @{ Command = 'Get-RecipientPermission'; Action = { $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'new@contoso.com'; Right = 'SendAs'; Ensure = 'Present' }), $null) } }
        @{ Command = 'Add-RecipientPermission'; Action = { $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'new@contoso.com'; Right = 'SendAs'; Ensure = 'Present' }), $null) } }
        @{ Command = 'Remove-RecipientPermission'; Action = { $script:Provider.EnsureMailboxPermissions('ann', @(@{ AssignedUser = 'old@contoso.com'; Right = 'SendAs'; Ensure = 'Absent' }), $null) } }
    ) {
        $script:FailOn = $Command
        foreach ($case in @(
                @{ Message = 'The server is throttling requests.'; Transient = $true }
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
