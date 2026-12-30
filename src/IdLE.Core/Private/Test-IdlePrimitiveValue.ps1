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

    # Numbers, dates, GUIDs and enums. Other value types, for example DictionaryEntry or a type of the host, can contain
    # data that must be copied and redacted. This is also true if they can be formatted.
    $type = $Value.GetType()
    return ($Value -is [string] -or
        $type.IsPrimitive -or
        $type.IsEnum -or
        ($Value -is [ValueType] -and $Value -is [System.IFormattable] -and $type.Assembly -eq [object].Assembly))
}
