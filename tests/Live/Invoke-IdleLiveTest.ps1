<#
.SYNOPSIS
Runs one live test workflow twice and records the result.

.DESCRIPTION
Builds and executes a plan for the workflow, then does the same again. In the second run, all steps that ensure a
state must report no changes. The script also checks that the given secret values do not appear in the plan exports,
events and results.

The script changes the systems that the providers are connected to. Use it only with test environments and test
accounts. It uses the IdLE module that is already imported, so that the installed release is tested.

.PARAMETER WorkflowPath
Path to the live test workflow (see tests/Live/workflows).

.PARAMETER Intent
Request.Intent values for the workflow (see tests/Live/README.md).

.PARAMETER Providers
Provider map, including the AuthSessionBroker if a provider needs it.

.PARAMETER OutputDirectory
Folder for the plan exports, events and results. Do not commit these files: they contain names from your environment.

.PARAMETER DelaySeconds
Wait time between the two runs. Microsoft Graph and Exchange Online are eventually consistent, so a second run that
starts at once can still read the old state.

.PARAMETER Secret
Secret values that must not appear in any output, for example access tokens and passwords of the test session.

.PARAMETER ExpectFailure
The workflow must fail and its OnFailureSteps must run. The workflow runs only once.

.EXAMPLE
./tests/Live/Invoke-IdleLiveTest.ps1 -WorkflowPath ./tests/Live/workflows/ad-1-joiner.psd1 -Intent $intent -Providers $providers -OutputDirectory ./artifacts/live

.OUTPUTS
PSCustomObject with Workflow, Passed, Findings and one entry per run.
#>

[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $WorkflowPath,

    [Parameter(Mandatory)]
    [ValidateNotNull()]
    [hashtable] $Intent,

    [Parameter(Mandatory)]
    [ValidateNotNull()]
    [hashtable] $Providers,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $OutputDirectory,

    [Parameter()]
    [ValidateRange(0, 3600)]
    [int] $DelaySeconds = 0,

    [Parameter()]
    [securestring[]] $Secret = @(),

    [Parameter()]
    [switch] $ExpectFailure
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# These steps have no target state: they act in every run.
$alwaysActingStepTypes = @(
    'IdLE.Step.RevokeIdentitySessions'
    'IdLE.Step.TriggerDirectorySync'
    'IdLE.Step.EmitEvent'
)

$idle = Get-Module -Name IdLE
if ($null -eq $idle) {
    throw 'Import the IdLE module that you want to test first.'
}

$workflowName = [System.IO.Path]::GetFileNameWithoutExtension($WorkflowPath)
if (-not $PSCmdlet.ShouldProcess("systems connected to: $([string]::Join(', ', @($Providers.Keys | Sort-Object)))", "Run live test '$workflowName'")) {
    return
}

$null = New-Item -Path $OutputDirectory -ItemType Directory -Force
$lifecycleEvent = [string](Import-PowerShellDataFile -LiteralPath $WorkflowPath).LifecycleEvent
$findings = [System.Collections.Generic.List[string]]::new()
$runs = [System.Collections.Generic.List[object]]::new()
$runCount = if ($ExpectFailure) { 1 } else { 2 }

for ($run = 1; $run -le $runCount; $run++) {
    if ($run -gt 1 -and $DelaySeconds -gt 0) {
        Start-Sleep -Seconds $DelaySeconds
    }

    $request = New-IdleRequest -LifecycleEvent $lifecycleEvent -Actor 'idle-live-test' -Intent $Intent
    $plan = New-IdlePlan -WorkflowPath $WorkflowPath -Request $request -Providers $Providers
    $result = Invoke-IdlePlan -Plan $plan -Providers $Providers

    $outputs = [ordered]@{
        plan   = Export-IdlePlan -Plan $plan
        events = ConvertTo-Json -InputObject @($result.Events) -Depth 10
        result = $result | Select-Object -Property * -ExcludeProperty Events | ConvertTo-Json -Depth 10
    }

    foreach ($name in $outputs.Keys) {
        foreach ($value in $Secret) {
            # Secrets can contain characters that JSON escapes, so check both forms.
            $plain = ConvertFrom-SecureString -SecureString $value -AsPlainText
            $escaped = (ConvertTo-Json -InputObject $plain).Trim('"')
            if ($outputs[$name].Contains($plain) -or $outputs[$name].Contains($escaped)) {
                $findings.Add("Run ${run}: the $name output contains a secret value.")
            }
        }
        Set-Content -LiteralPath (Join-Path -Path $OutputDirectory -ChildPath "$workflowName-run$run-$name.json") -Value $outputs[$name] -Encoding utf8
    }

    if ($ExpectFailure) {
        if ($result.Status -ne 'Failed') {
            $findings.Add("Run ${run}: expected status 'Failed', got '$($result.Status)'.")
        }
        if (@($result.Events | Where-Object { $_.Message -eq 'OnFailureSteps ran' }).Count -eq 0) {
            $findings.Add("Run ${run}: OnFailureSteps did not run.")
        }
    }
    elseif ($result.Status -ne 'Completed') {
        $findings.Add("Run ${run}: status is '$($result.Status)'.")
    }
    elseif ($run -eq 2) {
        foreach ($step in $result.Steps) {
            if ($step.Changed -and $step.Type -notin $alwaysActingStepTypes) {
                $findings.Add("Run 2: step '$($step.Name)' ($($step.Type)) reported a change.")
            }
        }
    }

    $runs.Add([pscustomobject]@{
            Run    = $run
            Status = $result.Status
            Steps  = @($result.Steps | Select-Object -Property Name, Type, Status, Changed, Error)
        })
}

[pscustomobject]@{
    Workflow      = $workflowName
    IdleVersion   = [string]$idle.Version
    IdlePath      = $idle.ModuleBase
    TimestampUtc  = [DateTime]::UtcNow.ToString('o')
    Passed        = $findings.Count -eq 0
    Findings      = @($findings)
    Runs          = @($runs)
}
