Set-StrictMode -Version Latest

function Invoke-IdleContextResolvers {
    <#
    .SYNOPSIS
    Executes ContextResolvers during plan building to populate Request.Context.

    .DESCRIPTION
    Runs each configured resolver in declared order, invoking the appropriate
    provider capability and writing the result under Request.Context using a
    provider/auth-scoped namespace as the source of truth, with engine-defined
    Views for common aggregation patterns.

    Rules enforced:
    - Only capabilities in the read-only allow-list (Get-IdleReadOnlyCapabilities) may be used.
    - Results are written to the provider/auth-scoped path:
        Request.Context.Providers.<ProviderAlias>.<AuthSessionKey>.<CapabilitySubPath>
      where AuthSessionKey is 'Default' when With.AuthSessionName is not specified.
    - Engine-defined Views are (re)built deterministically after each resolver:
        Request.Context.Views.<CapabilitySubPath>               (global: all providers/sessions)
        Request.Context.Views.Providers.<ProviderAlias>.<...>   (provider: all sessions)
        Request.Context.Views.Sessions.<AuthSessionKey>.<...>   (session: all providers)
        Request.Context.Views.Providers.<ProviderAlias>.Sessions.<AuthSessionKey>.<...> (exact)
      View semantics are capability-specific; both IdLE.Entitlement.List and IdLE.Identity.Read have views.
    - For IdLE.Entitlement.List, each entry is annotated with SourceProvider and
      SourceAuthSessionName to enable auditing and source-specific filtering.
    - For IdLE.Identity.Read, the profile object is annotated with SourceProvider and
      SourceAuthSessionName; multi-source views use last-write-wins with deterministic sort order.
    - Provider alias and AuthSessionKey must be valid context path segments.
    - Provider is selected by alias when 'With.Provider' is specified. When 'With.Provider'
      is omitted, auto-selection only succeeds if exactly one provider advertises the
      capability; zero matches or multiple matches both cause a fail-fast error.
    - Auth sessions are supported via With.AuthSessionName / With.AuthSessionOptions,
      using the AuthSessionBroker in Providers (same pattern as step execution).
    - At most one resolver per capability, provider alias and AuthSessionKey (each owns its scoped path).
    - IdLE.Entitlement.List accepts an optional With.Kind: it is passed to ListEntitlements when the
      provider declares a Kind parameter, and the result is always filtered to that Kind.

    This function mutates Request.Context in place so that subsequent condition evaluation
    can reference the resolved data via scoped paths or Views.

    .PARAMETER Resolvers
    Array of resolver hashtables from the workflow definition. May be null or empty.

    .PARAMETER Providers
    Provider map passed to the plan (same format as -Providers on New-IdlePlanObject).
    May contain an AuthSessionBroker entry for auth session acquisition.

    .PARAMETER Request
    The lifecycle request object. Request.Context is mutated in place.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object[]] $Resolvers,

        [Parameter()]
        [AllowNull()]
        [object] $Providers,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Request
    )

    if ($null -eq $Resolvers -or @($Resolvers).Count -eq 0) {
        return
    }

    $readOnlyCapabilities = @(Get-IdleReadOnlyCapabilities)
    $resolvedOutputs = @{}
    $providerContext = New-IdleProviderContext -Providers $Providers `
        -CorrelationId (Get-IdlePropertyValue -Object $Request -Name 'CorrelationId') `
        -Actor (Get-IdlePropertyValue -Object $Request -Name 'Actor')

    $i = 0
    foreach ($resolver in @($Resolvers)) {
        $resolverPath = "ContextResolvers[$i]"

        if ($null -eq $resolver -or -not ($resolver -is [System.Collections.IDictionary])) {
            throw [System.ArgumentException]::new("$resolverPath must be a hashtable.", 'Workflow')
        }

        # --- Capability ---
        if (-not $resolver.Contains('Capability') -or [string]::IsNullOrWhiteSpace([string]$resolver.Capability)) {
            throw [System.ArgumentException]::new("$resolverPath is missing required key 'Capability'.", 'Workflow')
        }

        $capability = [string]$resolver.Capability

        if ($readOnlyCapabilities -notcontains $capability) {
            $allowedList = $readOnlyCapabilities -join ', '
            throw [System.ArgumentException]::new(
                "ContextResolver capability '$capability' is not in the read-only allow-list. Allowed capabilities: $allowedList.",
                'Workflow'
            )
        }

        # --- With (optional, template-resolved) ---
        $with = if ($resolver.Contains('With') -and $null -ne $resolver.With) {
            Copy-IdleDataObject -Value $resolver.With
        }
        else {
            @{}
        }

        if ($with -isnot [System.Collections.IDictionary]) {
            throw [System.ArgumentException]::new("$resolverPath 'With' must be a hashtable.", 'Workflow')
        }

        # Resolve template placeholders in With values (e.g., {{Request.IdentityKeys.Id}}).
        $with = Resolve-IdleWorkflowTemplates -Value $with -Request $Request -StepName $resolverPath

        # --- Provider selection ---
        $providerAlias = if ($with -is [System.Collections.IDictionary] -and $with.Contains('Provider') -and -not [string]::IsNullOrWhiteSpace([string]$with.Provider)) {
            [string]$with.Provider
        }
        else {
            $null
        }

        $resolvedProviderAlias = Select-IdleResolverProviderAlias -Capability $capability -ProviderAlias $providerAlias -Providers $Providers -ResolverPath $resolverPath

        # --- Validate provider alias as a context path segment ---
        Assert-IdleContextPathSegment -Value $resolvedProviderAlias -Label 'Provider alias' -ResolverPath $resolverPath

        # --- Auth session ---
        # Supports With.AuthSessionName + With.AuthSessionOptions using the same pattern as steps.
        $authSessionKey = 'Default'
        if ([string]::IsNullOrWhiteSpace([string]$with['AuthSessionName'])) {
            Write-IdleAuthSessionOptionsWarning -With $with -Source $resolverPath
        }
        else {
            $authSessionKey = [string]$with['AuthSessionName']
            Assert-IdleContextPathSegment -Value $authSessionKey -Label 'AuthSessionName' -ResolverPath $resolverPath
        }

        # Each resolver owns its scoped output path; a second resolver for the same capability, provider and
        # session would silently replace the first result (e.g. a 'Group' listing by an 'AdministrativeUnit' one).
        $outputKey = "$capability|$resolvedProviderAlias|$authSessionKey"
        if ($resolvedOutputs.ContainsKey($outputKey)) {
            $message = "$resolverPath resolves capability '$capability' for provider '$resolvedProviderAlias' and auth session " +
            "'$authSessionKey', which $($resolvedOutputs[$outputKey]) already resolves. Use one resolver per capability, provider and auth session."
            throw [System.ArgumentException]::new($message, 'Workflow')
        }
        $resolvedOutputs[$outputKey] = $resolverPath

        # --- Dispatch ---
        # Every error stops the planning and names the resolver. Without the result, later errors would be confusing.
        try {
            $provider = New-IdleProviderHandle -Context $providerContext -Alias $resolvedProviderAlias `
                -AuthSessionName $with['AuthSessionName'] -AuthSessionOptions $with['AuthSessionOptions']
            $result = Invoke-IdleResolverCapabilityDispatch -Capability $capability -Provider $provider -With $with
        }
        catch {
            # The handle is called as a method, which wraps every exception.
            $exception = $_.Exception
            if ($exception -is [System.Management.Automation.MethodInvocationException] -and $null -ne $exception.InnerException) {
                $exception = $exception.InnerException
            }
            throw [System.InvalidOperationException]::new(
                "${resolverPath}: Provider '$resolvedProviderAlias' failed while resolving capability '$capability'. $($exception.Message)",
                $exception
            )
        }

        # --- Add the source ---
        $source = @{ SourceProvider = $resolvedProviderAlias; SourceAuthSessionName = $authSessionKey }
        if ($capability -eq 'IdLE.Entitlement.List') {
            $result = @($result | Where-Object { $null -ne $_ } | ForEach-Object { Add-IdleSourceMetadata -InputObject $_ @source })
        }
        elseif ($null -ne $result) {
            $result = Add-IdleSourceMetadata -InputObject $result @source
        }

        # --- Write to provider/auth-scoped path (source of truth) ---
        # Path: Providers.<ProviderAlias>.<AuthSessionKey>.<CapabilitySubPath>
        $contextSubPath = Get-IdleCapabilityContextPath -Capability $capability
        $scopedPath = "Providers.$resolvedProviderAlias.$authSessionKey.$contextSubPath"
        Set-IdleContextValue -Context $Request.Context -Path $scopedPath -Value $result

        # --- Rebuild deterministic Views for capabilities with defined view semantics ---
        Build-IdleContextResolverViews -Context $Request.Context -Capability $capability -CapabilitySubPath $contextSubPath

        $i++
    }
}

function Assert-IdleContextPathSegment {
    <#
    .SYNOPSIS
    Validates that a value is a valid context path segment (no dots, valid identifier characters).

    .DESCRIPTION
    Context path segments are used to build hierarchical paths in Request.Context.
    They must not contain dots (path separators) and must match a safe identifier pattern.

    .PARAMETER Value
    The value to validate.

    .PARAMETER Label
    Human-readable label for error messages (e.g., 'Provider alias', 'AuthSessionName').

    .PARAMETER ResolverPath
    The resolver path (e.g., 'ContextResolvers[0]') for error context.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Value,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Label,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $ResolverPath
    )

    if ($Value -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$') {
        throw [System.ArgumentException]::new(
            ('{0}: {1} ''{2}'' is not a valid context path segment. Must start with alphanumeric, followed by alphanumeric, hyphens, or underscores (max 64 chars total, no dots allowed).' -f $ResolverPath, $Label, $Value),
            'Workflow'
        )
    }
}

function Add-IdleSourceMetadata {
    <#
    .SYNOPSIS
    Adds SourceProvider and SourceAuthSessionName to an entitlement or a profile.

    .DESCRIPTION
    The views combine the results of several providers and sessions. These properties show where an entry comes from.

    .PARAMETER InputObject
    Entitlement or profile. A hashtable is copied, an object gets two new properties.

    .PARAMETER SourceProvider
    Provider alias.

    .PARAMETER SourceAuthSessionName
    Name of the auth session, or 'Default'.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object] $InputObject,

        [Parameter(Mandatory)]
        [string] $SourceProvider,

        [Parameter(Mandatory)]
        [string] $SourceAuthSessionName
    )

    $source = @{ SourceProvider = $SourceProvider; SourceAuthSessionName = $SourceAuthSessionName }

    if ($InputObject -is [System.Collections.IDictionary]) {
        $copy = @{}
        foreach ($key in $InputObject.PSBase.Keys) { $copy[$key] = $InputObject[$key] }
        foreach ($key in $source.Keys) { $copy[$key] = $source[$key] }
        return $copy
    }

    return $InputObject | Add-Member -NotePropertyMembers $source -Force -PassThru
}

function Build-IdleContextResolverViews {
    <#
    .SYNOPSIS
    Rebuilds engine-defined Views in Request.Context for capabilities with defined view semantics.

    .DESCRIPTION
    Views are deterministic, engine-defined aggregations of scoped resolver outputs.
    Called after each resolver execution to keep views current.

    IdLE.Entitlement.List view semantics (list merge, all entries are preserved):
      - Global view (all providers, all sessions):
          Request.Context.Views.Identity.Entitlements
      - Provider view (one provider, all sessions):
          Request.Context.Views.Providers.<ProviderAlias>.Identity.Entitlements
      - Session view (all providers, one session):
          Request.Context.Views.Sessions.<AuthSessionKey>.Identity.Entitlements
      - Provider+Session view (one provider, one session):
          Request.Context.Views.Providers.<ProviderAlias>.Sessions.<AuthSessionKey>.Identity.Entitlements

    IdLE.Identity.Read view semantics (single object, last writer wins, deterministic sort order):
      - Global view (all providers, all sessions):
          Request.Context.Views.Identity.Profile
      - Provider view (one provider, all sessions):
          Request.Context.Views.Providers.<ProviderAlias>.Identity.Profile
      - Session view (all providers, one session):
          Request.Context.Views.Sessions.<AuthSessionKey>.Identity.Profile
      - Provider+Session view (one provider, one session):
          Request.Context.Views.Providers.<ProviderAlias>.Sessions.<AuthSessionKey>.Identity.Profile

    All views use stable ordering (sorted by ProviderAlias then AuthSessionKey).
    For IdLE.Identity.Read, views where multiple profiles could contribute use last-write-wins
    with deterministic sort order (last provider or session alphabetically wins).

    .PARAMETER Context
    The Request.Context hashtable to update.

    .PARAMETER Capability
    The capability identifier (e.g., 'IdLE.Entitlement.List').

    .PARAMETER CapabilitySubPath
    The capability sub-path (e.g., 'Identity.Entitlements').
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Collections.IDictionary] $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Capability,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $CapabilitySubPath
    )

    # Only capabilities with defined view semantics are processed.
    if ($Capability -notin @('IdLE.Entitlement.List', 'IdLE.Identity.Read')) {
        return
    }

    $providersNode = if ($Context.Contains('Providers')) { $Context['Providers'] } else { $null }
    if ($null -eq $providersNode -or -not ($providersNode -is [System.Collections.IDictionary])) {
        return
    }

    # View path -> all values, sorted by provider alias and then by auth session key. Every view is written, also without
    # values, so that it never contains data of an earlier run.
    $views = [ordered]@{ 'Views' = [System.Collections.Generic.List[object]]::new() }
    foreach ($providerAlias in @($providersNode.PSBase.Keys | Sort-Object)) {
        $providerNode = $providersNode[$providerAlias]
        if ($providerNode -isnot [System.Collections.IDictionary]) { continue }

        $providerView = "Views.Providers.$providerAlias"
        $views[$providerView] = [System.Collections.Generic.List[object]]::new()

        foreach ($authKey in @($providerNode.PSBase.Keys | Sort-Object)) {
            if ($providerNode[$authKey] -isnot [System.Collections.IDictionary]) { continue }

            $values = @((Resolve-IdlePath -Object $providerNode[$authKey] -Path $CapabilitySubPath).Value | Where-Object { $null -ne $_ })
            foreach ($view in 'Views', $providerView, "Views.Sessions.$authKey", "$providerView.Sessions.$authKey") {
                if (-not $views.Contains($view)) { $views[$view] = [System.Collections.Generic.List[object]]::new() }
                $views[$view].AddRange($values)
            }
        }
    }

    foreach ($view in $views.Keys) {
        if ($Capability -eq 'IdLE.Entitlement.List') {
            $value = $views[$view].ToArray()
        }
        else {
            # A profile is one object: the last one counts.
            $value = $views[$view] | Select-Object -Last 1
        }
        Set-IdleContextValue -Context $Context -Path "$view.$CapabilitySubPath" -Value $value
    }
}

function Select-IdleResolverProviderAlias {
    <#
    .SYNOPSIS
    Selects the provider alias for a context resolver capability.

    .DESCRIPTION
    If ProviderAlias is given, validates it exists in Providers and returns it.
    Otherwise, finds all providers advertising the capability, sorts them by alias
    for determinism, and returns the alias if exactly one matches. Throws an
    explicit ambiguity error when multiple providers match.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Capability,

        [Parameter()]
        [AllowNull()]
        [string] $ProviderAlias,

        [Parameter()]
        [AllowNull()]
        [object] $Providers,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $ResolverPath
    )

    if (-not [string]::IsNullOrWhiteSpace($ProviderAlias)) {
        # Explicit provider alias
        if ($null -eq $Providers -or -not ($Providers -is [System.Collections.IDictionary]) -or -not $Providers.Contains($ProviderAlias)) {
            throw [System.ArgumentException]::new(
                "$ResolverPath references provider '$ProviderAlias' but no provider with that alias was found in the Providers map.",
                'Providers'
            )
        }

        return $ProviderAlias
    }

    # Auto-select: collect all providers advertising the capability (sorted by alias for determinism)
    $normalizedCapability = ConvertTo-IdleNormalizedCapability -Capability $Capability
    $matchingAliases = [System.Collections.Generic.List[string]]::new()

    if ($null -ne $Providers -and $Providers -is [System.Collections.IDictionary]) {
        $sortedAliases = @($Providers.PSBase.Keys | Sort-Object)
        foreach ($alias in $sortedAliases) {
            $p = $Providers[$alias]
            if ($null -eq $p) { continue }
            if (-not ($p.PSObject.Methods.Name -contains 'GetCapabilities')) { continue }

            $caps = $p.GetCapabilities()
            if ($null -eq $caps) { continue }

            $normalized = @(ConvertTo-IdleCapabilityList -Capabilities @($caps) -Normalize -Unique)
            if ($normalized -contains $normalizedCapability) {
                $matchingAliases.Add($alias)
            }
        }
    }

    if ($matchingAliases.Count -eq 1) {
        return $matchingAliases[0]
    }

    if ($matchingAliases.Count -gt 1) {
        $aliasList = $matchingAliases -join ', '
        throw [System.ArgumentException]::new(
            "${ResolverPath}: Multiple providers advertise capability '$Capability': $aliasList. Specify 'With.Provider' in the resolver to disambiguate.",
            'Providers'
        )
    }

    throw [System.ArgumentException]::new(
        "$ResolverPath requires capability '$Capability' but no provider in the Providers map advertises it.",
        'Providers'
    )
}

function Invoke-IdleResolverCapabilityDispatch {
    <#
    .SYNOPSIS
    Calls the provider method of a read-only capability.

    .PARAMETER Capability
    Capability of the resolver.

    .PARAMETER Provider
    Provider handle (see New-IdleProviderHandle).

    .PARAMETER With
    With of the resolver: IdentityKey, and Kind for IdLE.Entitlement.List.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Capability,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Provider,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary] $With
    )

    $identityKey = [string]$With['IdentityKey']
    if ([string]::IsNullOrWhiteSpace($identityKey)) {
        throw [System.ArgumentException]::new("Capability '$Capability' requires With.IdentityKey (non-empty string).", 'Workflow')
    }

    if ($Capability -eq 'IdLE.Identity.Read') {
        return $Provider.Invoke('GetIdentity', @($identityKey))
    }

    # Optional Kind narrows the listing (e.g. Entra ID then skips Administrative Unit calls and does not need their
    # Graph permissions).
    $kind = $With['Kind']
    if ($null -ne $kind -and ($kind -isnot [string] -or [string]::IsNullOrWhiteSpace($kind))) {
        throw [System.ArgumentException]::new('With.Kind must be a non-empty string.', 'Workflow')
    }

    [object[]] $arguments = @($identityKey)
    if ($null -ne $kind -and $Provider.HasParameter('ListEntitlements', 'Kind')) { $arguments += $kind }
    $entitlements = @($Provider.Invoke('ListEntitlements', $arguments))

    # Filtered here as well, so that providers without a Kind parameter behave the same.
    return $entitlements | Where-Object { $null -eq $kind -or [string](Get-IdlePropertyValue -Object $_ -Name 'Kind') -eq $kind }
}

function Set-IdleContextValue {
    <#
    .SYNOPSIS
    Sets a value at a dotted path within a hashtable (the Request.Context).

    .DESCRIPTION
    Navigates the dotted path, creating new hashtables for missing intermediate nodes,
    and assigns the value at the leaf. Throws if an existing intermediate node is not
    a dictionary (prevents silently discarding host-provided context).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Collections.IDictionary] $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Path,

        [Parameter()]
        [AllowNull()]
        [object] $Value
    )

    $segments = $Path -split '\.'

    if ($segments.Count -eq 1) {
        $Context[$segments[0]] = $Value
        return
    }

    # Navigate/create intermediate hashtables
    $current = $Context
    for ($idx = 0; $idx -lt $segments.Count - 1; $idx++) {
        $seg = $segments[$idx]
        $existing = if ($current -is [System.Collections.IDictionary] -and $current.Contains($seg)) { $current[$seg] } else { $null }

        if ($null -eq $existing) {
            # Create a new intermediate hashtable when there is no existing value.
            $current[$seg] = @{}
        }
        elseif (-not ($existing -is [System.Collections.IDictionary])) {
            throw [System.InvalidOperationException]::new(
                ("Cannot set context path '{0}': intermediate node '{1}' is of type '{2}', expected a hashtable. Use a unique resolver output path to avoid conflicts with existing context data." -f $Path, $seg, $existing.GetType().FullName)
            )
        }

        $current = $current[$seg]
    }

    $current[$segments[-1]] = $Value
}
