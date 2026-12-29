<#
.SYNOPSIS
Exports an IdLE LifecyclePlan as a canonical, machine-readable JSON artifact.

.DESCRIPTION
Exports a LifecyclePlan to the **canonical JSON contract** defined by IdLE.
The output is intended for auditing, approvals, CI checks, and host integrations.

By default, the cmdlet returns a **pretty-printed JSON string**. If -Path is provided,
the JSON is written to disk as UTF-8 (no BOM). Use -PassThru to also return the JSON string
when writing a file.

This cmdlet is part of IdLE.Core and must remain host-agnostic.

.PARAMETER Plan
The LifecyclePlan object to export. Accepts pipeline input.

.PARAMETER Path
Optional file path to write the JSON artifact to. A relative path starts at the current location.

.PARAMETER PassThru
When -Path is used, returns the JSON string in addition to writing the file.

.EXAMPLE
$plan = New-IdlePlanObject -Request $request -Workflow $workflow -StepRegistry $registry
$plan | Export-IdlePlanObject

Exports the plan and returns the JSON string.

.EXAMPLE
New-IdlePlanObject -Request $request -Workflow $workflow -StepRegistry $registry |
    Export-IdlePlanObject -Path ./artifacts/plan.json

Exports the plan and writes the JSON to a file.

.EXAMPLE
New-IdlePlanObject -Request $request -Workflow $workflow -StepRegistry $registry |
    Export-IdlePlanObject -Path ./artifacts/plan.json -PassThru

Writes the file and also returns the JSON string.

.OUTPUTS
System.String
#>
function Export-IdlePlanObject {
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

    begin {
        # Keep JSON output stable and review-friendly.
        # Depth must be sufficient for nested step inputs and conditions.
        $jsonDepth = 20

        # Prefer UTF-8 without BOM for deterministic artifacts across platforms.
        $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    }

    process {
        # Map internal plan object into a stable export DTO (pure data).
        # NOTE: ConvertTo-IdlePlanExportObject is implemented as a private function in IdLE.Core.
        $exportObject = ConvertTo-IdlePlanExportObject -Plan $Plan

        # Pretty-printed JSON by default (no -Compress).
        # ConvertTo-Json uses the line endings of the operating system. The contract requires LF.
        # Line breaks inside of values are escaped in JSON and not affected.
        $json = ($exportObject | ConvertTo-Json -Depth $jsonDepth) -replace "`r`n", "`n"

        if (-not [string]::IsNullOrWhiteSpace($Path)) {
            $resolvedPath = $Path

            try {
                # .NET resolves a relative path from the start folder of the process, not from the current location.
                $pathProvider = $null
                $pathDrive = $null
                $resolvedPath = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path, [ref] $pathProvider, [ref] $pathDrive)
                if ($pathProvider.Name -ne 'FileSystem') {
                    throw [System.ArgumentException]::new("The path is not in the file system: '$Path'.")
                }

                # If the parent directory does not exist, fail with a clear message.
                $parent = Split-Path -Path $resolvedPath -Parent
                if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent)) {
                    $message = "The output directory does not exist: '{0}'." -f $parent
                    throw [System.IO.DirectoryNotFoundException]::new($message)
                }

                # WriteAllText preserves the LF line endings.
                [System.IO.File]::WriteAllText($resolvedPath, $json, $utf8NoBom)
            }
            catch {
                $message = "Failed to write plan export JSON to '{0}'. {1}" -f $resolvedPath, $_.Exception.Message
                throw [System.IO.IOException]::new($message, $_.Exception)
            }

            if ($PassThru) {
                return $json
            }

            return
        }

        return $json
    }
}
