function Test-IdleConditionSchema {
    <#
    .SYNOPSIS
    Checks the structure of a condition and returns all errors.

    .DESCRIPTION
    A node has exactly one key: a group with a list of nodes, or an operator. Unknown keys are errors.

    - Groups: All, Any, None
    - Equals, NotEquals, Contains, NotContains = @{ Path = '<path>'; Value = <value> }
    - In = @{ Path = '<path>'; Values = <list or value> }
    - Like, NotLike = @{ Path = '<path>'; Pattern = '<pattern>' }
    - Exists = '<path>' or @{ Path = '<path>' }

    ScriptBlocks are not checked here, see Assert-IdleNoScriptBlock.

    .PARAMETER Condition
    Condition of the workflow.

    .PARAMETER StepName
    Name of the step, for the error messages.

    .OUTPUTS
    System.Collections.Generic.List[string]
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable] $Condition,

        [Parameter()]
        [AllowNull()]
        [string] $StepName
    )

    $groups = @('All', 'Any', 'None')

    # Operator -> its keys.
    $operators = [ordered]@{
        Equals      = @('Path', 'Value')
        NotEquals   = @('Path', 'Value')
        Exists      = @('Path')
        In          = @('Path', 'Values')
        Contains    = @('Path', 'Value')
        NotContains = @('Path', 'Value')
        Like        = @('Path', 'Pattern')
        NotLike     = @('Path', 'Pattern')
    }

    $errors = [System.Collections.Generic.List[string]]::new()

    function Test-IdleConditionNodeSchema {
        param(
            [AllowNull()]
            [object] $Node,

            [string] $NodePath
        )

        if ($Node -isnot [System.Collections.IDictionary]) {
            $errors.Add("${NodePath}: Condition node must be a hashtable/dictionary.")
            return
        }

        $groupKeys = @($groups | Where-Object { $Node.Contains($_) })
        $operatorKeys = @($operators.Keys | Where-Object { $Node.Contains($_) })
        $operatorList = $operators.Keys -join '/'

        if ($groupKeys.Count -gt 0 -and $operatorKeys.Count -gt 0) {
            $errors.Add("${NodePath}: Condition node must be either a group (All/Any/None) or an operator ($operatorList), not both.")
            return
        }
        if ($groupKeys.Count + $operatorKeys.Count -eq 0) {
            $errors.Add("${NodePath}: Condition node must specify one group (All/Any/None) or one operator ($operatorList).")
            return
        }
        if ($groupKeys.Count + $operatorKeys.Count -gt 1) {
            $errors.Add("${NodePath}: Condition node must specify exactly one group/operator key.")
            return
        }

        $name = @($groupKeys + $operatorKeys)[0]
        $unknownKeys = @($Node.PSBase.Keys | Where-Object { $_ -ne $name })
        if ($unknownKeys.Count -gt 0) {
            foreach ($key in $unknownKeys) { $errors.Add("${NodePath}: Unknown key '$key' in condition node.") }
            return
        }

        $value = $Node[$name]
        $path = "$NodePath.$name"

        if ($groupKeys.Count -gt 0) {
            if ($null -eq $value) {
                $errors.Add("${path}: Group value must not be null and must contain at least one condition.")
                return
            }
            if ($value -isnot [System.Collections.IEnumerable] -or $value -is [string]) {
                $errors.Add("${path}: Group value must be an array/list of condition nodes.")
                return
            }

            $children = @($value)
            if ($children.Count -eq 0) { $errors.Add("${path}: Group must contain at least one condition node.") }
            for ($i = 0; $i -lt $children.Count; $i++) {
                Test-IdleConditionNodeSchema -Node $children[$i] -NodePath "$path[$i]"
            }
            return
        }

        if ($name -eq 'Exists' -and $value -is [string]) {
            if ([string]::IsNullOrWhiteSpace($value)) { $errors.Add("${path}: Exists path must be a non-empty string.") }
            return
        }

        $keys = $operators[$name]
        if ($value -isnot [System.Collections.IDictionary]) {
            $expected = if ($name -eq 'Exists') { 'a string path or a hashtable with key Path' } else { "a hashtable with keys $($keys -join ' and ')" }
            $errors.Add("${path}: $name must be $expected.")
            return
        }

        foreach ($key in $value.PSBase.Keys) {
            if ($keys -notcontains [string]$key) { $errors.Add("${path}: Unknown key '$key'. Allowed: $($keys -join ', ').") }
        }
        if ([string]::IsNullOrWhiteSpace([string]$value['Path'])) { $errors.Add("${path}: Missing or empty Path.") }
        foreach ($key in $keys) {
            if ($key -ne 'Path' -and -not $value.Contains($key)) { $errors.Add("${path}: Missing $key.") }
        }

        if ($name -eq 'In' -and $value.Contains('Values')) {
            if ($null -eq $value['Values']) { $errors.Add("${path}: Values must not be null.") }
            elseif ($value['Values'] -is [System.Collections.IDictionary]) { $errors.Add("${path}: Values must be a list/array (or scalar), not a dictionary.") }
        }
    }

    $label = if ([string]::IsNullOrWhiteSpace($StepName)) { 'Step' } else { "Step '$StepName'" }
    Test-IdleConditionNodeSchema -Node $Condition -NodePath "${label}: Condition"

    return , $errors
}
