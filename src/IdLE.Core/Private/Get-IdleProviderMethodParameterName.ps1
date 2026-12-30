function Get-IdleProviderMethodParameterName {
    <#
    .SYNOPSIS
    Returns the names of the parameters of a provider method, if it declares a given parameter.

    .DESCRIPTION
    The names are in the order of the declaration. If a compiled method, for example of a PowerShell class, has several
    overloads, the first one with the parameter counts.

    .PARAMETER ProviderMethod
    Method of the provider object.

    .PARAMETER Including
    Parameter that the method must declare. Not case-sensitive.

    .OUTPUTS
    System.String. Nothing if the method does not declare the parameter.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Management.Automation.PSMethodInfo] $ProviderMethod,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Including
    )

    if ($ProviderMethod -is [System.Management.Automation.PSScriptMethod]) {
        $block = $ProviderMethod.Script.Ast.ParamBlock
        $names = @(if ($null -ne $block) { $block.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath } })
        if ($names -contains $Including) { $names }
        return
    }

    # Example: 'System.Object ListEntitlements(string IdentityKey, System.Object AuthSession, string Kind)'
    foreach ($definition in $ProviderMethod.OverloadDefinitions) {
        $names = @([regex]::Matches($definition, '\s(\w+)(?=,|\)$)') | ForEach-Object { $_.Groups[1].Value })
        if ($names -contains $Including) { return $names }
    }
}
