function ConvertTo-IdlePlanExportObject {
    <#
    .SYNOPSIS
    Converts a plan to the format of the plan export.

    .DESCRIPTION
    The format is described in docs/reference/plan-export-format.md. The result contains only data, and equal plans have equal
    results: the keys of data objects are sorted. The version of the engine and the time of the planning are not in it.

    .PARAMETER Plan
    Plan of New-IdlePlanObject.

    .OUTPUTS
    System.Collections.Specialized.OrderedDictionary
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Plan
    )

    # Limit for identityKeys, intent and context, so that the size of an export stays reasonable.
    $maxFieldBytes = 65536

    function Get-IdleExportText {
        param([object] $Object, [string] $Name)
        return ConvertTo-NullIfEmptyString -Value (Get-IdlePropertyValue -Object $Object -Name $Name)
    }

    # Redacts data and sorts its keys. Every value of a workflow or request must pass through this function.
    function ConvertTo-IdleExportData {
        param([object] $Value)
        return ConvertTo-IdleCanonicalData -Value (Copy-IdleRedactedObject -Value $Value)
    }

    function ConvertTo-IdleExportRequestField {
        param([object] $Request, [string] $Name)

        $value = ConvertTo-IdleExportData -Value (Get-IdlePropertyValue -Object $Request -Name $Name)
        if ($null -eq $value) { return $null }

        $byteCount = [System.Text.Encoding]::UTF8.GetByteCount((ConvertTo-Json -InputObject $value -Depth 20 -Compress))
        if ($byteCount -gt $maxFieldBytes) { return "[TRUNCATED - $byteCount bytes]" }
        return $value
    }

    function ConvertTo-IdleExportWarning {
        param([object] $Warning, [switch] $IncludeStep)

        $map = [ordered]@{}
        $map.code = Get-IdleExportText -Object $Warning -Name 'Code'
        $map.type = Get-IdleExportText -Object $Warning -Name 'Type'
        if ($IncludeStep) { $map.step = Get-IdleExportText -Object $Warning -Name 'Step' }
        $map.source = Get-IdleExportText -Object $Warning -Name 'Source'
        $map.paths = @(Get-IdlePropertyValue -Object $Warning -Name 'Paths')
        $map.message = Get-IdleExportText -Object $Warning -Name 'Message'
        return $map
    }

    function ConvertTo-IdleExportStep {
        param([object] $Step, [string] $Id)

        $with = Get-IdlePropertyValue -Object $Step -Name 'With'
        $condition = Get-IdlePropertyValue -Object $Step -Name 'Condition'
        $precondition = Get-IdlePropertyValue -Object $Step -Name 'Precondition'
        $source = Get-IdlePropertyValue -Object $Step -Name 'Source'

        $preconditionMap = $null
        if ($null -ne $precondition) {
            $onFalse = Get-IdleExportText -Object $Step -Name 'OnPreconditionFalse'
            $preconditionMap = [ordered]@{
                expression = ConvertTo-IdleExportData -Value $precondition
                # 'Blocked' is the engine default if the workflow does not set OnPreconditionFalse.
                onFalse    = if ($null -eq $onFalse) { 'Blocked' } else { $onFalse }
                event      = ConvertTo-IdleExportData -Value (Get-IdlePropertyValue -Object $Step -Name 'PreconditionEvent')
            }
        }

        return [ordered]@{
            id           = $Id
            name         = Get-IdleExportText -Object $Step -Name 'Name'
            stepType     = Get-IdleExportText -Object $Step -Name 'Type'
            status       = Get-IdleExportText -Object $Step -Name 'Status'
            provider     = Get-IdleExportText -Object $with -Name 'Provider'
            # Conditions are exported as declared in the workflow. The planning result is in 'status'.
            condition    = [ordered]@{
                type       = if ($null -eq $condition) { 'always' } else { 'when' }
                expression = ConvertTo-IdleExportData -Value $condition
            }
            precondition = $preconditionMap
            retryProfile = Get-IdleExportText -Object $Step -Name 'RetryProfile'
            inputs       = ConvertTo-IdleExportData -Value $with
            source       = if ($null -eq $source) { $null } else {
                [ordered]@{
                    module  = Get-IdleExportText -Object $source -Name 'Module'
                    version = Get-IdleExportText -Object $source -Name 'Version'
                }
            }
            warnings     = @(Get-IdlePropertyValue -Object $Step -Name 'Warnings' | Where-Object { $null -ne $_ } | ForEach-Object { ConvertTo-IdleExportWarning -Warning $_ })
        }
    }

    function ConvertTo-IdleExportStepList {
        param([string] $PropertyName, [string] $IdPrefix)

        $position = 0
        foreach ($step in @(Get-IdlePropertyValue -Object $Plan -Name $PropertyName | Where-Object { $null -ne $_ })) {
            $position++
            ConvertTo-IdleExportStep -Step $step -Id ('{0}-{1:00}' -f $IdPrefix, $position)
        }
    }

    $request = Get-IdlePropertyValue -Object $Plan -Name 'Request'

    # Sorted by the ordinal value of the alias, so that the culture of the host does not matter. The configuration of a
    # provider is never exported.
    $providerSources = Get-IdlePropertyValue -Object $Plan -Name 'ProviderSources'
    $aliases = [string[]]@(if ($null -ne $providerSources) { $providerSources.PSBase.Keys })
    [System.Array]::Sort($aliases, [System.StringComparer]::Ordinal)

    return [ordered]@{
        schemaVersion = '2.0'
        engine        = [ordered]@{
            name = 'IdLE'
        }
        request       = [ordered]@{
            type          = Get-IdleExportText -Object $request -Name 'LifecycleEvent'
            correlationId = Get-IdleExportText -Object $request -Name 'CorrelationId'
            actor         = Get-IdleExportText -Object $request -Name 'Actor'
            input         = [ordered]@{
                identityKeys = ConvertTo-IdleExportRequestField -Request $request -Name 'IdentityKeys'
                intent       = ConvertTo-IdleExportRequestField -Request $request -Name 'Intent'
                context      = ConvertTo-IdleExportRequestField -Request $request -Name 'Context'
            }
        }
        plan          = [ordered]@{
            id             = Get-IdleExportText -Object $Plan -Name 'CorrelationId'
            workflowName   = Get-IdleExportText -Object $Plan -Name 'WorkflowName'
            steps          = @(ConvertTo-IdleExportStepList -PropertyName 'Steps' -IdPrefix 'step')
            onFailureSteps = @(ConvertTo-IdleExportStepList -PropertyName 'OnFailureSteps' -IdPrefix 'onfailure')
            providers      = @(foreach ($alias in $aliases) {
                    [ordered]@{
                        alias   = $alias
                        module  = Get-IdleExportText -Object $providerSources[$alias] -Name 'Module'
                        version = Get-IdleExportText -Object $providerSources[$alias] -Name 'Version'
                    }
                })
            warnings       = @(Get-IdlePropertyValue -Object $Plan -Name 'Warnings' | Where-Object { $null -ne $_ } | ForEach-Object { ConvertTo-IdleExportWarning -Warning $_ -IncludeStep })
        }
        metadata      = [ordered]@{
            generatedBy = 'Export-IdlePlanObject'
            environment = $null
            labels      = @()
        }
    }
}
