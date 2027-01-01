function ConvertTo-IdleADFilterValue {
    <#
    .SYNOPSIS
    Escapes a value for the parameter Filter of the ActiveDirectory commands.

    .PARAMETER Value
    Value inside of single quotes in the filter.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Value
    )

    # Special characters of LDAP filters, then the quote of the PowerShell filter.
    return ($Value -replace '[\\*()\0]', { '\{0:x2}' -f [int]$_.Value[0] }).Replace("'", "''")
}
