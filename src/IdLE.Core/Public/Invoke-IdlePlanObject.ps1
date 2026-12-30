function Invoke-IdlePlanObject {
    <#
    .SYNOPSIS
    Executes an IdLE plan object and returns a deterministic execution result.

    .DESCRIPTION
    Executes steps in order, emits structured events, and returns a stable execution result.

    Provider resolution:
    - If -Providers is supplied, it is used for execution.
    - If -Providers is not supplied (null), Plan.Providers is used if available.
    - If neither is present, execution fails early with a clear error message.

    Security:
    - ScriptBlocks are rejected in plan and providers.
    - The returned execution result is an output boundary: Providers are redacted.

    .PARAMETER Plan
    Plan object created by New-IdlePlanObject.

    .PARAMETER Providers
    Provider registry/collection passed through to execution.
    If omitted and Plan.Providers exists, Plan.Providers will be used.
    If supplied, overrides Plan.Providers.

    .PARAMETER EventSink
    Optional external event sink object. Must provide a WriteEvent(event) method.

    .PARAMETER ExecutionOptions
    Optional host-owned execution options. Supports retry profile configuration.
    Must be a hashtable with optional keys: RetryProfiles, DefaultRetryProfile.

    .OUTPUTS
    PSCustomObject (PSTypeName: IdLE.ExecutionResult)

    .EXAMPLE
    $result = Invoke-IdlePlanObject -Plan $plan -Providers $providers

    Executes a plan with the specified provider registry and returns an execution result.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Plan,

        [Parameter()]
        [AllowNull()]
        [object] $Providers,

        [Parameter()]
        [AllowNull()]
        [object] $EventSink,

        [Parameter()]
        [AllowNull()]
        [hashtable] $ExecutionOptions
    )

    $planPropNames = @($Plan.PSObject.Properties.Name)

    $request = if ($planPropNames -contains 'Request') { $Plan.Request } else { $null }
    $requestPropNames = if ($null -ne $request) { @($request.PSObject.Properties.Name) } else { @() }

    $corr = if ($null -ne $request -and $requestPropNames -contains 'CorrelationId') {
        $request.CorrelationId
    }
    else {
        if ($planPropNames -contains 'CorrelationId') { $Plan.CorrelationId } else { $null }
    }

    $actor = if ($null -ne $request -and $requestPropNames -contains 'Actor') {
        $request.Actor
    }
    else {
        if ($planPropNames -contains 'Actor') { $Plan.Actor } else { $null }
    }

    $events = [System.Collections.Generic.List[object]]::new()

    # Host may pass an external sink. If none is provided, we still buffer events internally.
    $engineEventSink = New-IdleEventSink -CorrelationId $corr -Actor $actor -ExternalEventSink $EventSink -EventBuffer $events

    # Enforce data-only boundary: reject ScriptBlocks in untrusted inputs.
    Assert-IdleNoScriptBlock -InputObject $Plan -Path 'Plan'

    # Resolve effective providers: explicit -Providers parameter takes precedence, otherwise use Plan.Providers.
    # This allows the common workflow: build plan with providers once, execute without re-supplying them.
    $effectiveProviders = $Providers
    if ($null -eq $effectiveProviders) {
        if ($planPropNames -contains 'Providers') {
            $planProviders = $Plan.Providers
            # Accept both IDictionary (hashtables) and PSCustomObject-shaped provider registries
            if ($null -ne $planProviders) {
                $isValidProvider = ($planProviders -is [System.Collections.IDictionary]) -or 
                ($planProviders.PSObject -and $planProviders.PSObject.Properties)
                if ($isValidProvider) {
                    $effectiveProviders = $planProviders
                }
            }
        }
    }

    # Early validation: fail with a clear message if no providers are available.
    if ($null -eq $effectiveProviders) {
        throw [System.InvalidOperationException]::new(
            'Providers are required. Provide -Providers to Invoke-IdlePlan or build the plan with Providers.'
        )
    }

    Assert-IdleNoScriptBlock -InputObject $effectiveProviders -Path 'Providers'

    # Validate ExecutionOptions
    Assert-IdleExecutionOptions -ExecutionOptions $ExecutionOptions

    # StepRegistry is constructed via helper to ensure built-in steps and host-provided steps can co-exist.
    $stepRegistry = Get-IdleStepRegistry -Providers $effectiveProviders

    $context = [pscustomobject]@{
        PSTypeName = 'IdLE.ExecutionContext'
        Plan       = $Plan
        Providers  = $effectiveProviders
        EventSink  = $engineEventSink
    }

    # Expose common run metadata on the execution context so providers can enrich session acquisition requests
    # without having to parse the plan structure themselves.
    $null = $context | Add-Member -MemberType NoteProperty -Name CorrelationId -Value $corr -Force
    $null = $context | Add-Member -MemberType NoteProperty -Name Actor -Value $actor -Force

    # Session acquisition boundary:
    # - Providers MUST NOT implement their own authentication flows.
    # - The host supplies an AuthSessionBroker in Providers.AuthSessionBroker.
    # - Options must be data-only (no ScriptBlocks).
    $null = $context | Add-Member -MemberType ScriptMethod -Name AcquireAuthSession -Value {
        [CmdletBinding()]
        param(
            # An empty name requests the broker's default session (DefaultAuthSession).
            [Parameter(Mandatory)]
            [AllowEmptyString()]
            [string] $Name,

            [Parameter()]
            [AllowNull()]
            [hashtable] $Options
        )

        $providers = $this.Providers
        $broker = $null

        if ($providers -is [System.Collections.IDictionary]) {
            if ($providers.Contains('AuthSessionBroker')) {
                $broker = $providers['AuthSessionBroker']
            }
        }
        else {
            if ($null -ne $providers -and $providers.PSObject.Properties.Name -contains 'AuthSessionBroker') {
                $broker = $providers.AuthSessionBroker
            }
        }

        if ($null -eq $broker) {
            throw [System.InvalidOperationException]::new(
                'No AuthSessionBroker configured. Provide Providers.AuthSessionBroker to acquire auth sessions during execution.'
            )
        }

        $normalizedOptions = if ($null -eq $Options) { @{} } else { $Options }
        Assert-IdleNoScriptBlockInAuthSessionOptions -InputObject $normalizedOptions -Path 'AuthSessionOptions'

        # Copy options to avoid mutating caller-owned hashtables.
        $optionsCopy = Copy-IdleDataObject -Value $normalizedOptions

        if ($null -ne $this.CorrelationId) { $optionsCopy['CorrelationId'] = $this.CorrelationId }
        if ($null -ne $this.Actor) { $optionsCopy['Actor'] = $this.Actor }

        return Request-IdleAuthSession -Broker $broker -Name $Name -Options $optionsCopy
    } -Force

    $context.EventSink.WriteEvent(
        'IdLE.Run.Started',
        'Plan execution started.',
        $null,
        @{
            CorrelationId = $corr
            Actor         = $actor
            StepCount     = @($Plan.Steps).Count
        }
    )

    # State contains the values that completed steps return (step name -> State). Preconditions and templates read them with
    # State.<StepName>.*. OnFailureSteps see the State of all completed steps.
    $stepParameters = @{
        Context           = $context
        EvaluationContext = @{
            Plan    = $Plan
            Request = $request
            State   = [hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)
        }
        StepRegistry      = $stepRegistry
        ExecutionOptions  = $ExecutionOptions
    }

    # Failed and Blocked stop the run. Blocked is a decision of the workflow and no failure, so OnFailureSteps do not run.
    $runStatus = 'Completed'
    $stepResults = @()
    foreach ($step in @($Plan.Steps | Where-Object { $null -ne $_ })) {
        $stepResult = Invoke-IdlePlanStep @stepParameters -Step $step -Index $stepResults.Count
        $stepResults += $stepResult
        if ($stepResult.Status -in 'Failed', 'Blocked') {
            $runStatus = $stepResult.Status
            break
        }
    }

    # Public result contract: the OnFailure section is always present.
    $onFailure = [pscustomobject]@{
        PSTypeName = 'IdLE.OnFailureExecutionResult'
        Status     = 'NotRun'
        Steps      = [object[]]@()
    }

    $onFailureSteps = @(if ($planPropNames -contains 'OnFailureSteps') { $Plan.OnFailureSteps | Where-Object { $null -ne $_ } })
    if ($runStatus -eq 'Failed' -and $onFailureSteps.Count -gt 0) {
        $context.EventSink.WriteEvent(
            'IdLE.OnFailure.Started',
            'Executing OnFailureSteps (best effort).',
            $null,
            @{
                OnFailureStepCount = $onFailureSteps.Count
            }
        )

        # Best effort: all steps run, whatever the result of the step before was.
        foreach ($step in $onFailureSteps) {
            $onFailure.Steps += Invoke-IdlePlanStep @stepParameters -Step $step -Index $onFailure.Steps.Count -OnFailure
        }
        $onFailure.Status = if (@($onFailure.Steps | Where-Object Status -EQ 'Failed').Count -gt 0) { 'PartiallyFailed' } else { 'Completed' }

        $context.EventSink.WriteEvent(
            'IdLE.OnFailure.Completed',
            "OnFailureSteps finished (status: $($onFailure.Status)).",
            $null,
            @{
                Status    = $onFailure.Status
                StepCount = $onFailureSteps.Count
            },
            $(if ($onFailure.Status -eq 'PartiallyFailed') { 'Warning' } else { 'Information' })
        )
    }

    $runLevel = switch ($runStatus) {
        'Failed' { 'Error' }
        'Blocked' { 'Warning' }
        default { 'Information' }
    }

    # IdLE.Run.Completed should always be the last event for deterministic event order.
    $context.EventSink.WriteEvent(
        'IdLE.Run.Completed',
        "Plan execution finished (status: $runStatus).",
        $null,
        @{
            Status    = $runStatus
            StepCount = @($Plan.Steps).Count
        },
        $runLevel
    )

    # Issue #48:
    # Redact provider configuration/state at the output boundary (execution result).
    $redactedProviders = if ($null -ne $effectiveProviders) {
        Copy-IdleRedactedObject -Value $effectiveProviders
    }
    else {
        $null
    }

    return [pscustomobject]@{
        PSTypeName      = 'IdLE.ExecutionResult'
        Status          = $runStatus
        CorrelationId   = $corr
        Actor           = $actor
        Steps           = @($stepResults)
        OnFailure       = $onFailure
        Events          = $events
        Providers       = $redactedProviders
        ProviderSources = Get-IdleProviderSources -Providers $effectiveProviders
    }
}
