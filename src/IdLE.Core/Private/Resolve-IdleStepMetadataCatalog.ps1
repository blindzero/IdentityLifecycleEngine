function Resolve-IdleStepMetadataCatalog {
    <#
    .SYNOPSIS
    Returns the metadata of all step types.

    .DESCRIPTION
    The metadata comes from the loaded step packs, and from Providers.StepMetadata for the step types of the host. Every step
    type can only be defined once. Step packs and the host are trusted, but the metadata must be data-only.

    A step pack is a module with this entry in its manifest. The name of the module does not matter.
    PrivateData = @{ IdLE = @{ Kind = 'StepPack'; StepCatalog = 'StepMetadataCatalog.psd1' } }

    .PARAMETER Providers
    Providers of the host. StepMetadata is optional.

    .OUTPUTS
    Hashtable: step type -> metadata
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $Providers
    )

    $catalog = [hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)
    # Step type -> module, or 'Providers.StepMetadata'.
    $owners = [hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)

    # Helper: Validate a step pack 'Handler' value and bind it to the declaring module.
    function ConvertTo-IdleStepPackHandlerName {
        [CmdletBinding()]
        param(
            [Parameter()]
            [AllowNull()]
            [object] $Value,

            [Parameter(Mandatory)]
            [string] $StepType,

            [Parameter(Mandatory)]
            [string] $SourceName
        )

        if ($Value -isnot [string] -or [string]::IsNullOrWhiteSpace($Value)) {
            throw [System.ArgumentException]::new(
                "$SourceName entry for step type '$StepType' has an invalid 'Handler'. Expected a non-empty function name (string) exported by '$SourceName', e.g. 'Invoke-MyStep' or '$SourceName\Invoke-MyStep'.",
                'Providers'
            )
        }

        $handler = $Value.Trim()

        # Unqualified names are bound to the declaring module so that a same-named function from another
        # module (or the global session) cannot take over the step type.
        if (-not $handler.Contains('\')) {
            return "$SourceName\$handler"
        }

        $parts = $handler.Split('\', 2)
        if ($parts[0] -ne $SourceName -or [string]::IsNullOrWhiteSpace($parts[1])) {
            throw [System.ArgumentException]::new(
                "$SourceName entry for step type '$StepType' declares Handler '$handler' outside of its own module. A step pack may only register its own commands, e.g. '$SourceName\Invoke-MyStep'.",
                'Providers'
            )
        }

        return $handler
    }

    # Helper: Return the step pack marker from a module manifest, or $null if the module is no step pack.
    # Marker shape: PrivateData = @{ IdLE = @{ Kind = 'StepPack'; StepCatalog = 'StepMetadataCatalog.psd1' } }
    function Get-IdleStepPackMarker {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)]
            [System.Management.Automation.PSModuleInfo] $Module
        )

        $privateData = $Module.PrivateData
        if ($privateData -isnot [hashtable] -or -not $privateData.ContainsKey('IdLE')) {
            return $null
        }

        $marker = $privateData['IdLE']
        if ($marker -isnot [hashtable] -or $marker['Kind'] -ne 'StepPack') {
            return $null
        }

        return $marker
    }

    # Helper: Load the catalog file declared by a step pack marker (data-only PSD1 inside the module).
    function Import-IdleStepPackCatalogFile {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)]
            [System.Management.Automation.PSModuleInfo] $Module,

            [Parameter(Mandatory)]
            [hashtable] $Marker
        )

        $relativePath = $Marker['StepCatalog']
        if ($relativePath -isnot [string] -or [string]::IsNullOrWhiteSpace($relativePath) -or [System.IO.Path]::IsPathRooted($relativePath)) {
            throw [System.ArgumentException]::new(
                "Step pack '$($Module.Name)' must declare PrivateData.IdLE.StepCatalog as a path relative to the module folder, e.g. 'StepMetadataCatalog.psd1'.",
                'Providers'
            )
        }

        # The catalog must ship with the module; paths escaping the module folder are rejected.
        $moduleBase = [System.IO.Path]::GetFullPath($Module.ModuleBase).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
        $catalogPath = [System.IO.Path]::GetFullPath((Join-Path -Path $moduleBase -ChildPath $relativePath))
        if (-not $catalogPath.StartsWith($moduleBase + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw [System.ArgumentException]::new(
                "Step pack '$($Module.Name)' declares StepCatalog '$relativePath' outside of its module folder.",
                'Providers'
            )
        }

        if (-not (Test-Path -LiteralPath $catalogPath -PathType Leaf)) {
            throw [System.ArgumentException]::new(
                "Step pack '$($Module.Name)' declares StepCatalog '$relativePath', but the file was not found at '$catalogPath'.",
                'Providers'
            )
        }

        return Import-PowerShellDataFile -LiteralPath $catalogPath
    }

    # Helper: Validate the metadata of one source and add it to the catalog.
    function Add-IdleStepMetadata {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)]
            [hashtable] $Metadata,

            # Module of the step pack, or $null for the host.
            [Parameter()]
            [AllowNull()]
            [System.Management.Automation.PSModuleInfo] $Module
        )

        $sourceName = if ($null -ne $Module) { $Module.Name } else { 'Providers.StepMetadata' }
        # Only first-party step packs may define 'IdLE.*' step types; extensions use '<Owner>.IdLE.Step.*'.
        $firstParty = $null -ne $Module -and (Test-IdleFirstPartyModule -Module $Module)

        foreach ($stepType in $Metadata.PSBase.Keys) {
            if ([string]::IsNullOrWhiteSpace([string]$stepType)) {
                throw [System.ArgumentException]::new("$sourceName contains an empty step type key.", 'Providers')
            }

            $namespaceError = Get-IdleIdentifierNamespaceError -Kind 'StepType' -Identifier $stepType -FirstParty:$firstParty
            if ($null -ne $namespaceError) {
                $definedBy = if ($null -ne $Module) { "step pack '$sourceName'" } else { $sourceName }
                throw [System.ArgumentException]::new("$namespaceError Defined by $definedBy.", 'Providers')
            }

            if ($catalog.ContainsKey($stepType)) {
                throw [System.InvalidOperationException]::new(
                    "DuplicateStepTypeMetadata: Step type '$stepType' is defined in both '$($owners[$stepType])' and '$sourceName'. A step type can only be defined once, it cannot be overridden."
                )
            }

            $label = "$sourceName entry for step type '$stepType'"
            $entry = $Metadata[$stepType]
            if ($entry -isnot [hashtable]) {
                throw [System.ArgumentException]::new("$label must be a hashtable (metadata object).", 'Providers')
            }

            Assert-IdleNoScriptBlock -InputObject $entry -Path "$sourceName['$stepType']"
            Assert-IdleStepMetadataContract -Metadata $entry -StepType $stepType -SourceName $sourceName

            $capabilities = $entry['RequiredCapabilities']
            if (@($capabilities | Where-Object { $null -ne $_ -and $_ -isnot [string] }).Count -gt 0) {
                throw [System.ArgumentException]::new("$label has invalid RequiredCapabilities value. Expected string or string array.", 'Providers')
            }
            $null = ConvertTo-IdleCapabilityList -Capabilities $capabilities -Validate -ErrorPrefix "$label, RequiredCapabilities"

            if ($entry.ContainsKey('Handler')) {
                # Handlers of the host are only in Providers.StepRegistry, so that the execution does not depend on the
                # metadata that was used for planning.
                if ($null -eq $Module) {
                    throw [System.ArgumentException]::new(
                        "$label must not declare 'Handler'. Register host step handlers via Providers.StepRegistry['$stepType'].",
                        'Providers'
                    )
                }
                $entry['Handler'] = ConvertTo-IdleStepPackHandlerName -Value $entry['Handler'] -StepType $stepType -SourceName $sourceName
            }

            $catalog[$stepType] = $entry
            $owners[$stepType] = $sourceName
        }
    }

    # Sorted, so that the first error does not depend on the order in which the modules were loaded.
    foreach ($module in @(Get-Module -All | Sort-Object -Property Name)) {
        $marker = Get-IdleStepPackMarker -Module $module
        if ($null -ne $marker) {
            Add-IdleStepMetadata -Metadata (Import-IdleStepPackCatalogFile -Module $module -Marker $marker) -Module $module
        }
    }

    $hostMetadata = Get-IdlePropertyValue -Object $Providers -Name 'StepMetadata'
    if ($null -ne $hostMetadata) {
        if ($hostMetadata -isnot [hashtable]) {
            throw [System.ArgumentException]::new('Providers.StepMetadata must be a hashtable that maps Step.Type to a metadata object (hashtable).', 'Providers')
        }
        Add-IdleStepMetadata -Metadata $hostMetadata
    }

    return $catalog
}
