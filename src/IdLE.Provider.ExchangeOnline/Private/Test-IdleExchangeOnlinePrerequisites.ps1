Set-StrictMode -Version Latest

function Test-IdleExchangeOnlinePrerequisites {
    <#
    .SYNOPSIS
    Checks if the Exchange Online prerequisites are available.

    .DESCRIPTION
    Checks the module ExchangeOnlineManagement and the connection of the host. Does not throw: the provider writes a
    warning when it is created, and fails when a method is called.

    .PARAMETER SkipConnection
    Does not check the connection of the host. The provider opens its own one for an auth session.

    .OUTPUTS
    PSCustomObject with PSTypeName 'IdLE.PrerequisitesResult'
    - PSTypeName: 'IdLE.PrerequisitesResult'
    - ProviderName: 'ExchangeOnlineProvider'
    - IsHealthy: $true if all required prerequisites are met
    - MissingRequired: array of missing required modules/components
    - MissingOptional: array of missing optional modules/components
    - Notes: array of additional notes or recommendations
    - CheckedAt: datetime when the check was performed

    .EXAMPLE
    $prereqs = Test-IdleExchangeOnlinePrerequisites
    if (-not $prereqs.IsHealthy) {
        Write-Warning "ExchangeOnline prerequisites check failed: $($prereqs.MissingRequired -join ', ')"
    }
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [switch] $SkipConnection
    )

    $missingRequired = @()
    $missingOptional = @()
    $notes = @()

    # PowerShell imports an installed module when it looks for one of its commands.
    if ($null -eq (Get-Command -Name 'Connect-ExchangeOnline' -ErrorAction SilentlyContinue)) {
        $missingRequired += 'ExchangeOnlineManagement'
        $notes += 'The ExchangeOnlineManagement PowerShell module is required for all Exchange Online provider operations.'
        $notes += 'Install it: Install-Module -Name ExchangeOnlineManagement -MinimumVersion 3.2.0 -Scope CurrentUser'
        $notes += 'If it is installed, import it: Import-Module ExchangeOnlineManagement'
    }
    # Get-Mailbox exists only after Connect-ExchangeOnline.
    elseif (-not $SkipConnection -and $null -eq (Get-Command -Name 'Get-Mailbox' -ErrorAction SilentlyContinue)) {
        $missingRequired += 'ExchangeOnlineSession'
        $notes += "No active Exchange Online session detected ('Get-Mailbox' is not available)."
        $notes += "The auth session type 'HostProcess' uses the connection of the host. Open it first: Connect-ExchangeOnline -UserPrincipalName admin@contoso.com"
        $notes += "Or let the AuthSessionBroker return an access token for 'https://outlook.office365.com/.default', with Organization or UserPrincipalName."
    }

    $isHealthy = ($missingRequired.Count -eq 0)

    return [pscustomobject]@{
        PSTypeName       = 'IdLE.PrerequisitesResult'
        ProviderName     = 'ExchangeOnlineProvider'
        IsHealthy        = $isHealthy
        MissingRequired  = $missingRequired
        MissingOptional  = $missingOptional
        Notes            = $notes
        CheckedAt        = [datetime]::UtcNow
    }
}
