Set-StrictMode -Version Latest

function Assert-IdleStepProviderSatisfied {
    <#
    .SYNOPSIS
    Validates that the provider of every step was supplied and advertises the capabilities of the step.

    .DESCRIPTION
    Checks only steps that require capabilities and use a provider. Steps that are not applicable are checked too: a
    workflow needs the same providers for every request, so a wrong alias is an error in every plan (fail fast).
    Throws an ArgumentException that lists all affected steps.

    .PARAMETER Steps
    Plan steps, including OnFailureSteps. The planner stores the provider alias in With.Provider, except for steps that
    are not applicable: they keep the With of the workflow.

    .PARAMETER Providers
    The Providers map passed to planning. A list of providers has no aliases, so it is not checked.

    .PARAMETER StepMetadataCatalog
    Step metadata catalog, for the default alias of steps that are not applicable.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object[]] $Steps,

        [Parameter()]
        [AllowNull()]
        [object] $Providers,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable] $StepMetadataCatalog
    )

    if ($Providers -isnot [System.Collections.IDictionary]) {
        return
    }

    $problems = foreach ($step in @($Steps)) {
        if ($null -eq $step) {
            continue
        }

        $required = @(Get-IdlePropertyValue -Object $step -Name 'RequiresCapabilities' | Where-Object { $null -ne $_ })
        $alias = [string](Get-IdlePropertyValue -Object (Get-IdlePropertyValue -Object $step -Name 'With') -Name 'Provider')
        if ([string](Get-IdlePropertyValue -Object $step -Name 'Status') -eq 'NotApplicable') {
            if ([string]::IsNullOrWhiteSpace($alias)) {
                $metadata = $StepMetadataCatalog[[string](Get-IdlePropertyValue -Object $step -Name 'Type')]
                $alias = [string](Get-IdlePropertyValue -Object (Get-IdlePropertyValue -Object $metadata -Name 'Provider') -Name 'DefaultAlias')
            }
            elseif ($alias.Contains('{{')) {
                # The value of the template can be missing in this request, so the alias is not known.
                continue
            }
        }
        if ($required.Count -eq 0 -or [string]::IsNullOrWhiteSpace($alias)) {
            continue
        }

        $stepName = [string](Get-IdlePropertyValue -Object $step -Name 'Name')
        if (-not $Providers.Contains($alias) -or $null -eq $Providers[$alias]) {
            "Step '$stepName': provider '$alias' was not supplied."
            continue
        }

        $available = @(Get-IdleAvailableCapabilities -Providers @{ $alias = $Providers[$alias] })
        $missing = @($required | Where-Object { $available -notcontains $_ } | Sort-Object -Unique)
        if ($missing.Count -gt 0) {
            "Step '$stepName': provider '$alias' does not support $($missing -join ', ')."
        }
    }

    if (@($problems).Count -eq 0) {
        return
    }

    $supplied = @((Get-IdleProviderSources -Providers $Providers).Keys)
    $suppliedText = if ($supplied.Count -gt 0) { $supplied -join ', ' } else { '<none>' }
    throw [System.ArgumentException]::new(
        "Plan cannot be built because of the providers. $($problems -join ' ') Supplied providers: $suppliedText. Pass the provider in Providers, or set With.Provider to a supplied alias.",
        'Providers'
    )
}
