Set-StrictMode -Version Latest

function Get-IdleSchemaKeyError {
    <#
    .SYNOPSIS
    Returns all unknown and missing keys of a value, including nested keys.

    .DESCRIPTION
    Static counterpart of ConvertTo-IdleSchemaValue: it compares only the keys with the key schema and collects all
    findings instead of stopping at the first one. Types and values are not checked, because templates are resolved
    when the plan is built.

    A key set to $null counts as absent, like during planning.

    .PARAMETER Schema
    Key schema hashtable.

    .PARAMETER Value
    Value from the workflow definition (templates not resolved).

    .PARAMETER Path
    Path used in error messages (e.g. 'With.Entitlement').

    .PARAMETER ErrorPrefix
    Context prefix used in error messages (e.g. "Step 'Disable' (type 'IdLE.Step.DisableIdentity'):").

    .PARAMETER ExcludedKeys
    Hashtable keys that are never accepted as additional keys (common keys of steps without a Provider).

    .OUTPUTS
    System.String (one message per finding, starting with WithKeyUnknown or WithKeyMissing).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable] $Schema,

        [Parameter()]
        [AllowNull()]
        [object] $Value,

        [Parameter(Mandatory)]
        [string] $Path,

        [Parameter(Mandatory)]
        [string] $ErrorPrefix,

        [Parameter()]
        [string[]] $ExcludedKeys = @()
    )

    $type = [string]$Schema['Type']

    if ($type -eq 'Array') {
        # Anything that is not a list is a value problem (or a template) and is left to planning.
        if ($Schema.ContainsKey('Items') -and $Value -is [System.Collections.IList]) {
            for ($index = 0; $index -lt $Value.Count; $index++) {
                Get-IdleSchemaKeyError -Schema $Schema['Items'] -Value $Value[$index] -Path "$Path[$index]" -ErrorPrefix $ErrorPrefix
            }
        }
        return
    }

    if ($type -ne 'Hashtable' -or -not $Schema.ContainsKey('Keys') -or $Value -isnot [System.Collections.IDictionary]) {
        return
    }

    # PSBase: a declared key may be called 'Keys' and would hide the property.
    $declared = [hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($key in $Schema['Keys'].PSBase.Keys) {
        $declared[[string]$key] = $Schema['Keys'][$key]
    }
    $declaredNames = @($declared.PSBase.Keys | Sort-Object)
    $supported = "Supported keys: $([string]::Join(', ', $declaredNames))."

    $present = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($inputKey in @($Value.PSBase.Keys | Sort-Object)) {
        $keyName = [string]$inputKey

        if (-not $declared.ContainsKey($keyName)) {
            if ($Schema['AllowAdditionalKeys'] -ne $true -or $ExcludedKeys -contains $keyName) {
                "WithKeyUnknown: $ErrorPrefix $Path.$keyName is not supported. $supported"
            }
            continue
        }

        if ($null -eq $Value[$inputKey]) {
            continue
        }

        $null = $present.Add($keyName)
        Get-IdleSchemaKeyError -Schema $declared[$keyName] -Value $Value[$inputKey] -Path "$Path.$keyName" -ErrorPrefix $ErrorPrefix
    }

    foreach ($name in $declaredNames) {
        if ($declared[$name]['Required'] -eq $true -and -not $present.Contains($name)) {
            "WithKeyMissing: $ErrorPrefix $Path.$name is required. $supported"
        }
    }
}
