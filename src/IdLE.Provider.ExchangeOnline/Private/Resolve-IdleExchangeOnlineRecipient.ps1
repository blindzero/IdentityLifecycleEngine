function Resolve-IdleExchangeOnlineRecipient {
    <#
    .SYNOPSIS
    Reads the identifiers of a recipient.

    .PARAMETER Adapter
    Adapter of the connection.

    .PARAMETER Identity
    UPN, address, name or GUID.

    .OUTPUTS
    Hashtable, or $null if the recipient is not found or not unique.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object] $Adapter,

        [Parameter(Mandatory)]
        [string] $Identity
    )

    # Exchange can return all recipients for an identity that does not exist, so more than one result means "not found".
    # ResultSize limits the output and causes a warning in this case.
    $recipients = @($Adapter.Invoke('Get-Recipient', @{ Identity = $Identity; ResultSize = 2; WarningAction = 'SilentlyContinue' }, $true))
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
