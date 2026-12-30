Set-StrictMode -Version Latest

function Get-IdleAvailableCapabilities {
    <#
    .SYNOPSIS
    Aggregates capabilities from all providers.

    .DESCRIPTION
    Collects capabilities from all provider instances and returns a unique sorted list.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $Providers
    )

    function Get-ProviderCapabilitiesSimple {
        <#
        .SYNOPSIS
        Gets the capability list advertised by a provider.

        .DESCRIPTION
        Providers are expected to expose a GetCapabilities() method.
        If not present, the provider is treated as advertising no capabilities.
        #>
        [CmdletBinding()]
        param(
            [Parameter()]
            [AllowNull()]
            [object] $Provider
        )

        if ($null -eq $Provider) {
            return @()
        }

        if ($Provider.PSObject.Methods.Name -contains 'GetCapabilities') {
            $caps = $Provider.GetCapabilities()
            if ($null -eq $caps) {
                return @()
            }
            # Validate at planning time: providers may only advertise IdLE-defined or '<Owner>.IdLE.*' capabilities.
            return @(ConvertTo-IdleCapabilityList -Capabilities $caps -Validate -Normalize -Unique -ErrorPrefix 'Provider capability')
        }

        return @()
    }

    $providerInstances = @(Get-IdleProvidersFromMap -Providers $Providers)

    $caps = @()
    foreach ($p in $providerInstances) {
        $caps += @(Get-ProviderCapabilitiesSimple -Provider $p)
    }

    return @($caps | Sort-Object -Unique)
}
