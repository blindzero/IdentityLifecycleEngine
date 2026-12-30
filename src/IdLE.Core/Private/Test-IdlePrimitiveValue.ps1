Set-StrictMode -Version Latest

function Test-IdlePrimitiveValue {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $Value
    )

    if ($null -eq $Value) {
        return $false
    }

    # Numbers, dates, GUIDs and enums are value types that can be formatted. Other value types, for example
    # DictionaryEntry, contain data that must be copied and redacted.
    return ($Value -is [string] -or
        $Value -is [bool] -or
        ($Value -is [ValueType] -and $Value -is [System.IFormattable]))
}
