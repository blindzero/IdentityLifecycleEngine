Set-StrictMode -Version Latest

function ConvertTo-IdleCanonicalData {
    <#
    .SYNOPSIS
    Returns a copy of a data object with a stable key order.

    .DESCRIPTION
    Hashtables enumerate their keys in a different order in every process. This function sorts the keys of all nested
    dictionaries and objects (ordinal, culture-independent), so that equal data always serializes to equal JSON.
    Arrays keep their order, and empty or single-element arrays stay arrays.

    .PARAMETER Value
    Data-only value, already redacted (see Copy-IdleRedactedObject).

    .OUTPUTS
    The canonical copy.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $Value
    )

    if ($null -eq $Value -or (Test-IdlePrimitiveValue -Value $Value)) {
        return $Value
    }

    $entries = $null
    if ($Value -is [System.Collections.IDictionary]) {
        $entries = [System.Collections.Generic.SortedDictionary[string, object]]::new([System.StringComparer]::Ordinal)
        foreach ($key in $Value.PSBase.Keys) {
            $entries[[string]$key] = $Value[$key]
        }
    }
    elseif (Test-IdleEnumerableValue -Value $Value) {
        $items = [System.Collections.Generic.List[object]]::new()
        foreach ($item in $Value) {
            $items.Add((ConvertTo-IdleCanonicalData -Value $item))
        }
        return , $items.ToArray()
    }
    elseif ($Value -is [System.Management.Automation.PSCustomObject]) {
        $entries = [System.Collections.Generic.SortedDictionary[string, object]]::new([System.StringComparer]::Ordinal)
        foreach ($property in $Value.PSObject.Properties) {
            $entries[$property.Name] = $property.Value
        }
    }
    else {
        return $Value
    }

    $map = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::Ordinal)
    foreach ($entry in $entries.GetEnumerator()) {
        $map.Add($entry.Key, (ConvertTo-IdleCanonicalData -Value $entry.Value))
    }
    return $map
}
