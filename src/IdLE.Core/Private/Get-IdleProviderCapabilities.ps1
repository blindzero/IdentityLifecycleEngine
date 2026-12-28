Set-StrictMode -Version Latest

function Get-IdleProviderCapabilities {
    <#
    .SYNOPSIS
    Returns the advertised capabilities of a provider instance.

    .DESCRIPTION
    Capabilities are stable string identifiers that describe what a provider can do.
    Steps will declare required capabilities, and the core will validate that the
    required capabilities are available before executing a plan.

    Providers can advertise capabilities explicitly by implementing a ScriptMethod
    named 'GetCapabilities' that returns a list of capability strings.

    A provider without this method advertises no capabilities.

    .PARAMETER Provider
    The provider instance to read capabilities from.

    .OUTPUTS
    System.String[]
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Provider
    )

    $capabilities = @()
    if ($Provider.PSObject.Methods.Name -contains 'GetCapabilities') {
        $capabilities = @($Provider.GetCapabilities())
    }

    # Normalize, validate, and return a stable list.
    $normalized = ConvertTo-IdleCapabilityList -Capabilities $capabilities -Validate -Unique -ErrorPrefix 'Provider capability'

    return @($normalized | Sort-Object -Unique)
}
