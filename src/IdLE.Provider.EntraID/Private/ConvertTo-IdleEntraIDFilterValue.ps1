function ConvertTo-IdleEntraIDFilterValue {
    <#
    .SYNOPSIS
    Escapes a text for use inside a quoted value of an OData $filter in a URL.

    .DESCRIPTION
    OData requires that a single quote inside a quoted value is doubled. After that, the text is URL-encoded.

    .PARAMETER Value
    The text to escape.

    .OUTPUTS
    System.String

    .EXAMPLE
    ConvertTo-IdleEntraIDFilterValue -Value "pat.o'brien@contoso.com"
    # Returns: pat.o%27%27brien%40contoso.com
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Value
    )

    return [System.Uri]::EscapeDataString($Value.Replace("'", "''"))
}
