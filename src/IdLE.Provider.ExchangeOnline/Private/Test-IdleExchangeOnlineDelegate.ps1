function Test-IdleExchangeOnlineDelegate {
    <#
    .SYNOPSIS
    Tests if a user is in a list of delegates that Exchange Online returned.

    .DESCRIPTION
    Exchange Online returns a delegate as UPN, name or GUID, depending on the permission and the type of the delegate.
    The text is compared first. Only if it does not match, the entries are resolved with Get-Recipient and compared by
    their identifiers.

    .PARAMETER Adapter
    Exchange Online adapter with the method ResolveRecipient.

    .PARAMETER CurrentEntry
    Delegates as returned by Exchange Online.

    .PARAMETER AssignedUser
    User from the workflow.

    .PARAMETER ConnectionPrefix
    Prefix of the connection (Connect of the adapter). Empty: the connection of the host.

    .PARAMETER Cache
    Resolved recipients, shared by all calls for one mailbox.

    .OUTPUTS
    PSCustomObject with IsPresent and Unresolved (entries of CurrentEntry that cannot be resolved).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Adapter,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]] $CurrentEntry,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $AssignedUser,

        [Parameter()]
        [AllowNull()]
        [string] $ConnectionPrefix,

        [Parameter(Mandatory)]
        [hashtable] $Cache
    )

    if ($CurrentEntry.Count -eq 0 -or $CurrentEntry -contains $AssignedUser) {
        return [pscustomobject]@{ IsPresent = $CurrentEntry.Count -gt 0; Unresolved = @() }
    }

    foreach ($name in @($CurrentEntry) + $AssignedUser) {
        if (-not $Cache.ContainsKey($name)) {
            $Cache[$name] = $Adapter.ResolveRecipient($name, $ConnectionPrefix)
        }
    }

    # The user can be unknown to Get-Recipient. The text can still match an identifier of a resolved entry.
    $userIdentifiers = @($AssignedUser)
    if ($null -ne $Cache[$AssignedUser]) {
        $userIdentifiers += $Cache[$AssignedUser]['Guid']
    }

    $unresolved = @()
    foreach ($entry in $CurrentEntry) {
        $recipient = $Cache[$entry]
        if ($null -eq $recipient) {
            $unresolved += $entry
            continue
        }
        foreach ($identifier in $recipient.Values) {
            if ($userIdentifiers -contains $identifier) {
                return [pscustomobject]@{ IsPresent = $true; Unresolved = @() }
            }
        }
    }

    return [pscustomobject]@{ IsPresent = $false; Unresolved = $unresolved }
}
