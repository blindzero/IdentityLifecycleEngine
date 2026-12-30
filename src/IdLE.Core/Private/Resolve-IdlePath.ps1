Set-StrictMode -Version Latest

function Resolve-IdlePath {
    <#
    .SYNOPSIS
    Resolves a dotted path and reports whether it exists. Used for conditions, templates and views.

    .DESCRIPTION
    Returns the value in a wrapper object, so that a list with zero or one entry stays a list and a missing path
    can be told apart from an existing value that is $null.

    A segment after a list reads the property from every entry (e.g. 'Entitlements.Id'). For an empty list such a
    path exists and resolves to an empty list. For a list with entries it exists if at least one entry has the
    property.

    .PARAMETER Object
    Root object (dictionary or object) the path starts at.

    .PARAMETER Path
    Dotted path without the 'context.' prefix.

    .OUTPUTS
    PSCustomObject with Exists and Value.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $Object,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Path
    )

    $missing = [pscustomobject]@{ Exists = $false; Value = $null }

    $current = $Object
    foreach ($segment in ($Path -split '\.')) {
        if ($null -eq $current) {
            return $missing
        }

        if ($current -is [System.Collections.IDictionary]) {
            if (-not $current.Contains($segment)) {
                return $missing
            }
            $current = $current[$segment]
            continue
        }

        # A property of the object itself wins over the properties of its entries (e.g. Count of a list).
        $property = $current.PSObject.Properties[$segment]
        if ($null -ne $property) {
            $current = $property.Value
            continue
        }

        if ($current -isnot [System.Collections.IEnumerable] -or $current -is [string]) {
            return $missing
        }

        $entryCount = 0
        $found = $false
        $values = [System.Collections.Generic.List[object]]::new()
        foreach ($entry in $current) {
            $entryCount++
            if ($null -eq $entry) { continue }

            $value = $null
            if ($entry -is [System.Collections.IDictionary]) {
                if ($entry.Contains($segment)) {
                    $found = $true
                    $value = $entry[$segment]
                }
            }
            else {
                $entryProperty = $entry.PSObject.Properties[$segment]
                if ($null -ne $entryProperty) {
                    $found = $true
                    $value = $entryProperty.Value
                }
            }
            $values.Add($value)
        }

        if ($entryCount -gt 0 -and -not $found) {
            return $missing
        }

        $current = $values.ToArray()
    }

    return [pscustomobject]@{ Exists = $true; Value = $current }
}
