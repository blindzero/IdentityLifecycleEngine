function Test-IdleCondition {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Context', Justification = 'Used for path resolution within nested helper functions.')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable] $Condition,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Context
    )

    # Evaluates a condition against the context. Test-IdleConditionSchema describes the groups and operators.
    #
    # A missing path is an error for every operator except Exists. Otherwise a guard such as NotContains, or
    # Contains inside None, would pass because its data is missing. Paths below State are the exception: the
    # producing step may not have run, so they resolve to $null.

    $schemaErrors = Test-IdleConditionSchema -Condition $Condition -StepName $null
    if (@($schemaErrors).Count -gt 0) {
        $msg = "Condition schema validation failed: {0}" -f ([string]::Join(' ', @($schemaErrors)))
        throw [System.ArgumentException]::new($msg, 'Condition')
    }

    # Returns the resolved path as an object with Value. The wrapper keeps lists with one entry a list.
    function Resolve-IdleConditionOperand {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $Path,

            [Parameter()]
            [switch] $AllowMissing
        )

        # Allow "context." prefix for readability in config files.
        $effectivePath = if ($Path.StartsWith('context.', [System.StringComparison]::OrdinalIgnoreCase)) { $Path.Substring(8) } else { $Path }

        $resolved = Resolve-IdlePath -Object $Context -Path $effectivePath
        $isStatePath = $effectivePath -eq 'State' -or $effectivePath.StartsWith('State.', [System.StringComparison]::OrdinalIgnoreCase)
        if (-not $resolved.Exists -and -not $AllowMissing -and -not $isStatePath) {
            throw [System.ArgumentException]::new(
                ("Condition path '{0}' does not exist. For an optional value, check it with Exists first: All = @( @{{ Exists = '{0}' }}, ... )." -f $effectivePath),
                'Condition'
            )
        }

        return $resolved
    }

    function Test-IdleConditionNode {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)]
            [ValidateNotNull()]
            [System.Collections.IDictionary] $Node
        )

        # The schema check makes sure that a node has exactly one key.
        $name = [string]@($Node.PSBase.Keys)[0]
        $definition = $Node[$name]

        switch ($name) {
            'All' {
                foreach ($child in @($definition)) { if (-not (Test-IdleConditionNode -Node $child)) { return $false } }
                return $true
            }
            'Any' {
                foreach ($child in @($definition)) { if (Test-IdleConditionNode -Node $child) { return $true } }
                return $false
            }
            'None' {
                foreach ($child in @($definition)) { if (Test-IdleConditionNode -Node $child) { return $false } }
                return $true
            }
            'Exists' {
                $path = if ($definition -is [string]) { $definition } else { [string]$definition['Path'] }
                $value = (Resolve-IdleConditionOperand -Path $path -AllowMissing).Value

                # A list exists if it has at least one entry.
                if ($value -is [System.Collections.IEnumerable] -and $value -isnot [string] -and $value -isnot [System.Collections.IDictionary]) {
                    return @($value | Where-Object { $null -ne $_ }).Count -gt 0
                }
                return $null -ne $value
            }
        }

        $actual = (Resolve-IdleConditionOperand -Path ([string]$definition['Path'])).Value

        # Values are compared as strings, not case-sensitive. This does not depend on the types that a provider returns.
        switch ($name) {
            'Equals' { return [string]$actual -eq [string]$definition['Value'] }
            'NotEquals' { return [string]$actual -ne [string]$definition['Value'] }
            'In' { return @(@($definition['Values']) | ForEach-Object { [string]$_ }) -contains [string]$actual }
            { $_ -in 'Contains', 'NotContains' } {
                if ($actual -is [System.Collections.IDictionary]) {
                    throw [System.ArgumentException]::new("$name operator requires Path to resolve to a list/array, not a hashtable/dictionary.", 'Condition')
                }
                if ($null -ne $actual -and ($actual -isnot [System.Collections.IEnumerable] -or $actual -is [string])) {
                    throw [System.ArgumentException]::new("$name operator requires Path to resolve to a list, but got '$($actual.GetType().Name)'.", 'Condition')
                }
                $found = $null -ne $actual -and @($actual | ForEach-Object { [string]$_ }) -contains [string]$definition['Value']
                return $found -eq ($name -eq 'Contains')
            }
            { $_ -in 'Like', 'NotLike' } {
                if ($actual -is [System.Collections.IDictionary]) {
                    throw [System.ArgumentException]::new("$name operator cannot evaluate a hashtable/dictionary. Use a list/array or scalar value.", 'Condition')
                }
                # For a list, one entry that matches is enough.
                $found = $null -ne $actual -and @($actual | Where-Object { [string]$_ -like [string]$definition['Pattern'] }).Count -gt 0
                return $found -eq ($name -eq 'Like')
            }
        }
    }

    return (Test-IdleConditionNode -Node $Condition)
}
