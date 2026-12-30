function Copy-IdleRedactedObject {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RedactionMarker', Justification = 'Used within nested helper functions for redaction output.')]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $Value,

        [Parameter()]
        [AllowNull()]
        [string[]] $RedactedKeys,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string] $RedactionMarker = '[REDACTED]'
    )

    # Default key list aligned with Issue #48 acceptance criteria.
    # Keep this list conservative (exact match) to avoid accidental over-redaction.
    # Note: These fields are redacted when objects pass through logging/eventing paths.
    # They do NOT prevent direct access when explicitly requested (e.g., AllowPlainTextPasswordOutput).
    # Redaction protects against accidental leakage, not intentional access by callers.
    $defaultKeys = @(
        'password',
        'passphrase',
        'secret',
        'token',
        'apikey',
        'apiKey',
        'clientSecret',
        'accessToken',
        'refreshToken',
        'credential',
        'privateKey',
        'AccountPassword',
        'AccountPasswordAsPlainText',
        'GeneratedAccountPasswordPlainText',
        'GeneratedAccountPasswordProtected'
    )

    $effectiveKeys = if ($null -ne $RedactedKeys -and $RedactedKeys.Count -gt 0) {
        $RedactedKeys
    }
    else {
        $defaultKeys
    }

    function Test-IdleRedactionKeyMatch {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $Name
        )

        foreach ($k in $effectiveKeys) {
            if ($null -eq $k) {
                continue
            }

            if ([string]::Equals($Name, $k, [System.StringComparison]::OrdinalIgnoreCase)) {
                return $true
            }
        }

        return $false
    }

    function Get-IdlePrimaryTypeName {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [object] $Object
        )

        # Preserve the original PSTypeName when present (e.g., 'IdLE.Event').
        # We intentionally skip default CLR / PowerShell type names.
        foreach ($t in $Object.PSObject.TypeNames) {
            if ([string]::IsNullOrWhiteSpace($t)) {
                continue
            }

            if ($t -eq 'System.Object' -or
                $t -eq 'System.Management.Automation.PSCustomObject' -or
                $t -like 'System.*') {
                continue
            }

            return $t
        }

        return $null
    }

    function Copy-IdleRedactedInternal {
        [CmdletBinding()]
        param(
            [Parameter()]
            [AllowNull()]
            [object] $InnerValue,

            # Objects from the root to InnerValue. An object that contains itself is a cycle, but the same object may be
            # used in several places.
            [Parameter()]
            [object[]] $Ancestors = @()
        )

        if ($null -eq $InnerValue) {
            return $null
        }

        # Always redact sensitive runtime types regardless of key name.
        if ($InnerValue -is [pscredential] -or $InnerValue -is [securestring]) {
            return $RedactionMarker
        }

        # Redact ScriptBlocks to avoid complex nested structures and potential cycles
        if ($InnerValue -is [scriptblock]) {
            return $RedactionMarker
        }

        # Primitive / immutable-ish types can be returned as-is.
        if (Test-IdlePrimitiveValue -Value $InnerValue) {
            return $InnerValue
        }

        foreach ($ancestor in $Ancestors) {
            if ([object]::ReferenceEquals($ancestor, $InnerValue)) {
                # Conservative: do not try to represent cycles in exports/events.
                return $RedactionMarker
            }
        }
        $Ancestors += , $InnerValue

        # IDictionary -> clone recursively. Keep deterministic ordering where possible.
        if ($InnerValue -is [System.Collections.IDictionary]) {
            $isOrdered = $InnerValue -is [System.Collections.Specialized.OrderedDictionary]
            $copy = if ($isOrdered) { [ordered]@{} } else { @{} }

            $keys = @($InnerValue.PSBase.Keys)

            if (-not $isOrdered) {
                # Deterministic ordering for regular dictionaries / hashtables.
                $keys = $keys | Sort-Object -Property { [string] $_ }
            }

            foreach ($k in $keys) {
                $keyName = [string] $k
                if (Test-IdleRedactionKeyMatch -Name $keyName) {
                    $copy[$k] = $RedactionMarker
                    continue
                }

                $copy[$k] = Copy-IdleRedactedInternal -InnerValue $InnerValue[$k] -Ancestors $Ancestors
            }

            return $copy
        }

        # Enumerables (except string) -> clone recursively.
        if (Test-IdleEnumerableValue -Value $InnerValue) {
            $items = [System.Collections.Generic.List[object]]::new()
            foreach ($item in $InnerValue) {
                $items.Add((Copy-IdleRedactedInternal -InnerValue $item -Ancestors $Ancestors))
            }
            # The unary comma keeps empty, single-element and nested arrays intact.
            return , $items.ToArray()
        }

        # Objects -> copy public properties into a stable PSCustomObject.
        $props = $InnerValue.PSObject.Properties |
            Where-Object { $_.MemberType -eq 'NoteProperty' -or $_.MemberType -eq 'Property' }

        if ($null -ne $props -and @($props).Count -gt 0) {
            $map = [ordered]@{}

            # Preserve PSTypeName for objects like IdLE.Event to keep tests and consumers stable.
            $primaryType = Get-IdlePrimaryTypeName -Object $InnerValue
            if ($null -ne $primaryType) {
                $map.PSTypeName = $primaryType
            }

            # Deterministic property order.
            foreach ($p in ($props | Sort-Object -Property Name)) {
                if (Test-IdleRedactionKeyMatch -Name $p.Name) {
                    $map[$p.Name] = $RedactionMarker
                    continue
                }

                $map[$p.Name] = Copy-IdleRedactedInternal -InnerValue $p.Value -Ancestors $Ancestors
            }

            return [pscustomobject] $map
        }

        # Fallback: keep representation stable without exporting runtime handles.
        return [string] $InnerValue
    }

    return Copy-IdleRedactedInternal -InnerValue $Value
}
