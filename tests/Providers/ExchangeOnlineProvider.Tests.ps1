Set-StrictMode -Version Latest

BeforeDiscovery {
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\_testHelpers.ps1')
    Import-IdleTestModule
}

Describe 'ExchangeOnline provider - Unit tests' {
    BeforeAll {
        $testsRoot = Split-Path -Path $PSScriptRoot -Parent
        $repoRoot = Split-Path -Path $testsRoot -Parent
        $modulePath = Join-Path -Path $repoRoot -ChildPath 'src\IdLE.Provider.ExchangeOnline\IdLE.Provider.ExchangeOnline.psm1'
        if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
            throw "ExchangeOnline provider module not found at: $modulePath"
        }
        Import-Module $modulePath -Force

        Mock -ModuleName 'IdLE.Provider.ExchangeOnline' -CommandName Test-IdleExchangeOnlinePrerequisites -MockWith {
            [pscustomobject]@{
                PSTypeName      = 'IdLE.PrerequisitesResult'
                IsHealthy       = $true
                MissingRequired = @()
                Notes           = @()
            }
        }

        # Adapter without a connection: runs the commands on its own data
        $fakeAdapter = [pscustomobject]@{
            PSTypeName = 'IdLE.ExchangeOnlineAdapter.Fake'
            Store      = @{
                Mailboxes     = @{}
                AutoReply     = @{}
                FullAccess    = @{}   # mailboxSmtp -> @{ userLower -> $true }
                SendAs        = @{}   # mailboxSmtp -> @{ trusteeLower -> $true }
                SendOnBehalf  = @{}   # mailboxSmtp -> list of users
            }
        }

        $fakeAdapter | Add-Member -MemberType ScriptMethod -Name Connect -Value { return $this }

        $fakeAdapter | Add-Member -MemberType ScriptMethod -Name Invoke -Value {
            param($CommandName, $Parameters, $AllowNotFound)

            $id = [string]$Parameters.Identity

            # These tests use only addresses, see ExchangeOnlineAdapter.Tests.ps1 for names and GUIDs.
            if ($CommandName -eq 'Get-Recipient') {
                return [pscustomobject]@{ Guid = "guid-of-$id"; PrimarySmtpAddress = $id }
            }

            $mailbox = $this.Store.Mailboxes[$id]
            if ($null -eq $mailbox) {
                if ($AllowNotFound) { return $null }
                throw "'$id' couldn't be found."
            }

            foreach ($table in 'FullAccess', 'SendAs') {
                if (-not $this.Store[$table].ContainsKey($id)) { $this.Store[$table][$id] = @{} }
            }
            if (-not $this.Store.AutoReply.ContainsKey($id)) {
                $this.Store.AutoReply[$id] = @{
                    AutoReplyState   = 'Disabled'
                    StartTime        = $null
                    EndTime          = $null
                    InternalMessage  = ''
                    ExternalMessage  = ''
                    ExternalAudience = 'All'
                }
            }

            switch ($CommandName) {
                'Get-Mailbox' {
                    return [pscustomobject]($mailbox + @{ GrantSendOnBehalfTo = $this.Store.SendOnBehalf[$id] })
                }
                'Set-Mailbox' {
                    if ($Parameters.ContainsKey('Type')) {
                        $mailbox['RecipientTypeDetails'] = "$($Parameters.Type)Mailbox".Replace('Regular', 'User')
                    }
                    if ($Parameters.ContainsKey('GrantSendOnBehalfTo')) {
                        $change = $Parameters.GrantSendOnBehalfTo
                        $this.Store.SendOnBehalf[$id] = @(@($this.Store.SendOnBehalf[$id]) + @($change['Add']) | Where-Object { $_ -and $change['Remove'] -notcontains $_ })
                    }
                }
                'Get-MailboxAutoReplyConfiguration' { return [pscustomobject]$this.Store.AutoReply[$id] }
                'Set-MailboxAutoReplyConfiguration' {
                    foreach ($name in @($Parameters.Keys | Where-Object { $_ -ne 'Identity' })) {
                        $this.Store.AutoReply[$id][$name] = $Parameters[$name]
                    }
                }
                'Get-MailboxPermission' {
                    foreach ($user in $this.Store.FullAccess[$id].Keys) {
                        [pscustomobject]@{ User = $user; AccessRights = @('FullAccess'); IsInherited = $false; Deny = $false }
                    }
                }
                'Add-MailboxPermission' { $this.Store.FullAccess[$id][$Parameters.User.ToLowerInvariant()] = $true }
                'Remove-MailboxPermission' { $this.Store.FullAccess[$id].Remove($Parameters.User) }
                'Get-RecipientPermission' {
                    foreach ($trustee in $this.Store.SendAs[$id].Keys) {
                        [pscustomobject]@{ Trustee = $trustee; AccessRights = @('SendAs'); IsInherited = $false; AccessControlType = 'Allow' }
                    }
                }
                'Add-RecipientPermission' { $this.Store.SendAs[$id][$Parameters.Trustee.ToLowerInvariant()] = $true }
                'Remove-RecipientPermission' { $this.Store.SendAs[$id].Remove($Parameters.Trustee) }
                default { throw "Unexpected command $CommandName" }
            }
        }

        # Helper to create test mailboxes
        function Add-TestMailbox {
            param(
                [string]$PrimarySmtpAddress,
                [string]$UserPrincipalName = $PrimarySmtpAddress,
                [string]$DisplayName = "User Mailbox",
                [string]$RecipientTypeDetails = 'UserMailbox',
                [string]$RecipientType = 'UserMailbox'
            )
            
            $guid = [System.Guid]::NewGuid().ToString()
            $mailbox = @{
                Identity             = $PrimarySmtpAddress
                PrimarySmtpAddress   = $PrimarySmtpAddress
                UserPrincipalName    = $UserPrincipalName
                DisplayName          = $DisplayName
                RecipientType        = $RecipientType
                RecipientTypeDetails = $RecipientTypeDetails
                Guid                 = $guid
            }
            
            $fakeAdapter.Store.Mailboxes[$PrimarySmtpAddress] = $mailbox
            return $mailbox
        }

        # Create provider with fake adapter
        $provider = New-IdleExchangeOnlineProvider -Adapter $fakeAdapter
    }

    Context 'GetCapabilities' {
        It 'returns mailbox-specific capabilities' {
            $caps = $provider.GetCapabilities()
            $caps | Should -Contain 'IdLE.Mailbox.Info.Read'
            $caps | Should -Contain 'IdLE.Mailbox.Type.Ensure'
            $caps | Should -Contain 'IdLE.Mailbox.OutOfOffice.Ensure'
            $caps | Should -Contain 'IdLE.Mailbox.Permissions.Ensure'
        }
    }

    Context 'GetMailbox' {
        It 'retrieves mailbox by primary SMTP address' {
            Add-TestMailbox -PrimarySmtpAddress 'user1@contoso.com' -DisplayName 'User One'
            
            $mailbox = $provider.GetMailbox('user1@contoso.com', $null)
            
            $mailbox | Should -Not -BeNullOrEmpty
            $mailbox.PrimarySmtpAddress | Should -Be 'user1@contoso.com'
            $mailbox.DisplayName | Should -Be 'User One'
            $mailbox.Type | Should -Be 'User'
        }

        It 'throws error when mailbox not found' {
            { $provider.GetMailbox('nonexistent@contoso.com', $null) } |
                Should -Throw "*Mailbox 'nonexistent@contoso.com' not found*"
        }

        It 'normalizes mailbox type correctly' {
            Add-TestMailbox -PrimarySmtpAddress 'shared1@contoso.com' -RecipientTypeDetails 'SharedMailbox'
            
            $mailbox = $provider.GetMailbox('shared1@contoso.com', $null)
            
            $mailbox.Type | Should -Be 'Shared'
            $mailbox.RecipientTypeDetails | Should -Be 'SharedMailbox'
        }
    }

    Context 'EnsureMailboxType' {
        It 'converts user mailbox to shared mailbox' {
            Add-TestMailbox -PrimarySmtpAddress 'user2@contoso.com' -RecipientTypeDetails 'UserMailbox'
            
            $result = $provider.EnsureMailboxType('user2@contoso.com', 'Shared', $null)
            
            $result.Changed | Should -Be $true
            $result.Operation | Should -Be 'EnsureMailboxType'
            $result.Type | Should -Be 'Shared'
            
            # Verify mailbox was actually updated
            $mailbox = $provider.GetMailbox('user2@contoso.com', $null)
            $mailbox.Type | Should -Be 'Shared'
        }

        It 'is idempotent when mailbox already has desired type' {
            Add-TestMailbox -PrimarySmtpAddress 'shared2@contoso.com' -RecipientTypeDetails 'SharedMailbox'
            
            $result = $provider.EnsureMailboxType('shared2@contoso.com', 'Shared', $null)
            
            $result.Changed | Should -Be $false
        }

        It 'supports all mailbox types' {
            foreach ($type in @('Shared', 'Room', 'Equipment', 'User')) {
                $email = "test-$type@contoso.com".ToLowerInvariant()
                # Always start with UserMailbox, except for last iteration testing User type
                $startType = if ($type -eq 'User') { 'SharedMailbox' } else { 'UserMailbox' }
                Add-TestMailbox -PrimarySmtpAddress $email -RecipientTypeDetails $startType
                
                $result = $provider.EnsureMailboxType($email, $type, $null)
                
                $result.Changed | Should -Be $true
                $result.Type | Should -Be $type
            }
        }
    }

    Context 'GetOutOfOffice' {
        It 'retrieves Out of Office configuration' {
            Add-TestMailbox -PrimarySmtpAddress 'user3@contoso.com'
            
            $config = $provider.GetOutOfOffice('user3@contoso.com', $null)
            
            $config | Should -Not -BeNullOrEmpty
            $config.Mode | Should -Be 'Disabled'
            $config.IdentityKey | Should -Be 'user3@contoso.com'
        }

        It 'throws error when mailbox not found' {
            { $provider.GetOutOfOffice('nonexistent@contoso.com', $null) } |
                Should -Throw "*Mailbox 'nonexistent@contoso.com' not found*"
        }
    }

    Context 'EnsureOutOfOffice' {
        It 'enables Out of Office' {
            Add-TestMailbox -PrimarySmtpAddress 'user4@contoso.com'
            
            $config = @{
                Mode            = 'Enabled'
                InternalMessage = 'I am out of office.'
                ExternalMessage = 'Currently unavailable.'
            }
            
            $result = $provider.EnsureOutOfOffice('user4@contoso.com', $config, $null)
            
            $result.Changed | Should -Be $true
            $result.Operation | Should -Be 'EnsureOutOfOffice'
            
            # Verify OOF was actually updated
            $oofConfig = $provider.GetOutOfOffice('user4@contoso.com', $null)
            $oofConfig.Mode | Should -Be 'Enabled'
            $oofConfig.InternalMessage | Should -Be 'I am out of office.'
        }

        It 'is idempotent when OOF already matches desired state' {
            Add-TestMailbox -PrimarySmtpAddress 'user5@contoso.com'
            
            $config = @{
                Mode            = 'Enabled'
                InternalMessage = 'Out of office'
            }
            
            # Set initial state
            $provider.EnsureOutOfOffice('user5@contoso.com', $config, $null) | Out-Null
            
            # Second call should report no change
            $result = $provider.EnsureOutOfOffice('user5@contoso.com', $config, $null)
            $result.Changed | Should -Be $false
        }

        It 'configures scheduled Out of Office' {
            Add-TestMailbox -PrimarySmtpAddress 'user6@contoso.com'
            
            $start = [DateTime]::Parse('2025-02-01T00:00:00Z')
            $end = [DateTime]::Parse('2025-02-15T00:00:00Z')
            
            $config = @{
                Mode  = 'Scheduled'
                Start = $start
                End   = $end
                InternalMessage = 'On vacation'
            }
            
            $result = $provider.EnsureOutOfOffice('user6@contoso.com', $config, $null)
            
            $result.Changed | Should -Be $true
            
            # Verify OOF was updated
            $oofConfig = $provider.GetOutOfOffice('user6@contoso.com', $null)
            $oofConfig.Mode | Should -Be 'Scheduled'
        }

        It 'disables Out of Office' {
            Add-TestMailbox -PrimarySmtpAddress 'user7@contoso.com'
            
            # First enable it
            $enableConfig = @{ Mode = 'Enabled'; InternalMessage = 'Away' }
            $provider.EnsureOutOfOffice('user7@contoso.com', $enableConfig, $null) | Out-Null
            
            # Now disable it
            $disableConfig = @{ Mode = 'Disabled' }
            $result = $provider.EnsureOutOfOffice('user7@contoso.com', $disableConfig, $null)
            
            $result.Changed | Should -Be $true
            
            # Verify OOF is disabled
            $oofConfig = $provider.GetOutOfOffice('user7@contoso.com', $null)
            $oofConfig.Mode | Should -Be 'Disabled'
        }

        It 'throws error when Config is missing Mode' {
            Add-TestMailbox -PrimarySmtpAddress 'user8@contoso.com'
            
            $badConfig = @{ InternalMessage = 'Test' }
            
            { $provider.EnsureOutOfOffice('user8@contoso.com', $badConfig, $null) } |
                Should -Throw -ExpectedMessage "*must contain 'Mode' key*"
        }

        It 'throws error when Scheduled mode is missing Start/End' {
            Add-TestMailbox -PrimarySmtpAddress 'user9@contoso.com'
            
            $badConfig = @{ Mode = 'Scheduled' }
            
            { $provider.EnsureOutOfOffice('user9@contoso.com', $badConfig, $null) } |
                Should -Throw -ExpectedMessage "*requires 'Start' and 'End' keys*"
        }

        It 'throws error when Mode is invalid' {
            Add-TestMailbox -PrimarySmtpAddress 'user10@contoso.com'
            
            $badConfig = @{ Mode = 'InvalidMode' }
            
            { $provider.EnsureOutOfOffice('user10@contoso.com', $badConfig, $null) } |
                Should -Throw -ExpectedMessage "*must be 'Disabled', 'Enabled', or 'Scheduled'*"
        }

        It 'detects changes to ExternalAudience and updates accordingly' {
            Add-TestMailbox -PrimarySmtpAddress 'user11@contoso.com'
            
            # Set initial OOF with ExternalAudience = 'Known'
            $initialConfig = @{
                Mode             = 'Enabled'
                InternalMessage  = 'Out of office'
                ExternalMessage  = 'Currently unavailable'
                ExternalAudience = 'Known'
            }
            $provider.EnsureOutOfOffice('user11@contoso.com', $initialConfig, $null) | Out-Null
            
            # Change only ExternalAudience to 'All', keep messages the same
            $updatedConfig = @{
                Mode             = 'Enabled'
                InternalMessage  = 'Out of office'
                ExternalMessage  = 'Currently unavailable'
                ExternalAudience = 'All'
            }
            $result = $provider.EnsureOutOfOffice('user11@contoso.com', $updatedConfig, $null)
            
            # Should detect the change and update
            $result.Changed | Should -Be $true
            
            # Verify ExternalAudience was actually updated
            $oofConfig = $provider.GetOutOfOffice('user11@contoso.com', $null)
            $oofConfig.ExternalAudience | Should -Be 'All'
        }

        # Texts that were sent to Exchange Online, and what it returned.
        It 'reports no change if Exchange Online stored <Sent> as <Stored>' -ForEach @(
            @{ Sent = 'Out of office'; Stored = 'Out of office' }
            @{ Sent = 'Grüße, Łukasz – „Zitat“ … 5 €'; Stored = 'Grüße, Łukasz – „Zitat“ … 5 €' }
            @{ Sent = "Line 1`nLine 2`r`nLine 3"; Stored = 'Line 1 Line 2 Line 3' }
            @{ Sent = 'A & B < C > D "x" ''y'''; Stored = 'A &amp; B &lt; C &gt; D &quot;x&quot; ''y''' }
            @{ Sent = '<p>Hallo</p>'; Stored = '<p>Hallo</p>' }
            @{ Sent = '<p>Hallo<br>Welt</p>'; Stored = "<p>Hallo<br>`nWelt</p>" }
            @{ Sent = '<p>Hallo<br/>Welt</p><p>Ende</p>'; Stored = "<p>Hallo<br>`nWelt</p>`n<p>Ende</p>" }
            @{ Sent = '<p>5 &lt; 6 &amp; 7 &gt; 2 &quot;x&quot;</p>'; Stored = '<p>5 &lt; 6 &amp; 7 &gt; 2 &quot;x&quot;</p>' }
            @{ Sent = '<p>A&nbsp;B &uuml; &#252; &#8211; &euro;</p>'; Stored = '<p>A&nbsp;B ü ü – €</p>' }
            @{
                Sent   = '<p>Bitte <strong>Maria</strong> <em>anrufen</em> oder <a href="mailto:maria@example.com">schreiben</a>.</p>'
                Stored = "<p>Bitte <strong>Maria</strong> <em>anrufen</em> oder <a href=`"mailto:maria@example.com`">`nschreiben</a>.</p>"
            }
            @{ Sent = "<a href='https://example.com/?a=1&b=2'>Seite</a>"; Stored = '<a href="https://example.com/?a=1&amp;b=2">Seite</a>' }
            @{
                Sent   = '<p style="color:red;font-family:Arial">Rot</p><span style=''font-size:12pt''>groß</span>'
                Stored = "<p style=`"color:red; font-family:Arial`">Rot</p>`n<span style=`"font-size:12pt`">groß</span>"
            }
            @{
                Sent   = '<ul><li>Eins</li></ul><table><tr><td>A</td></tr></table>'
                Stored = "<ul>`n<li>Eins</li></ul>`n<table>`n<tbody>`n<tr>`n<td>A</td>`n</tr>`n</tbody>`n</table>"
            }
            @{
                Sent   = '<!DOCTYPE html><html lang="de"><head><meta charset="utf-8"><title>Weg</title><style>p { color: blue; }</style></head><body class="x"><p>Hallo</p></body></html>'
                Stored = "<head>`n<style>`n<!--`np`n`t{color:blue}`n-->`n</style>`n</head>`n<body class=`"x`">`n<p>Hallo</p>"
            }
            @{ Sent = '<P>Hallo<BR>Welt</P><B>fett</B>'; Stored = "<p>Hallo<br>`nWelt</p>`n<b>fett</b>" }
            @{ Sent = 'Zwei  Leerzeichen   drei'; Stored = 'Zwei Leerzeichen drei' }
            @{ Sent = "<p>`n    Hallo`n    Welt`n</p>`n`n`n<p>Ende</p>`n"; Stored = "<p>Hallo Welt </p>`n<p>Ende</p>" }
            @{ Sent = '<div>A</div><!-- Kommentar --><hr>'; Stored = "<div>A</div>`n<hr>" }
            @{ Sent = '<p>Ein langer Satz, der umbricht. </p>'; Stored = "<p>Ein langer Satz,`n der umbricht.`n</p>" }
        ) {
            Add-TestMailbox -PrimarySmtpAddress 'text@contoso.com'
            $config = @{ Mode = 'Enabled'; InternalMessage = $Sent; ExternalMessage = $Sent }
            $provider.EnsureOutOfOffice('text@contoso.com', $config, $null).Changed | Should -BeTrue

            foreach ($name in 'InternalMessage', 'ExternalMessage') {
                $fakeAdapter.Store.AutoReply['text@contoso.com'][$name] = "<html>`n<body>`n$Stored`n</body>`n</html>`n"
            }

            $provider.EnsureOutOfOffice('text@contoso.com', $config, $null).Changed | Should -BeFalse
        }

        It 'reports a change from <Stored> to <Sent>' -ForEach @(
            @{ Stored = '<p>Hallo</p>'; Sent = '<p>Hallo Welt</p>' }
            @{ Stored = '<p>nichtim Haus</p>'; Sent = '<p>nicht im Haus</p>' }
            @{ Stored = '<p>Hallo</p>'; Sent = '<p><b>Hallo</b></p>' }
            @{ Stored = '&lt;p&gt;Hallo&lt;/p&gt;'; Sent = '<p>Hallo</p>' }
            @{ Stored = '<p>A&nbsp;B</p>'; Sent = '<p>A B</p>' }
            @{ Stored = '<p>hallo</p>'; Sent = '<p>Hallo</p>' }
            @{ Stored = '<p style="color:red">Hallo</p>'; Sent = '<p style="color:blue">Hallo</p>' }
            @{ Stored = '<style><!-- p {color:red} --></style><p>Hallo</p>'; Sent = '<style>p { color: blue; }</style><p>Hallo</p>' }
            @{ Stored = '<a href="https://example.com/?a=1&amp;b=2">x</a>'; Sent = '<a href="https://example.com/?a=1&b=3">x</a>' }
            @{ Stored = '<a href="https://example.com/case">x</a>'; Sent = '<a href="https://example.com/Case">x</a>' }
            @{ Stored = '<body style="color:red">Hallo'; Sent = '<body style="color:blue">Hallo</body>' }
            @{ Stored = '<p>Hallo</p>'; Sent = '' }
        ) {
            Add-TestMailbox -PrimarySmtpAddress 'text@contoso.com'
            $config = @{ Mode = 'Enabled'; InternalMessage = $Sent }
            $null = $provider.EnsureOutOfOffice('text@contoso.com', $config, $null)
            $fakeAdapter.Store.AutoReply['text@contoso.com']['InternalMessage'] = "<html>`n<body>`n$Stored`n</body>`n</html>`n"

            $provider.EnsureOutOfOffice('text@contoso.com', $config, $null).Changed | Should -BeTrue
        }
    }

    Context 'EnsureMailboxPermissions' {
        It 'grants FullAccess and reports Changed = true' {
            Add-TestMailbox -PrimarySmtpAddress 'perm1@contoso.com'

            $permissions = @(
                @{ AssignedUser = 'delegate1@contoso.com'; Right = 'FullAccess'; Ensure = 'Present' }
            )

            $result = $provider.EnsureMailboxPermissions('perm1@contoso.com', $permissions, $null)

            $result.Changed | Should -Be $true
            $result.Operation | Should -Be 'EnsureMailboxPermissions'

            # Verify the permission was stored
            $fakeAdapter.Store.FullAccess['perm1@contoso.com']['delegate1@contoso.com'] | Should -Be $true
        }

        It 'is idempotent when FullAccess already present' {
            Add-TestMailbox -PrimarySmtpAddress 'perm2@contoso.com'
            $fakeAdapter.Store.FullAccess['perm2@contoso.com'] = @{ 'delegate1@contoso.com' = $true }

            $permissions = @(
                @{ AssignedUser = 'delegate1@contoso.com'; Right = 'FullAccess'; Ensure = 'Present' }
            )

            $result = $provider.EnsureMailboxPermissions('perm2@contoso.com', $permissions, $null)

            $result.Changed | Should -Be $false
        }

        It 'revokes FullAccess when Ensure = Absent' {
            Add-TestMailbox -PrimarySmtpAddress 'perm3@contoso.com'
            $fakeAdapter.Store.FullAccess['perm3@contoso.com'] = @{ 'delegate1@contoso.com' = $true }

            $permissions = @(
                @{ AssignedUser = 'delegate1@contoso.com'; Right = 'FullAccess'; Ensure = 'Absent' }
            )

            $result = $provider.EnsureMailboxPermissions('perm3@contoso.com', $permissions, $null)

            $result.Changed | Should -Be $true
            $fakeAdapter.Store.FullAccess['perm3@contoso.com'].ContainsKey('delegate1@contoso.com') | Should -Be $false
        }

        It 'grants SendAs and reports Changed = true' {
            Add-TestMailbox -PrimarySmtpAddress 'perm4@contoso.com'

            $permissions = @(
                @{ AssignedUser = 'delegate2@contoso.com'; Right = 'SendAs'; Ensure = 'Present' }
            )

            $result = $provider.EnsureMailboxPermissions('perm4@contoso.com', $permissions, $null)

            $result.Changed | Should -Be $true
            $fakeAdapter.Store.SendAs['perm4@contoso.com']['delegate2@contoso.com'] | Should -Be $true
        }

        It 'is idempotent when SendAs already present' {
            Add-TestMailbox -PrimarySmtpAddress 'perm5@contoso.com'
            $fakeAdapter.Store.SendAs['perm5@contoso.com'] = @{ 'delegate2@contoso.com' = $true }

            $permissions = @(
                @{ AssignedUser = 'delegate2@contoso.com'; Right = 'SendAs'; Ensure = 'Present' }
            )

            $result = $provider.EnsureMailboxPermissions('perm5@contoso.com', $permissions, $null)

            $result.Changed | Should -Be $false
        }

        It 'revokes SendAs when Ensure = Absent' {
            Add-TestMailbox -PrimarySmtpAddress 'perm6@contoso.com'
            $fakeAdapter.Store.SendAs['perm6@contoso.com'] = @{ 'delegate2@contoso.com' = $true }

            $permissions = @(
                @{ AssignedUser = 'delegate2@contoso.com'; Right = 'SendAs'; Ensure = 'Absent' }
            )

            $result = $provider.EnsureMailboxPermissions('perm6@contoso.com', $permissions, $null)

            $result.Changed | Should -Be $true
            $fakeAdapter.Store.SendAs['perm6@contoso.com'].ContainsKey('delegate2@contoso.com') | Should -Be $false
        }

        It 'grants SendOnBehalf and reports Changed = true' {
            Add-TestMailbox -PrimarySmtpAddress 'perm7@contoso.com'

            $permissions = @(
                @{ AssignedUser = 'delegate3@contoso.com'; Right = 'SendOnBehalf'; Ensure = 'Present' }
            )

            $result = $provider.EnsureMailboxPermissions('perm7@contoso.com', $permissions, $null)

            $result.Changed | Should -Be $true
            $fakeAdapter.Store.SendOnBehalf['perm7@contoso.com'] | Should -Contain 'delegate3@contoso.com'
        }

        It 'is idempotent when SendOnBehalf already present' {
            Add-TestMailbox -PrimarySmtpAddress 'perm8@contoso.com'
            $list = [System.Collections.Generic.List[string]]::new()
            $list.Add('delegate3@contoso.com')
            $fakeAdapter.Store.SendOnBehalf['perm8@contoso.com'] = $list

            $permissions = @(
                @{ AssignedUser = 'delegate3@contoso.com'; Right = 'SendOnBehalf'; Ensure = 'Present' }
            )

            $result = $provider.EnsureMailboxPermissions('perm8@contoso.com', $permissions, $null)

            $result.Changed | Should -Be $false
        }

        It 'revokes SendOnBehalf when Ensure = Absent' {
            Add-TestMailbox -PrimarySmtpAddress 'perm9@contoso.com'
            $list = [System.Collections.Generic.List[string]]::new()
            $list.Add('delegate3@contoso.com')
            $fakeAdapter.Store.SendOnBehalf['perm9@contoso.com'] = $list

            $permissions = @(
                @{ AssignedUser = 'delegate3@contoso.com'; Right = 'SendOnBehalf'; Ensure = 'Absent' }
            )

            $result = $provider.EnsureMailboxPermissions('perm9@contoso.com', $permissions, $null)

            $result.Changed | Should -Be $true
            $fakeAdapter.Store.SendOnBehalf['perm9@contoso.com'] | Should -Not -Contain 'delegate3@contoso.com'
        }

        It 'handles mixed rights in a single call' {
            Add-TestMailbox -PrimarySmtpAddress 'perm10@contoso.com'

            $permissions = @(
                @{ AssignedUser = 'userA@contoso.com'; Right = 'FullAccess';   Ensure = 'Present' }
                @{ AssignedUser = 'userB@contoso.com'; Right = 'SendAs';       Ensure = 'Present' }
                @{ AssignedUser = 'userC@contoso.com'; Right = 'SendOnBehalf'; Ensure = 'Present' }
            )

            $result = $provider.EnsureMailboxPermissions('perm10@contoso.com', $permissions, $null)

            $result.Changed | Should -Be $true
            $fakeAdapter.Store.FullAccess['perm10@contoso.com']['usera@contoso.com']  | Should -Be $true
            $fakeAdapter.Store.SendAs['perm10@contoso.com']['userb@contoso.com']      | Should -Be $true
            $fakeAdapter.Store.SendOnBehalf['perm10@contoso.com']                      | Should -Contain 'userC@contoso.com'
        }

        It 'throws error when mailbox not found' {
            $permissions = @(
                @{ AssignedUser = 'delegate1@contoso.com'; Right = 'FullAccess'; Ensure = 'Present' }
            )

            { $provider.EnsureMailboxPermissions('nonexistent@contoso.com', $permissions, $null) } |
                Should -Throw "*Mailbox 'nonexistent@contoso.com' not found*"
        }

        It 'emits Evaluated and Result events when EventSink is set' {
            Add-TestMailbox -PrimarySmtpAddress 'evt1@contoso.com'

            $script:capturedEvents = [System.Collections.Generic.List[hashtable]]::new()
            $fakeEventSink = [pscustomobject]@{}
            $fakeEventSink | Add-Member -MemberType ScriptMethod -Name WriteEvent -Value {
                param($Type, $Message, $StepName, $Data)
                $script:capturedEvents.Add(@{ Type = $Type; Message = $Message; Data = $Data })
            } -Force

            $provider.EventSink = $fakeEventSink

            $permissions = @(
                @{ AssignedUser = 'delegate1@contoso.com'; Right = 'FullAccess'; Ensure = 'Present' }
            )

            $result = $provider.EnsureMailboxPermissions('evt1@contoso.com', $permissions, $null)

            $provider.EventSink = $null

            $evalEvents = @($script:capturedEvents | Where-Object { $_.Type -eq 'IdLE.Provider.ExchangeOnline.PermissionsEvaluated' })
            $applyEvents = @($script:capturedEvents | Where-Object { $_.Type -eq 'IdLE.Provider.ExchangeOnline.PermissionChanging' })
            $resultEvents = @($script:capturedEvents | Where-Object { $_.Type -eq 'IdLE.Provider.ExchangeOnline.PermissionsEnsured' })

            $evalEvents.Count | Should -BeGreaterOrEqual 1
            $applyEvents.Count | Should -Be 1
            $resultEvents.Count | Should -Be 1
            $result.Changed | Should -Be $true
        }

        It 'does not emit events when EventSink is null' {
            Add-TestMailbox -PrimarySmtpAddress 'evt2@contoso.com'

            $provider.EventSink = $null

            $permissions = @(
                @{ AssignedUser = 'delegate1@contoso.com'; Right = 'FullAccess'; Ensure = 'Present' }
            )

            # Should not throw even with no EventSink
            { $provider.EnsureMailboxPermissions('evt2@contoso.com', $permissions, $null) } | Should -Not -Throw
        }
    }
}

Describe 'Test-IdleExchangeOnlinePrerequisites - Unit tests' {
    BeforeAll {
        $testsRoot = Split-Path -Path $PSScriptRoot -Parent
        $repoRoot = Split-Path -Path $testsRoot -Parent
        $modulePath = Join-Path -Path $repoRoot -ChildPath 'src\IdLE.Provider.ExchangeOnline\IdLE.Provider.ExchangeOnline.psm1'
        if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
            throw "ExchangeOnline provider module not found at: $modulePath"
        }
        Import-Module $modulePath -Force
    }

    It 'reports <Missing> (module: <HasModule>, connection: <HasConnection>, SkipConnection: <Skip>)' -ForEach @(
        @{ HasModule = $false; HasConnection = $false; Skip = $false; Missing = 'ExchangeOnlineManagement'; Notes = '*Install-Module*Import-Module*' }
        @{ HasModule = $true; HasConnection = $false; Skip = $false; Missing = 'ExchangeOnlineSession'; Notes = '*Connect-ExchangeOnline*outlook.office365.com*' }
        @{ HasModule = $true; HasConnection = $false; Skip = $true; Missing = $null; Notes = '' }
        @{ HasModule = $true; HasConnection = $true; Skip = $false; Missing = $null; Notes = '' }
    ) {
        InModuleScope 'IdLE.Provider.ExchangeOnline' -Parameters $_ {
            param($HasModule, $HasConnection, $Skip, $Missing, $Notes)

            Mock Get-Command { if ($HasModule) { 'command' } } -ParameterFilter { $Name -eq 'Connect-ExchangeOnline' }
            Mock Get-Command { if ($HasConnection) { 'command' } } -ParameterFilter { $Name -eq 'Get-Mailbox' }

            $result = Test-IdleExchangeOnlinePrerequisites -SkipConnection:$Skip

            $result.PSObject.TypeNames | Should -Contain 'IdLE.PrerequisitesResult'
            $result.IsHealthy | Should -Be ($null -eq $Missing)
            $result.MissingRequired -join ',' | Should -Be ([string]$Missing)
            $result.Notes -join ' ' | Should -BeLike $Notes
        }
    }
}
