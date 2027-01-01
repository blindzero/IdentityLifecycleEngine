# Prefix of a connection -> time when its token expires. For the whole module: each plan can have its own provider,
# but the connections are shared by all providers in the process.
$script:IdleExchangeOnlineTokenExpiry = @{}

function New-IdleExchangeOnlineAdapter {
    <#
    .SYNOPSIS
    Creates the adapter that runs the commands of the module ExchangeOnlineManagement.

    .DESCRIPTION
    - Connect(AuthSession) returns the adapter for the connection of an auth session. Every public method of the provider
      calls it once and uses the result for all commands.
    - Invoke(CommandName, Parameters, AllowNotFound) runs a command in this connection.

    .PARAMETER ConnectionPrefix
    Prefix of the commands of the connection. Empty: the connection that the host opened.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $ConnectionPrefix
    )

    $adapter = [pscustomobject]@{
        PSTypeName       = 'IdLE.ExchangeOnlineAdapter'
        ConnectionPrefix = $ConnectionPrefix
    }

    # Every session has its own connection with its own command names. So a step cannot run with the permissions of
    # another session, and the connection of the host stays as it is.
    $adapter | Add-Member -MemberType ScriptMethod -Name Connect -Value {
        param([object] $AuthSession)

        $session = ConvertTo-IdleExchangeOnlineSession -AuthSession $AuthSession

        # Checked for every operation, because the host can open its connection after it created the provider.
        $prerequisites = Test-IdleExchangeOnlinePrerequisites -SkipConnection:($null -ne $session)
        if (-not $prerequisites.IsHealthy) {
            throw "ExchangeOnline provider operation cannot proceed. Required prerequisite(s) missing: $($prerequisites.MissingRequired -join ', ')`n$($prerequisites.Notes -join "`n")"
        }

        if ($null -eq $session) {
            return $this
        }

        # The same session always gets the same prefix. A new token is a new session.
        $text = 'AccessToken', 'Organization', 'UserPrincipalName' | ForEach-Object { [string]$session[$_] }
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
                return New-IdleExchangeOnlineAdapter -ConnectionPrefix $prefix
            }
        }

        $parameters = $session + @{
            Prefix                = $prefix
            # Only the commands of this provider, so that a connection needs less time and memory.
            CommandName           = @(
                'Get-Mailbox', 'Set-Mailbox', 'Get-MailboxAutoReplyConfiguration', 'Set-MailboxAutoReplyConfiguration'
                'Get-Recipient', 'Get-MailboxPermission', 'Add-MailboxPermission', 'Remove-MailboxPermission'
                'Get-RecipientPermission', 'Add-RecipientPermission', 'Remove-RecipientPermission'
            )
            ShowBanner            = $false
            SkipLoadingFormatData = $true
        }
        $null = $this.Invoke('Connect-ExchangeOnline', $parameters)
        $script:IdleExchangeOnlineTokenExpiry[$prefix] = Get-IdleExchangeOnlineTokenExpiry -AccessToken $session.AccessToken
        return New-IdleExchangeOnlineAdapter -ConnectionPrefix $prefix
    }

    $adapter | Add-Member -MemberType ScriptMethod -Name Invoke -Value {
        param(
            [string] $CommandName,

            [hashtable] $Parameters = @{},

            # Return $null if Exchange Online does not find the object. Only for commands that look for an object:
            # Exchange Online also reports "not found" if the account has no permission.
            [bool] $AllowNotFound
        )

        try {
            $command = $CommandName
            if (-not [string]::IsNullOrEmpty($this.ConnectionPrefix)) {
                $command = $CommandName.Replace('-', "-$($this.ConnectionPrefix)")

                # Exchange Online offers only the commands that the roles of the account allow.
                if ($null -eq (Get-Command -Name $command -ErrorAction SilentlyContinue)) {
                    throw 'The command is not available for this auth session. Check the Exchange roles of the account.'
                }
            }

            return & $command @Parameters -ErrorAction Stop
        }
        catch {
            $message = $_.Exception.Message
            if ($AllowNotFound -and $message -match 'couldn''t be found|not found|does not exist') {
                return $null
            }

            # The message must not contain a token.
            $safeMessage = $message -replace 'Bearer\s+[^\s]+', 'Bearer <REDACTED>' -replace 'token[^\s]*\s*=\s*[^\s,;]+', 'token=<REDACTED>'
            if ($Parameters.ContainsKey('AccessToken')) {
                $safeMessage = $safeMessage.Replace([string]$Parameters.AccessToken, '<REDACTED>')
            }

            $exception = [System.Exception]::new("Exchange Online command '$CommandName' failed | $safeMessage", $_.Exception)
            if ($message -match 'server[\s-]+side[\s-]+error|throttl|too[\s-]+many[\s-]+requests|service[\s-]+unavailable|temporarily[\s-]+unavailable|bad[\s-]+gateway') {
                $exception.Data['Idle.IsTransient'] = $true
            }
            throw $exception
        }
    }

    return $adapter
}
