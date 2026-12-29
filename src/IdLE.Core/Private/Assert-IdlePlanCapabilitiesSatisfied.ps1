Set-StrictMode -Version Latest

function Assert-IdlePlanCapabilitiesSatisfied {
    <#
    .SYNOPSIS
    Validates that all required step capabilities are available.

    .DESCRIPTION
    Fail-fast validation executed during planning.
    If one or more capabilities are missing, an ArgumentException is thrown with a
    deterministic error message listing missing capabilities and affected steps.

    A step uses one provider (With.Provider, set by the planner). This provider must exist in the Providers map and
    advertise the capabilities of the step. It is not enough that another provider advertises them.

    Steps that are not applicable are checked too.

    Advertised provider capabilities are validated on every planning run (namespace rules), even if no
    step requires a capability.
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

    # Validates advertised capabilities (IdLE-defined or '<Owner>.IdLE.*'); throws on invalid identifiers.
    $available = @(Get-IdleAvailableCapabilities -Providers $Providers)

    if ($null -eq $Steps -or @($Steps).Count -eq 0) {
        return
    }

    $required = @()
    $requiredByStep = [ordered]@{}

    foreach ($s in @($Steps)) {
        if ($null -eq $s) {
            continue
        }

        $stepName = Get-IdlePropertyValue -Object $s -Name 'Name'
        if ($null -eq $stepName -or [string]::IsNullOrWhiteSpace([string]$stepName)) {
            $stepName = '<UnnamedStep>'
        }

        $capsRaw = Get-IdlePropertyValue -Object $s -Name 'RequiresCapabilities'
        $caps = if ($null -eq $capsRaw) { @() } else { @($capsRaw) }

        if (@($caps).Count -gt 0) {
            $required += $caps
            $requiredByStep[$stepName] = @($caps)
        }
    }

    $required = @($required | Sort-Object -Unique)
    if (@($required).Count -eq 0) {
        return
    }

    $missing = @()
    foreach ($c in $required) {
        if ($available -notcontains $c) {
            $missing += $c
        }
    }

    $missing = @($missing | Sort-Object -Unique)
    if (@($missing).Count -eq 0) {
        Assert-IdleStepProviderSatisfied -Steps $Steps -Providers $Providers -StepMetadataCatalog $StepMetadataCatalog
        return
    }

    $affectedSteps = @()
    foreach ($k in $requiredByStep.Keys) {
        $capsForStep = @($requiredByStep[$k])
        foreach ($m in $missing) {
            if ($capsForStep -contains $m) {
                $affectedSteps += $k
                break
            }
        }
    }

    $affectedSteps = @($affectedSteps | Sort-Object -Unique)

    $msg = @()
    $msg += "Plan cannot be built because required provider capabilities are missing."
    $msg += ("MissingCapabilities: {0}" -f ([string]::Join(', ', @($missing))))
    $msg += ("AffectedSteps: {0}" -f ([string]::Join(', ', @($affectedSteps))))
    $msg += ("AvailableCapabilities: {0}" -f ([string]::Join(', ', @($available))))

    throw [System.ArgumentException]::new(([string]::Join(' ', $msg)), 'Providers')
}
