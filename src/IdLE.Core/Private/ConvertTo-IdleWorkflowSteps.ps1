Set-StrictMode -Version Latest

function ConvertTo-IdleWorkflowSteps {
    <#
    .SYNOPSIS
    Converts workflow steps into IdLE.PlanStep objects.

    .DESCRIPTION
    The structure of the steps is already checked, see Test-IdleWorkflowSchema.

    Evaluates Condition during planning and sets Status = Planned / NotApplicable.

    When a step's Condition evaluates to false, the step is marked NotApplicable and all
    subsequent plan-time processing that only makes sense for executable steps (With template
    resolution and WithSchema validation) is skipped for that step. This prevents false-positive
    planning failures caused by missing data referenced in With blocks that are intentionally
    guarded by a Condition.

    Condition path validation uses -ExcludeExistsOperatorPaths so that steps using the Exists
    operator to guard optional context attributes are not rejected at plan time merely because
    the attribute is absent — that is the intended use of the Exists operator.

    Step State (see docs/extend/steps.md):
    - Condition must not reference State.* (StateReferenceNotAllowed).
    - With strings with State placeholders are kept for execution-time resolution (DeferredWith).
    - State references in Precondition and DeferredWith are validated against StateProducers
      (steps that run before), which is extended with every normalized step.

    IMPORTANT:
    WorkflowSteps is optional and may be null or empty. A workflow is allowed to omit
    OnFailureSteps entirely. Therefore we must not mark this parameter as Mandatory.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object[]] $WorkflowSteps,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $PlanningContext,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable] $StepMetadataCatalog,

        # Step name -> StateSchema of the steps that run before this collection (extended in place).
        [Parameter()]
        [AllowNull()]
        [hashtable] $StateProducers,

        # Step names that exist in both Steps and OnFailureSteps (passed for OnFailureSteps only).
        [Parameter()]
        [string[]] $AmbiguousStateNames = @()
    )

    if ($null -eq $StateProducers) {
        $StateProducers = [hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)
    }

    $isStatePath = { param([string] $Path) $Path -eq 'State' -or $Path.StartsWith('State.', [System.StringComparison]::OrdinalIgnoreCase) }

    if ($null -eq $WorkflowSteps -or @($WorkflowSteps).Count -eq 0) {
        return @()
    }

    $normalizedSteps = @()

    foreach ($s in @($WorkflowSteps)) {
        $stepName = [string](Get-IdlePropertyValue -Object $s -Name 'Name')
        $stepType = [string](Get-IdlePropertyValue -Object $s -Name 'Type')
        $condition = Get-IdlePropertyValue -Object $s -Name 'Condition'

        $status = 'Planned'
        if ($null -ne $condition) {
            foreach ($conditionPath in @(Get-IdleConditionPath -Condition $condition)) {
                if (& $isStatePath $conditionPath.Path) {
                    throw [System.ArgumentException]::new(
                        ("StateReferenceNotAllowed: Workflow step '{0}' references '{1}' in Condition. Conditions are evaluated at planning time, before any step has run; use a Precondition instead." -f $stepName, $conditionPath.Path),
                        'Workflow'
                    )
                }
            }

            Assert-IdleConditionPathsResolvable -Condition $condition -Context $PlanningContext -StepName $stepName -Source 'Condition' -ExcludeExistsOperatorPaths

            if (-not (Test-IdleCondition -Condition $condition -Context $PlanningContext)) {
                $status = 'NotApplicable'
            }
        }

        if (-not $StepMetadataCatalog.ContainsKey($stepType)) {
            throw [System.InvalidOperationException]::new(
                "MissingStepTypeMetadata: Workflow step '$stepName' references step type '$stepType' which has no metadata entry. " +
                "To resolve this: (1) Import/load the step pack module (manifest PrivateData.IdLE.Kind = 'StepPack') that provides metadata for '$stepType', OR " +
                "(2) For host-defined/custom step types only, provide Providers.StepMetadata['$stepType'] = @{ RequiredCapabilities = @(...) }."
            )
        }
        $metadata = $StepMetadataCatalog[$stepType]

        $with = Copy-IdleDataObject -Value (Get-IdlePropertyValue -Object $s -Name 'With')
        if ($null -eq $with) { $with = @{} }

        # Skip With template resolution and WithSchema validation for NotApplicable steps.
        # A step whose Condition evaluated to false will never be executed, so further plan-time
        # validation that assumes the step is eligible would produce false-positive failures.
        $deferredWith = @()
        $stateReferences = [System.Collections.Generic.List[object]]::new()
        if ($status -ne 'NotApplicable') {
            # Resolve template placeholders in With (planning-time resolution).
            # Strings with State placeholders stay unresolved until the step runs.
            $deferredList = [System.Collections.Generic.List[object]]::new()
            $with = Resolve-IdleWorkflowTemplates -Value $with -Request $PlanningContext.Request -StepName $stepName -DeferredList $deferredList

            foreach ($deferred in $deferredList) {
                $rootKey = [string]@($deferred.Segments)[0]
                if (@('Provider', 'AuthSessionName', 'AuthSessionOptions') -contains $rootKey) {
                    throw [System.ArgumentException]::new(
                        ("StateReferenceNotAllowed: Workflow step '{0}' references State in {1}. Provider routing and authentication are resolved at planning time." -f $stepName, $deferred.Path),
                        'Workflow'
                    )
                }
                foreach ($statePath in $deferred.StatePaths) {
                    $stateReferences.Add(@{ Path = $statePath; Source = $deferred.Path })
                }
            }

            # Validate With against the typed WithSchema (fail-fast plan-time check) and apply defaults,
            # so the plan carries the effective With (including the resolved Provider alias).
            # Deferred values are validated against their key schema after execution-time resolution.
            $deferredSchemas = @{}
            $with = ConvertTo-IdleStepWith -Metadata $metadata -With $with -StepName $stepName -StepType $stepType `
                -DeferredPaths @($deferredList | ForEach-Object { $_.Path }) -DeferredSchemas $deferredSchemas

            # Sorted by path: With is a hashtable, and plans must not depend on its enumeration order.
            $deferredWith = @(foreach ($deferred in @($deferredList | Sort-Object -Property { $_.Path })) {
                    @{
                        Path     = $deferred.Path
                        Segments = @($deferred.Segments)
                        Schema   = if ($deferredSchemas.ContainsKey($deferred.Path)) { Copy-IdleDataObject -Value $deferredSchemas[$deferred.Path] } else { $null }
                    }
                })
        }

        $precondition = Get-IdlePropertyValue -Object $s -Name 'Precondition'
        $preconditionWarnings = [System.Collections.ArrayList]::new()
        if ($null -ne $precondition) {
            # A path below Request.Context can still be missing: the host can add it before the execution.
            Assert-IdleConditionPathsResolvable -Condition $precondition -Context $PlanningContext -StepName $stepName -Source 'Precondition' `
                -AllowMissingRequestContextPaths -WarningSink $preconditionWarnings
            $PlanningContext.Plan.Warnings.AddRange($preconditionWarnings)

            foreach ($preconditionPath in @(Get-IdleConditionPath -Condition $precondition)) {
                if (& $isStatePath $preconditionPath.Path) {
                    $stateReferences.Add(@{ Path = $preconditionPath.Path; Source = 'Precondition' })
                }
            }
        }

        foreach ($reference in $stateReferences) {
            # Normalize the root casing so that 'state.X' and 'State.X' are validated alike.
            $referencePath = 'State' + $reference.Path.Substring(5)
            Assert-IdleStateReference -Path $referencePath -StepName $stepName -Source $reference.Source -Producers $StateProducers -AmbiguousNames $AmbiguousStateNames
        }

        # The step's published State (if any) is visible to the steps that follow it.
        $stateSchema = Get-IdleStepStateSchema -Metadata $metadata
        $StateProducers[$stepName] = $stateSchema

        $normalizedSteps += [pscustomobject]@{
            PSTypeName           = 'IdLE.PlanStep'
            Name                 = $stepName
            Type                 = $stepType
            Description          = [string](Get-IdlePropertyValue -Object $s -Name 'Description')
            Condition            = Copy-IdleDataObject -Value $condition
            Precondition         = Copy-IdleDataObject -Value $precondition
            OnPreconditionFalse  = Get-IdlePropertyValue -Object $s -Name 'OnPreconditionFalse'
            PreconditionEvent    = Copy-IdleDataObject -Value (Get-IdlePropertyValue -Object $s -Name 'PreconditionEvent')
            Warnings             = $preconditionWarnings.ToArray()
            With                 = $with
            DeferredWith         = $deferredWith
            StateSchema          = $stateSchema
            RequiresCapabilities = ConvertTo-IdleCapabilityList -Capabilities $metadata['RequiredCapabilities'] -Normalize -Unique
            Status               = $status
            RetryProfile         = Get-IdlePropertyValue -Object $s -Name 'RetryProfile'
        }
    }

    # IMPORTANT:
    # Returning an empty array variable can produce no pipeline output, resulting in $null on assignment.
    # Force a stable array output shape.
    return @($normalizedSteps)
}
