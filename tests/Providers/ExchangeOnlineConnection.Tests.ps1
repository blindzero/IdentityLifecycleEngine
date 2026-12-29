Set-StrictMode -Version Latest

# Runs workflows with the real provider and the real adapter. The module ExchangeOnlineManagement is replaced: every
# connection has its own commands, which record the account of the connection.
# These tests do not check how the real module and Exchange Online behave.

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath '..\_testHelpers.ps1')
    Import-IdleTestModule

    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module (Join-Path -Path $repoRoot -ChildPath 'src' 'IdLE.Provider.ExchangeOnline' 'IdLE.Provider.ExchangeOnline.psm1') -Force

    $script:FakeExchange = New-Module -Name 'IdleTestExchangeOnline' -ScriptBlock {
        $State = @{ Connections = @(); Calls = @(); Connects = @(); ConnectError = $null; Commands = @('Get-Mailbox', 'Set-Mailbox') }

        # Only parameters from the documentation of the cmdlet, so another one fails.
        function Connect-ExchangeOnline {
            [CmdletBinding()]
            param([string] $AccessToken, [string] $Organization, [string] $UserPrincipalName, [string] $Prefix, [string[]] $CommandName,
                [switch] $ShowBanner, [switch] $SkipLoadingFormatData)

            if ($State.ConnectError) { throw $State.ConnectError.Replace('{token}', $AccessToken) }
            if ($Prefix -and $Prefix -notmatch '^[a-z0-9]+$') { throw 'Use of any special characters in the Prefix string is not supported.' }

            $account = if ($AccessToken) { "$AccessToken@$Organization$UserPrincipalName" } else { 'host' }
            $State.Connects += $account
            $State.Connections += [pscustomobject]@{ ModulePrefix = $Prefix; TokenExpiryTimeUTC = [datetimeoffset]::MaxValue; Account = $account }

            foreach ($command in $State.Commands) {
                if ($CommandName -and $CommandName -notcontains $command) { throw "Command $command is not in CommandName." }
                $body = {
                    [CmdletBinding()] param($Identity, $Type)
                    Add-FakeCall -Text '{0} {1}'
                    if ('{0}' -eq 'Get-Mailbox') {
                        [pscustomobject]@{
                            Identity = $Identity; PrimarySmtpAddress = $Identity; UserPrincipalName = $Identity; DisplayName = 'x'
                            RecipientType = 'UserMailbox'; RecipientTypeDetails = 'UserMailbox'; Guid = [guid]::Empty
                        }
                    }
                }.ToString().Replace('{0}', $command).Replace('{1}', $account)
                Set-Item -Path "Function:\global:$($command.Replace('-', "-$Prefix"))" -Value $body
            }
        }

        function Add-FakeCall { param($Text) $State.Calls += $Text }
        function Get-FakeState { $State }
        function Get-ConnectionInformation { [CmdletBinding()] param() $State.Connections }
        function Get-EXOMailbox { }

        function Disconnect-ExchangeOnline {
            [CmdletBinding(SupportsShouldProcess)]
            param([string[]] $ModulePrefix)
            $State.Connections = @($State.Connections | Where-Object { $_.ModulePrefix -notin $ModulePrefix })
            foreach ($prefix in $ModulePrefix) { Remove-Item -Path "Function:\*-${prefix}Mailbox" }
        }

        Export-ModuleMember -Function *
    } | Import-Module -Global -PassThru

    # The step sees the session that With.AuthSessionOptions selects.
    $script:Workflow = New-IdleTestWorkflowFile -FileName 'exchange.psd1' -Content @'
@{
  Name           = 'Exchange'
  LifecycleEvent = 'Leaver'
  Steps          = @(
    @{ Name = 'Admin1'; Type = 'IdLE.Step.Mailbox.EnsureType'; With = @{ IdentityKey = 'a@contoso.com'; MailboxType = 'Shared'; AuthSessionOptions = @{ Role = 'Admin' } } }
    @{ Name = 'Reader'; Type = 'IdLE.Step.Mailbox.GetInfo'; With = @{ IdentityKey = 'a@contoso.com'; AuthSessionOptions = @{ Role = 'Reader' } } }
    @{ Name = 'Admin2'; Type = 'IdLE.Step.Mailbox.GetInfo'; With = @{ IdentityKey = 'a@contoso.com'; AuthSessionOptions = @{ Role = 'Admin' } } }
  )
}
'@

    function New-TestSession {
        param([string] $Token, [string] $Organization = 'contoso.onmicrosoft.com')
        [pscustomobject]@{ AccessToken = $Token; Organization = $Organization }
    }

    # A token with the claim exp, as Entra ID issues it. Get-ConnectionInformation does not return this time.
    function New-TestToken {
        param([datetimeoffset] $Expiry)
        $payload = [System.Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes("{`"exp`":$($Expiry.ToUnixTimeSeconds())}"))
        "header.$($payload.TrimEnd('=').Replace('+', '-').Replace('/', '_')).signature"
    }

    function Invoke-TestWorkflow {
        param([object] $Broker)
        $providers = @{ ExchangeOnline = New-IdleExchangeOnlineProvider; AuthSessionBroker = $Broker }
        $plan = New-IdlePlan -WorkflowPath $script:Workflow -Request (New-IdleRequest -LifecycleEvent 'Leaver') -Providers $providers
        Invoke-IdlePlan -Plan $plan
    }
}

AfterAll {
    Remove-Item -Path 'Function:\Get-*Mailbox', 'Function:\Set-*Mailbox' -ErrorAction SilentlyContinue
    Remove-Module -ModuleInfo $script:FakeExchange -Force
}

Describe 'Exchange Online provider: connection of the auth session' {
    BeforeEach {
        Remove-Item -Path 'Function:\Get-IdLE*Mailbox', 'Function:\Set-IdLE*Mailbox', 'Function:\Get-Mailbox', 'Function:\Set-Mailbox' -ErrorAction SilentlyContinue
        $script:State = Get-FakeState
        $script:State.Connections = @()
        $script:State.Calls = @()
        $script:State.Connects = @()
        $script:State.ConnectError = $null
        $script:State.Commands = @('Get-Mailbox', 'Set-Mailbox')

        Mock -ModuleName 'IdLE.Provider.ExchangeOnline' -CommandName Get-Module -ParameterFilter { $Name -eq 'ExchangeOnlineManagement' } -MockWith {
            [pscustomobject]@{ Name = 'ExchangeOnlineManagement' }
        }

        $script:TwoSessions = New-IdleAuthSession -AuthSessionType 'OAuth' -SessionMap @{
            @{ Role = 'Admin' }  = New-TestSession -Token 'admin'
            @{ Role = 'Reader' } = New-TestSession -Token 'reader'
        }
    }

    It 'runs every step with the permissions of its own session' {
        $result = Invoke-TestWorkflow -Broker $script:TwoSessions

        $result.Status | Should -Be 'Completed' -Because ($result.Steps.Error -join ' ')
        @($script:State.Calls | Select-Object -Unique) | Should -Be @(
            'Get-Mailbox admin@contoso.onmicrosoft.com'
            'Set-Mailbox admin@contoso.onmicrosoft.com'
            'Get-Mailbox reader@contoso.onmicrosoft.com'
        )
        $script:State.Calls[-1] | Should -Be 'Get-Mailbox admin@contoso.onmicrosoft.com'
    }

    It 'opens one connection for each session' {
        $null = Invoke-TestWorkflow -Broker $script:TwoSessions
        $null = Invoke-TestWorkflow -Broker $script:TwoSessions

        $script:State.Connects | Should -Be @('admin@contoso.onmicrosoft.com', 'reader@contoso.onmicrosoft.com')
    }

    It 'does not use or change the connection of the host' {
        Connect-ExchangeOnline

        $null = Invoke-TestWorkflow -Broker $script:TwoSessions

        $script:State.Calls | Should -Not -Contain 'Get-Mailbox host'
        $script:State.Calls | Should -Not -Contain 'Set-Mailbox host'
        $script:State.Connections.Account | Should -Contain 'host'
    }

    It 'uses the connection of the host for the session type HostProcess' {
        Connect-ExchangeOnline

        $result = Invoke-TestWorkflow -Broker (New-IdleAuthSession -AuthSessionType 'HostProcess')

        $result.Status | Should -Be 'Completed' -Because ($result.Steps.Error -join ' ')
        @($script:State.Calls | Select-Object -Unique) | Should -Be @('Get-Mailbox host', 'Set-Mailbox host')
    }

    It 'fails for the session type HostProcess without a connection of the host' {
        $result = Invoke-TestWorkflow -Broker (New-IdleAuthSession -AuthSessionType 'HostProcess')

        $result.Steps[0].Error | Should -BeLike '*No active Exchange Online session*'
    }

    It 'fails with <Case>, also if the host has a connection' -ForEach @(
        @{ Case = 'a token without an organization'; Session = 'token'; Message = '*no access token*' }
        @{ Case = 'an object without an organization'; Session = [pscustomobject]@{ AccessToken = 'token' }; Message = '*no Organization or UserPrincipalName*' }
        @{ Case = 'an empty token'; Session = [pscustomobject]@{ AccessToken = ''; Organization = 'contoso.onmicrosoft.com' }; Message = '*no access token*' }
    ) {
        Connect-ExchangeOnline

        $result = Invoke-TestWorkflow -Broker (New-IdleAuthSession -DefaultAuthSession $Session -AuthSessionType 'OAuth')

        $result.Steps[0].Status | Should -Be 'Failed'
        $result.Steps[0].Error | Should -BeLike $Message
        $script:State.Calls | Should -BeNullOrEmpty
    }

    It 'connects with the user of the session' {
        $session = [pscustomobject]@{ UserPrincipalName = 'admin@contoso.com' }
        $session | Add-Member -MemberType ScriptMethod -Name GetAccessToken -Value { 'user' }

        $result = Invoke-TestWorkflow -Broker (New-IdleAuthSession -DefaultAuthSession $session -AuthSessionType 'OAuth')

        $result.Status | Should -Be 'Completed' -Because ($result.Steps.Error -join ' ')
        $script:State.Connects | Should -Be @('user@admin@contoso.com')
    }

    It 'connects again with a new token, and closes the connection with the expired one' {
        Connect-ExchangeOnline
        $expired = New-TestToken -Expiry ([datetimeoffset]::UtcNow.AddMinutes(-1))
        $valid = New-TestToken -Expiry ([datetimeoffset]::UtcNow.AddHours(1))
        foreach ($token in $expired, $valid) {
            $null = Invoke-TestWorkflow -Broker (New-IdleAuthSession -DefaultAuthSession (New-TestSession -Token $token) -AuthSessionType 'OAuth')
        }

        $null = Invoke-TestWorkflow -Broker (New-IdleAuthSession -DefaultAuthSession (New-TestSession -Token 'new') -AuthSessionType 'OAuth')

        $script:State.Connections.Account | Should -Be @('host', "$valid@contoso.onmicrosoft.com", 'new@contoso.onmicrosoft.com')
        $script:State.Calls[-1] | Should -Be 'Get-Mailbox new@contoso.onmicrosoft.com'
    }

    It 'reports a command that the roles of the account do not allow' {
        $script:State.Commands = @('Get-Mailbox')
        Connect-ExchangeOnline

        $result = Invoke-TestWorkflow -Broker $script:TwoSessions

        $result.Steps[0].Error | Should -BeLike "*'Set-Mailbox' failed*not available for this auth session*"
    }

    It 'does not write the token to the error if the connection fails' {
        $script:State.ConnectError = 'Connection refused for {token}'

        $result = Invoke-TestWorkflow -Broker (New-IdleAuthSession -DefaultAuthSession (New-TestSession -Token 'eyJ-secret') -AuthSessionType 'OAuth')

        $result.Steps[0].Error | Should -BeLike "*'Connect-ExchangeOnline' failed*<REDACTED>*"
        $result.Steps[0].Error | Should -Not -BeLike '*eyJ-secret*'
    }
}
