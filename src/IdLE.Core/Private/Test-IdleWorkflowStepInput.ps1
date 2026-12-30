Set-StrictMode -Version Latest

function Test-IdleWorkflowStepInput {
    <#
    .SYNOPSIS
    Checks the With keys of workflow steps against the step metadata catalog.

    .DESCRIPTION
    Returns one message per unknown or missing key, including nested keys. Values are not checked.

    All steps are checked, also steps whose Condition may not apply at runtime. Planning skips the With of steps that
    are not applicable on purpose, so this function must not be called while a plan is built.

    A step type without loaded metadata cannot be checked and writes one warning per type.

    .PARAMETER Steps
    Steps or OnFailureSteps of the workflow definition.

    .PARAMETER StepMetadataCatalog
    Step metadata catalog (see Resolve-IdleStepMetadataCatalog).

    .PARAMETER StepLabel
    Label of the step collection in messages.

    .OUTPUTS
    System.String (one message per finding).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()]
        [AllowNull()]
        [object[]] $Steps,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable] $StepMetadataCatalog,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string] $StepLabel = 'Step'
    )

    $reportedTypes = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($step in @($Steps)) {
        # Structural problems (no hashtable, missing Name or Type) are reported by Test-IdleWorkflowSchema.
        if ($step -isnot [System.Collections.IDictionary]) { continue }

        $stepName = [string]$step['Name']
        $stepType = [string]$step['Type']
        if ([string]::IsNullOrWhiteSpace($stepName) -or [string]::IsNullOrWhiteSpace($stepType)) { continue }

        if (-not $StepMetadataCatalog.ContainsKey($stepType)) {
            if ($reportedTypes.Add($stepType)) {
                Write-Warning "$StepLabel '$stepName' uses step type '$stepType', which has no loaded metadata. Its With keys were not checked. Import the step pack module that provides this type and run the validation again. Types from Providers.StepMetadata are only checked when the plan is built."
            }
            continue
        }

        $with = $step['With']
        if ($null -eq $with) { $with = @{} }

        Get-IdleSchemaKeyError `
            -Schema (Get-IdleStepWithSchema -Metadata $StepMetadataCatalog[$stepType]) `
            -Value $with `
            -Path 'With' `
            -ErrorPrefix ("{0} '{1}' (type '{2}'):" -f $StepLabel, $stepName, $stepType) `
            -ExcludedKeys @('Provider', 'AuthSessionName', 'AuthSessionOptions')
    }
}
