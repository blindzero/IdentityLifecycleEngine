function Get-IdleADKeyType {
    <#
    .SYNOPSIS
    Returns the type of the key of a user: GUID, UPN or sAMAccountName.

    .PARAMETER Key
    Key from the workflow.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string] $Key
    )

    $guid = [guid]::Empty
    if ([guid]::TryParse($Key, [ref] $guid)) { return 'GUID' }
    if ($Key.Contains('@')) { return 'UPN' }
    return 'sAMAccountName'
}
