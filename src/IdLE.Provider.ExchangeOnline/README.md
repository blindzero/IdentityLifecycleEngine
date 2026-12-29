# IdLE.Provider.ExchangeOnline

Exchange Online mailbox provider for IdLE.

## Quick Start

```powershell
# Import IdLE (includes the Exchange Online provider)
Import-Module IdLE

# Host establishes Exchange Online session (delegated or app-only)
Connect-ExchangeOnline -UserPrincipalName admin@contoso.com

# Broker that returns no session object: the provider uses the connection above
$authSessionBroker = [pscustomobject]@{}
$authSessionBroker | Add-Member -MemberType ScriptMethod -Name AcquireAuthSession -Value { param($Name, $Options) $null }

# Use in workflows
$providers = @{
    ExchangeOnline    = New-IdleExchangeOnlineProvider
    AuthSessionBroker = $authSessionBroker
}
$plan = New-IdlePlan -WorkflowPath '.\leaver.psd1' -Request $request -Providers $providers
```

## Prerequisites

- PowerShell 7.0+
- ExchangeOnlineManagement module v3.1.0 or later (`Install-Module ExchangeOnlineManagement -MinimumVersion 3.1.0`)
- Authenticated Exchange Online session (host-managed)
- App-only authentication: `-CertificateThumbprint` works only on Windows, `-CertificateFilePath` on all platforms

## Documentation

See the main IdLE documentation for:
- Full usage guide and examples
- Capabilities and mailbox steps
- Authentication patterns (delegated + app-only)
- Required permissions
- Troubleshooting
