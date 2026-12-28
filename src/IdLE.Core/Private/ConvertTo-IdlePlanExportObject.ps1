<#
.SYNOPSIS
Maps an internal LifecyclePlan object to the canonical Plan Export contract DTO.

.DESCRIPTION
This function is the single source of truth for the Plan Export JSON contract mapping.
It produces a pure data object (ordered hashtables) that can be serialized to JSON
deterministically.

Contract stability decisions:
- engine.version is intentionally omitted (avoid noise on module version bumps)
- plan.createdAt is intentionally omitted (avoid non-deterministic timestamps in exports)
- empty strings are normalized to $null for identifier-like fields (e.g., actor)
- keys of data objects are sorted, so that equal plans produce equal exports in every process

The mapping is defensive and supports multiple internal property names to reduce coupling
to internal refactors.
#>
function ConvertTo-IdlePlanExportObject {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Plan
    )

    function New-OrderedMap {
        [CmdletBinding()]
        param()
        return [ordered] @{}
    }

    # Maps an internal source record (@{ Module; Version }) to the export shape.
    # Returns $null when no source was recorded (e.g. plans built by older engine versions).
    function ConvertTo-IdleSourceExportMap {
        [CmdletBinding()]
        param(
            [Parameter()]
            [AllowNull()]
            [object] $Source
        )

        if ($null -eq $Source) {
            return $null
        }

        $map = [ordered] @{}
        $map.module = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $Source -Names @('Module'))
        $map.version = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $Source -Names @('Version'))
        return $map
    }

    function Get-FirstPropertyValue {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)]
            [object] $Object,

            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string[]] $Names
        )

        foreach ($name in $Names) {
            if ($Object -is [System.Collections.IDictionary]) {
                if ($Object.Contains($name)) {
                    return $Object[$name]
                }
                continue
            }
            $prop = $Object.PSObject.Properties[$name]
            if ($null -ne $prop) {
                return $prop.Value
            }
        }

        return $null
    }

    # Maximum UTF-8 byte count for a single snapshot field (identityKeys, intent, context).
    # Fields serializing beyond this limit are replaced with a deterministic truncation marker
    # to prevent unbounded snapshot artifacts. 64 KB is a conservative bound per field.
    $snapshotFieldSizeLimit = 65536

    function Limit-IdleSnapshotField {
        # Returns the value unchanged if its serialized UTF-8 size is within $snapshotFieldSizeLimit.
        # Returns a '[TRUNCATED - N bytes]' marker string when the limit is exceeded.
        [CmdletBinding()]
        param(
            [Parameter()]
            [AllowNull()]
            [object] $Value
        )

        if ($null -eq $Value) { return $null }

        $serialized = ConvertTo-Json -InputObject $Value -Depth 20 -Compress
        $byteCount = [System.Text.Encoding]::UTF8.GetByteCount($serialized)

        if ($byteCount -gt $snapshotFieldSizeLimit) {
            return "[TRUNCATED - $byteCount bytes]"
        }

        return $Value
    }

    # Redacts data and sorts its keys. Every opaque value in the export must pass through this function.
    function ConvertTo-IdleExportData {
        [CmdletBinding()]
        param(
            [Parameter()]
            [AllowNull()]
            [object] $Value
        )

        return ConvertTo-IdleCanonicalData -Value (Copy-IdleRedactedObject -Value $Value)
    }

    # ---- Engine block --------------------------------------------------------
    $engineMap = New-OrderedMap
    $engineMap.name = 'IdLE'

    # ---- Request block -------------------------------------------------------
    # Prefer an explicit request object if present. Otherwise, fall back to plan fields.
    $request = Get-FirstPropertyValue -Object $Plan -Names @('Request', 'LifecycleRequest', 'InputRequest')

    $requestType = $null
    $correlationId = $null
    $actor = $null
    $requestInput = $null
    $isSnapshot = $false

    if ($null -ne $request) {
        $requestType = ConvertTo-NullIfEmptyString -Value (
            Get-FirstPropertyValue -Object $request -Names @('Type', 'RequestType', 'LifecycleType', 'Kind', 'LifecycleEvent')
        )

        $correlationId = ConvertTo-NullIfEmptyString -Value (
            Get-FirstPropertyValue -Object $request -Names @('CorrelationId', 'CorrelationID', 'Correlation', 'Id')
        )

        $actor = ConvertTo-NullIfEmptyString -Value (
            Get-FirstPropertyValue -Object $request -Names @('Actor', 'RequestedBy', 'Source', 'Origin')
        )

        # Keep input opaque. We do not transform or validate here.
        $requestInput = Get-FirstPropertyValue -Object $request -Names @('Input', 'Data', 'Payload', 'Attributes')

        if ($null -eq $requestInput) {
            # IdLE lifecycle requests store business intent as IdentityKeys/Intent/Context.
            # When present, export these as the canonical request.input payload.
            $identityKeys = Get-FirstPropertyValue -Object $request -Names @('IdentityKeys', 'IdentityKey', 'Keys')
            $intent = Get-FirstPropertyValue -Object $request -Names @('Intent', 'TargetState')
            $context = Get-FirstPropertyValue -Object $request -Names @('Context')

            if ($null -ne $identityKeys -or $null -ne $intent -or $null -ne $context) {
                $isSnapshot = $true
                $requestInput = New-OrderedMap
                $requestInput.identityKeys = $identityKeys
                $requestInput.intent = $intent
                $requestInput.context = $context
            }
        }
    }
    else {
        # Plan-shaped fallback (current IdLE plan object shape).
        $requestType = ConvertTo-NullIfEmptyString -Value (
            Get-FirstPropertyValue -Object $Plan -Names @('LifecycleEvent', 'Type', 'RequestType')
        )

        $correlationId = ConvertTo-NullIfEmptyString -Value (
            Get-FirstPropertyValue -Object $Plan -Names @('CorrelationId', 'CorrelationID', 'Id', 'PlanId', 'PlanID')
        )

        $actor = ConvertTo-NullIfEmptyString -Value (
            Get-FirstPropertyValue -Object $Plan -Names @('Actor', 'RequestedBy')
        )

        $requestInput = $null
    }

    # Redact request.input at the export boundary (do not mutate the original request object).
    $redactedRequestInput = Copy-IdleRedactedObject -Value $requestInput

    if (-not $isSnapshot) {
        # The snapshot map keeps its documented field order; any other input shape is sorted like all data objects.
        $redactedRequestInput = ConvertTo-IdleCanonicalData -Value $redactedRequestInput
    }

    # identityKeys, intent and context are each bounded to $snapshotFieldSizeLimit bytes (serialized UTF-8).
    if ($redactedRequestInput -is [System.Collections.IDictionary]) {
        foreach ($fieldName in @($redactedRequestInput.PSBase.Keys)) {
            if ($fieldName -in @('identityKeys', 'intent', 'context')) {
                $canonicalField = ConvertTo-IdleCanonicalData -Value $redactedRequestInput[$fieldName]
                $redactedRequestInput[$fieldName] = Limit-IdleSnapshotField -Value $canonicalField
            }
        }
    }

    $requestMap = New-OrderedMap
    $requestMap.type = $requestType
    $requestMap.correlationId = $correlationId
    $requestMap.actor = $actor
    $requestMap.input = $redactedRequestInput

    # ---- Plan block ----------------------------------------------------------
    $planId = ConvertTo-NullIfEmptyString -Value (
        Get-FirstPropertyValue -Object $Plan -Names @('Id', 'PlanId', 'PlanID', 'CorrelationId', 'CorrelationID')
    )

    $workflowName = ConvertTo-NullIfEmptyString -Value (
        Get-FirstPropertyValue -Object $Plan -Names @('WorkflowName')
    )

    # plan.createdAt is intentionally omitted (non-deterministic in current implementation)

    # Maps a list of plan steps (Steps or OnFailureSteps) to the export shape.
    function ConvertTo-IdleStepExportList {
        [CmdletBinding()]
        param(
            [Parameter()]
            [AllowNull()]
            [object[]] $Steps,

            [Parameter(Mandatory)]
            [ValidateNotNullOrEmpty()]
            [string] $IdPrefix
        )

        $index = 0
        foreach ($step in @($Steps)) {
            $index++

            if ($null -eq $step) {
                continue
            }

            $stepId = ConvertTo-NullIfEmptyString -Value (
                Get-FirstPropertyValue -Object $step -Names @('Id', 'StepId', 'StepID')
            )

            if ([string]::IsNullOrWhiteSpace([string] $stepId)) {
                # Deterministic fallback id when none exists.
                $stepId = ('{0}-{1:00}' -f $IdPrefix, $index)
            }

            # Current IdLE plan object shape uses 'With' for inputs.
            $inputs = Get-FirstPropertyValue -Object $step -Names @('Inputs', 'Input', 'Parameters', 'Arguments', 'With')

            $provider = Get-FirstPropertyValue -Object $step -Names @('Provider', 'ProviderName', 'Adapter', 'Target')
            if ($null -eq $provider -and $null -ne $inputs) {
                # The planner stores the resolved alias in With.Provider.
                $provider = Get-FirstPropertyValue -Object $inputs -Names @('Provider')
            }

            # Conditions are exported as declared in the workflow. The planning result is in 'status'.
            $condition = Get-FirstPropertyValue -Object $step -Names @('Condition', 'When', 'Applicability', 'Guard')
            $conditionMap = New-OrderedMap
            $conditionMap.type = if ($null -eq $condition) { 'always' } else { 'when' }
            $conditionMap.expression = ConvertTo-IdleExportData -Value $condition

            $precondition = Get-FirstPropertyValue -Object $step -Names @('Precondition')
            $preconditionMap = $null
            if ($null -ne $precondition) {
                $onFalse = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $step -Names @('OnPreconditionFalse'))

                $preconditionMap = New-OrderedMap
                $preconditionMap.expression = ConvertTo-IdleExportData -Value $precondition
                # 'Blocked' is the engine default if the workflow does not set OnPreconditionFalse.
                $preconditionMap.onFalse = if ($null -eq $onFalse) { 'Blocked' } else { $onFalse }
                $preconditionMap.event = ConvertTo-IdleExportData -Value (Get-FirstPropertyValue -Object $step -Names @('PreconditionEvent'))
            }

            $stepMap = New-OrderedMap
            $stepMap.id = $stepId
            $stepMap.name = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $step -Names @('Name', 'DisplayName', 'Title'))
            $stepMap.stepType = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $step -Names @('StepType', 'Type', 'Kind'))
            $stepMap.status = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $step -Names @('Status'))
            $stepMap.provider = ConvertTo-NullIfEmptyString -Value $provider
            $stepMap.condition = $conditionMap
            $stepMap.precondition = $preconditionMap
            $stepMap.retryProfile = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $step -Names @('RetryProfile'))
            $stepMap.inputs = ConvertTo-IdleExportData -Value $inputs
            $stepMap.source = ConvertTo-IdleSourceExportMap -Source (Get-FirstPropertyValue -Object $step -Names @('Source'))

            # Per-step planning warnings (e.g. unresolved precondition context paths).
            $stepWarnings = [System.Collections.Generic.List[object]]::new()
            foreach ($warning in @(Get-FirstPropertyValue -Object $step -Names @('Warnings', 'PlanningWarnings', 'StepWarnings'))) {
                if ($null -eq $warning) { continue }

                $stepWarningMap = New-OrderedMap
                $stepWarningMap.code = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $warning -Names @('Code'))
                $stepWarningMap.type = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $warning -Names @('Type'))
                $stepWarningMap.source = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $warning -Names @('Source'))
                $stepWarningMap.paths = @(Get-FirstPropertyValue -Object $warning -Names @('Paths'))
                $stepWarningMap.message = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $warning -Names @('Message'))
                $stepWarnings.Add($stepWarningMap)
            }
            $stepMap.warnings = $stepWarnings.ToArray()

            $stepMap
        }
    }

    $stepList = @(ConvertTo-IdleStepExportList -Steps (Get-FirstPropertyValue -Object $Plan -Names @('Steps', 'Items', 'PlanSteps', 'Entries')) -IdPrefix 'step')
    $onFailureStepList = @(ConvertTo-IdleStepExportList -Steps (Get-FirstPropertyValue -Object $Plan -Names @('OnFailureSteps')) -IdPrefix 'onfailure')

    # ---- Plan warnings ------------------------------------------------------
    $rawWarnings = Get-FirstPropertyValue -Object $Plan -Names @('Warnings', 'PlanningWarnings')
    $warningList = @()
    foreach ($w in @($rawWarnings)) {
        if ($null -eq $w) { continue }

        $warningMap = New-OrderedMap
        $warningMap.code = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $w -Names @('Code', 'code'))
        $warningMap.type = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $w -Names @('Type', 'type'))
        $warningMap.step = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $w -Names @('Step', 'step', 'StepName'))
        $warningMap.source = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $w -Names @('Source', 'source'))
        $warningMap.paths = @(Get-FirstPropertyValue -Object $w -Names @('Paths', 'paths'))
        $warningMap.message = ConvertTo-NullIfEmptyString -Value (Get-FirstPropertyValue -Object $w -Names @('Message', 'message'))

        $warningList += $warningMap
    }

    # ---- Provider sources (provenance) --------------------------------------
    # Ordered by alias (ordinal, so that the culture of the host does not matter); provider configuration is never exported.
    $rawProviderSources = Get-FirstPropertyValue -Object $Plan -Names @('ProviderSources')
    $providerList = @()
    if ($rawProviderSources -is [System.Collections.IDictionary]) {
        $aliases = [string[]]@($rawProviderSources.PSBase.Keys)
        [System.Array]::Sort($aliases, [System.StringComparer]::Ordinal)
        foreach ($alias in $aliases) {
            $providerMap = New-OrderedMap
            $providerMap.alias = [string]$alias
            $sourceMap = ConvertTo-IdleSourceExportMap -Source $rawProviderSources[$alias]
            $providerMap.module = $sourceMap.module
            $providerMap.version = $sourceMap.version
            $providerList += $providerMap
        }
    }

    $planMap = New-OrderedMap
    $planMap.id = $planId
    $planMap.workflowName = $workflowName
    $planMap.steps = $stepList
    $planMap.onFailureSteps = $onFailureStepList
    $planMap.providers = $providerList
    $planMap.warnings = $warningList

    # ---- Metadata block ------------------------------------------------------
    $metadataMap = New-OrderedMap
    $metadataMap.generatedBy = 'Export-IdlePlanObject'
    $metadataMap.environment = $null
    $metadataMap.labels = @()

    # ---- Root ---------------------------------------------------------------
    $root = New-OrderedMap
    $root.schemaVersion = '2.0'
    $root.engine = $engineMap
    $root.request = $requestMap
    $root.plan = $planMap
    $root.metadata = $metadataMap

    return $root
}
