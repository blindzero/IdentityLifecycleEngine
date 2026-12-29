<#
.SYNOPSIS
Exports a plan as JSON, for example for a review.

.DESCRIPTION
The command returns the JSON as text. With -Path, it writes a file (UTF-8 without BOM) and returns nothing, except with
-PassThru.

Secrets are replaced with [REDACTED]. IdLE cannot execute an exported plan.

.PARAMETER Plan
The plan from New-IdlePlan.

.PARAMETER Path
Path of the file. The folder must exist. A relative path starts at the current location.

.PARAMETER PassThru
Also returns the JSON as text if -Path is used.

.EXAMPLE
$plan = New-IdlePlan -WorkflowPath ./joiner.psd1 -Request $request -Providers $providers
$plan | Export-IdlePlan

Exports the plan and returns the JSON string.

.EXAMPLE
New-IdlePlan -WorkflowPath ./joiner.psd1 -Request $request -Providers $providers |
    Export-IdlePlan -Path ./artifacts/plan.json

Exports the plan and writes the JSON to a file.

.EXAMPLE
New-IdlePlan -WorkflowPath ./joiner.psd1 -Request $request -Providers $providers |
    Export-IdlePlan -Path ./artifacts/plan.json -PassThru

Writes the file and also returns the JSON string.

.OUTPUTS
System.String
#>
function Export-IdlePlan {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [ValidateNotNull()]
        [object] $Plan,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string] $Path,

        [Parameter()]
        [switch] $PassThru
    )

    process {
        # Delegate to IdLE.Core to ensure the canonical contract is implemented in one place.
        $params = @{
            Plan = $Plan
        }

        if (-not [string]::IsNullOrWhiteSpace($Path)) {
            $params.Path = $Path
        }

        if ($PassThru) {
            $params.PassThru = $true
        }

        return IdLE.Core\Export-IdlePlanObject @params
    }
}
