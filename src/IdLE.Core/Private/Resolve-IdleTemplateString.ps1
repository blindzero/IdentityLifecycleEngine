function Resolve-IdleTemplateString {
    <#
    .SYNOPSIS
    Resolves template placeholders in a string using request context.

    .DESCRIPTION
    Scans a string for {{...}} placeholders and resolves them against the request object.
    Only allowlisted request roots are permitted for security.

    Template syntax:
    - Placeholder format: {{<Path>}}
    - Path is a dot-separated property path
    - Multiple placeholders are supported in one string

    Allowed roots (security boundary):
    - Request.Intent.* (canonical caller-provided action inputs)
    - Request.Context.* (read-only associated context)
    - Request.IdentityKeys.*
    - Request.LifecycleEvent
    - Request.CorrelationId
    - Request.Actor
    - State.<StepName>.* (only with -State or -DeferState; values published by earlier steps during execution)

    State placeholders (see docs/extend/steps.md):
    - Planning (-DeferState): a string that contains a State placeholder is validated and returned unchanged;
      its Request placeholders must resolve. The caller records the string for execution-time resolution.
    - Execution (-State): the original string is resolved against Request and State in one pass.

    Escaping:
    - \{{ → literal {{ (backslash escapes the opening braces when not followed by a valid allowed-root template path+}})
    - \{{path}} where path is a valid allowed-root path treats \ as a literal character and resolves the template normally
      (e.g. DOMAIN\{{Request.IdentityKeys.sAMAccountName}} → DOMAIN\<resolved value>)
    - \{{Request.InvalidRoot}} or \{{Request..Bad}} → escaped to literal {{...}} (invalid paths are never treated as templates)

    .PARAMETER Value
    The string value to resolve. If not a string, returns the value unchanged.

    .PARAMETER Request
    The request object providing context for template resolution.

    .PARAMETER StepName
    The name of the step being processed (for error messages).

    .PARAMETER State
    State published by earlier steps (step name -> State hashtable). Enables the State root.

    .PARAMETER DeferState
    Planning mode: return strings that contain State placeholders unchanged (after validation).

    .OUTPUTS
    For pure placeholders (single placeholder with no surrounding text), returns the resolved value with its original type preserved (string, bool, int, datetime, guid, etc.).
    For mixed strings (string interpolation with multiple placeholders or surrounding text), returns a string with placeholders replaced.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Request', Justification = 'Used inside nested scriptblock $resolvePath; PSSA does not track parameter usage across nested scriptblock boundaries.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'State', Justification = 'Used inside nested scriptblock $resolvePath; PSSA does not track parameter usage across nested scriptblock boundaries.')]
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $Value,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Request,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $StepName,

        [Parameter()]
        [AllowNull()]
        [System.Collections.IDictionary] $State,

        [Parameter()]
        [switch] $DeferState
    )

    if ($null -eq $Value) {
        return $null
    }

    if ($Value -isnot [string]) {
        return $Value
    }

    $stringValue = [string]$Value

    # Quick exit: no template markers present
    if ($stringValue -notlike '*{{*' -and $stringValue -notlike '*}}*') {
        return $stringValue
    }

    # Define validation constants used in multiple paths
    $pathValidationPattern = '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)*$'
    $allowedRoots = @('Request.Intent', 'Request.Context', 'Request.IdentityKeys', 'Request.LifecycleEvent', 'Request.CorrelationId', 'Request.Actor')
    if ($DeferState -or $PSBoundParameters.ContainsKey('State')) {
        $allowedRoots += 'State'
    }

    # Helper function to validate path pattern
    $validatePath = {
        param([string]$Path)
        if ($Path -notmatch $pathValidationPattern) {
            throw [System.ArgumentException]::new(
                ("Template path error in step '{0}': Invalid path pattern '{1}'. Paths must use dot-separated identifiers (letters, numbers, underscores) with no spaces or special characters." -f $StepName, $Path),
                'Workflow'
            )
        }
    }

    # Helper function to validate allowed roots
    $validateAllowedRoot = {
        param([string]$Path)
        $isAllowed = $false
        foreach ($root in $allowedRoots) {
            if ($Path -eq $root -or $Path.StartsWith("$root.")) {
                $isAllowed = $true
                break
            }
        }
        if (-not $isAllowed) {
            throw [System.ArgumentException]::new(
                ("Template security error in step '{0}': Path '{1}' is not allowed. Only these roots are permitted: {2}" -f $StepName, $Path, ([string]::Join(', ', $allowedRoots))),
                'Workflow'
            )
        }
    }

    # Helper function to resolve a template path to its value
    $resolvePath = {
        param([string]$Path)

        # The pipeline makes $null of an empty list, and the entry itself of a list with one entry.
        $roots = @{ Request = $Request; State = $State }
        $resolvedValue = (Resolve-IdlePath -Object $roots -Path $Path).Value | ForEach-Object { $_ }

        # Fail fast on null/missing values
        if ($null -eq $resolvedValue -and $Path.StartsWith('State.')) {
            throw [System.ArgumentException]::new(
                ("StateReferenceUnresolved: Step '{0}': Path '{1}' resolved to null or does not exist. The producing step did not run, did not complete or did not return this value; guard the step with a Precondition (Exists) if the producer is optional." -f $StepName, $Path),
                'Workflow'
            )
        }
        if ($null -eq $resolvedValue) {
            throw [System.ArgumentException]::new(
                ("Template resolution error in step '{0}': Path '{1}' resolved to null or does not exist. Ensure the request contains all required values." -f $StepName, $Path),
                'Workflow'
            )
        }

        return $resolvedValue
    }

    # Helper function to validate resolved value is a scalar type
    $validateScalarType = {
        param([object]$Value, [string]$Path, [bool]$AllowComplexForInterpolation = $false)
        
        # Security checks apply regardless of interpolation mode (defense in depth)
        # Explicitly reject dangerous/executable types
        if ($Value -is [scriptblock]) {
            throw [System.ArgumentException]::new(
                ("Template security error in step '{0}': Path '{1}' resolved to a ScriptBlock. ScriptBlocks are not allowed in template resolution." -f $StepName, $Path),
                'Workflow'
            )
        }
        
        # Reject credential types (should be handled via AuthSessionBroker, not templates)
        if ($Value -is [System.Management.Automation.PSCredential] -or
            $Value -is [System.Security.SecureString]) {
            throw [System.ArgumentException]::new(
                ("Template security error in step '{0}': Path '{1}' resolved to a credential type ('{2}'). Credentials must not be passed through templates. Use AuthSessionBroker for authentication." -f $StepName, $Path, ($Value.GetType().FullName)),
                'Workflow'
            )
        }
        
        # For mixed templates (string interpolation), use simpler validation
        if ($AllowComplexForInterpolation) {
            if ($Value -is [hashtable] -or
                $Value -is [System.Collections.IDictionary] -or
                $Value -is [array] -or
                ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string])) {
                throw [System.ArgumentException]::new(
                    ("Template type error in step '{0}': Path '{1}' resolved to a non-scalar value (hashtable/array/object). Templates only support scalar values (string, number, bool, datetime, guid). Use an explicit mapping step or host-side pre-flattening." -f $StepName, $Path),
                    'Workflow'
                )
            }
        }
        else {
            # For pure placeholders, validate scalar types
            # Accept: primitives (int, bool, etc.), string, datetime, guid, enums
            # Reject: collections, PSCustomObject, complex reference types
            
            $isScalar = $false
            
            if ($Value -is [string]) {
                # String is a fundamental data type
                $isScalar = $true
            }
            elseif ($Value.GetType().IsValueType) {
                # Value types: primitives (int, bool, etc.), structs (datetime, guid, timespan), enums
                $isScalar = $true
            }
            
            if (-not $isScalar) {
                throw [System.ArgumentException]::new(
                    ("Template type error in step '{0}': Path '{1}' resolved to a non-scalar value (unsupported type: '{2}'). Templates only support scalar values (string, numeric primitives, bool, datetime, guid, enum). Use an explicit mapping step or host-side pre-flattening." -f $StepName, $Path, ($Value.GetType().FullName)),
                    'Workflow'
                )
            }
        }
    }

    # Escape sequence normalization: \{{ (not followed by a valid allowed-root template path+}}) → literal {{.
    # Use a Unicode Private Use Area character as placeholder so template matching does not see the
    # escaped braces. This character is extremely unlikely to appear in real workflow configuration.
    $litOpenPlaceholder = [string][char]0xE001
    $backslashEscapePattern = Get-IdleTemplateEscapePattern -IncludeState:($allowedRoots -contains 'State')
    $normalizedValue = if ($stringValue -match '\\{{') {
        [regex]::Replace($stringValue, $backslashEscapePattern, $litOpenPlaceholder)
    } else {
        $stringValue
    }

    # Check if this is a pure placeholder (no prefix/suffix text, single placeholder)
    # If so, we can preserve the type instead of coercing to string
    $purePattern = '^\s*\{\{([^}]+)\}\}\s*$'
    $pureMatch = [regex]::Match($normalizedValue, $purePattern)
    $isPurePlaceholder = $pureMatch.Success

    # Check for unbalanced braces (typo safety)
    # Skip this validation for pure placeholders as we already validated them
    if (-not $isPurePlaceholder) {
        # Count opening and closing braces on the normalized string so that \{{ escape sequences
        # are correctly excluded from the counts (each \{{ escape is replaced by the placeholder).
        $openCount = ([regex]::Matches($normalizedValue, '\{\{')).Count
        # For closing braces, only count those that belong to templates (have a corresponding opening)
        # We can do this by counting matches of the full template pattern
        $templatePattern = '\{\{([^}]+)\}\}'
        $templateCount = ([regex]::Matches($normalizedValue, $templatePattern)).Count
        # Any }} that's part of a template is matched. Any other }} is unbalanced.
        $allCloseCount = ([regex]::Matches($normalizedValue, '\}\}')).Count
        
        # The expected close count should equal template count (each template has one closing)
        if ($openCount -ne $templateCount -or $allCloseCount -ne $templateCount) {
            throw [System.ArgumentException]::new(
                ("Template syntax error in step '{0}': Unbalanced braces in value '{1}'. Found {2} opening '{{{{' and {3} closing '}}}}'. Check for typos or missing braces." -f $StepName, ([string]$Value), $openCount, $allCloseCount),
                'Workflow'
            )
        }
    }

    # Commit the normalized (escape-processed) string for template matching
    $stringValue = $normalizedValue

    $pattern = '\{\{([^}]+)\}\}'
    $matches = [regex]::Matches($stringValue, $pattern)

    # Planning: a string with State placeholders is resolved at execution time. Validate it now
    # (paths, roots, Request values present) and return the original string unchanged.
    if ($DeferState) {
        $paths = @($matches | ForEach-Object { $_.Groups[1].Value.Trim() })
        if (@($paths | Where-Object { $_ -ceq 'State' -or $_.StartsWith('State.') }).Count -gt 0) {
            foreach ($path in $paths) {
                & $validatePath $path
                & $validateAllowedRoot $path
                if (-not ($path -ceq 'State' -or $path.StartsWith('State.'))) {
                    $null = & $resolvePath $path
                }
            }
            return $Value
        }
    }

    # For pure placeholders, we'll return the typed value directly
    if ($isPurePlaceholder) {
        # There should be exactly one match
        $match = $matches[0]
        $path = $match.Groups[1].Value.Trim()

        # Validate path pattern and allowed roots using helper functions
        & $validatePath $path
        & $validateAllowedRoot $path

        # Resolve the value using the shared helper
        $resolvedValue = & $resolvePath $path

        # Type validation: only allow scalar-ish types explicitly
        & $validateScalarType $resolvedValue $path $false

        # Return the typed value directly (no string conversion)
        return $resolvedValue
    }

    # For mixed templates (string interpolation), process all placeholders and convert to string.
    # The result is built from left to right: an inserted value is never searched for templates or escapes.
    $result = [System.Text.StringBuilder]::new()
    $position = 0

    foreach ($match in $matches) {
        $path = $match.Groups[1].Value.Trim()

        # Validate path pattern and allowed roots using helper functions
        & $validatePath $path
        & $validateAllowedRoot $path

        # Resolve the value using the shared helper
        $resolvedValue = & $resolvePath $path

        # Type validation: only scalar-ish types allowed
        & $validateScalarType $resolvedValue $path $true

        $null = $result.Append($stringValue.Substring($position, $match.Index - $position).Replace($litOpenPlaceholder, '{{'))
        $null = $result.Append([string]$resolvedValue)
        $position = $match.Index + $match.Length
    }

    $null = $result.Append($stringValue.Substring($position).Replace($litOpenPlaceholder, '{{'))
    return $result.ToString()
}
