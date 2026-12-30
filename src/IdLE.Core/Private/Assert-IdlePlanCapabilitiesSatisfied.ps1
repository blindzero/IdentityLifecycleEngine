Set-StrictMode -Version Latest

function Assert-IdlePlanCapabilitiesSatisfied {
    <#
    .SYNOPSIS
    Validates that the provider of every step was supplied and advertises the capabilities of the step.

    .DESCRIPTION
    A step uses one provider, so it is not enough that another provider advertises the capabilities. If the provider of a
    step is not known, any supplied provider counts. This is the case for a step type without a provider, for an alias from
    a template of a step that is not applicable, and for a list of providers, which has no aliases.

    Steps that are not applicable are checked too: a workflow needs the same providers for every request, so a wrong alias is
    an error in every plan.

    Throws an ArgumentException that lists all affected steps. The names of all advertised capabilities are validated on every
    planning run, even if no step requires a capability.

    .PARAMETER Steps
    Plan steps, including OnFailureSteps. The planner stores the provider alias in With.Provider, except for steps that
    are not applicable: they keep the With of the workflow.

    .PARAMETER Providers
    Providers passed to planning.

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

    # Throws if a provider advertises an invalid name.
    $allCapabilities = @(Get-IdleAvailableCapabilities -Providers $Providers)
    $hasAliases = $null -eq $Providers -or $Providers -is [System.Collections.IDictionary]

    $problems = foreach ($step in @($Steps | Where-Object { $null -ne $_ })) {
        $required = @(Get-IdlePropertyValue -Object $step -Name 'RequiresCapabilities' | Where-Object { $null -ne $_ } | Sort-Object -Unique)
        if ($required.Count -eq 0) { continue }

        $stepName = [string](Get-IdlePropertyValue -Object $step -Name 'Name')
        $alias = [string](Get-IdlePropertyValue -Object (Get-IdlePropertyValue -Object $step -Name 'With') -Name 'Provider')
        if ([string]::IsNullOrWhiteSpace($alias)) {
            $metadata = $StepMetadataCatalog[[string](Get-IdlePropertyValue -Object $step -Name 'Type')]
            $alias = [string](Get-IdlePropertyValue -Object (Get-IdlePropertyValue -Object $metadata -Name 'Provider') -Name 'DefaultAlias')
        }

        if ($hasAliases -and -not [string]::IsNullOrWhiteSpace($alias) -and -not $alias.Contains('{{')) {
            $provider = Get-IdlePropertyValue -Object $Providers -Name $alias
            if ($null -eq $provider) {
                "Step '$stepName': provider '$alias' was not supplied (required: $($required -join ', '))."
                continue
            }
            $available = @(Get-IdleAvailableCapabilities -Providers @{ $alias = $provider })
            $subject = "provider '$alias' does not support"
        }
        else {
            $available = $allCapabilities
            $subject = 'no supplied provider supports'
        }

        $missing = @($required | Where-Object { $available -notcontains $_ })
        if ($missing.Count -gt 0) {
            "Step '$stepName': $subject $($missing -join ', ')."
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
