function Invoke-IdleStepEnsureAttributes {
    <#
    .SYNOPSIS
    Sets or clears attributes of an account.

    .DESCRIPTION
    The step changes only attributes that have another value. All other attributes stay as they are.

    .PARAMETER With
    Keys of With in the workflow:
    - IdentityKey: Account, for example a UPN. The supported forms depend on the provider.
    - Attributes: Attribute names and values, at least one. `$null` clears an attribute. The provider defines the names.

    .PARAMETER Provider
    Provider handle created by the engine (see docs/extend/steps.md).

    .EXAMPLE
    @{
      Name = 'Set department and clear phone number'
      Type = 'IdLE.Step.EnsureAttributes'
      With = @{
        IdentityKey = '{{Request.IdentityKeys.UserPrincipalName}}'
        Attributes  = @{
          Department  = '{{Request.Intent.Department}}'
          MobilePhone = $null
        }
      }
    }

    .OUTPUTS
    System.Collections.Hashtable (Changed, Data)
    - Data.Attributes: List with `Name`, `Changed` and `Error` for each attribute.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable] $With,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Provider
    )

    $identityKey = [string]$With.IdentityKey
    $attributes = $With.Attributes
    if ($attributes.Count -eq 0) {
        throw "EnsureAttributes requires With.Attributes to contain at least one attribute."
    }

    $anyChanged = $false
    $attributeResults = @()

    # Provider contract: EnsureAttributes(IdentityKey, Attributes), or EnsureAttribute(IdentityKey, Name, Value) for each attribute.
    # Both return an object with the property Changed.
    if ($Provider.HasMethod('EnsureAttributes')) {
        # Fast path: one provider call for all attributes.
        $result = $Provider.Invoke('EnsureAttributes', @($identityKey, $attributes))

        if ($null -ne $result -and ($result.PSObject.Properties.Name -contains 'Changed')) {
            $anyChanged = [bool]$result.Changed
        }

        if ($null -ne $result -and ($result.PSObject.Properties.Name -contains 'Attributes')) {
            $attributeResults = $result.Attributes
        }
        else {
            # Without per-attribute details from the provider, report the overall result per attribute.
            foreach ($key in $attributes.PSBase.Keys) {
                $attributeResults += @{
                    Name    = $key
                    Changed = $anyChanged
                    Error   = $null
                }
            }
        }
    }
    else {
        foreach ($key in $attributes.PSBase.Keys) {
            $attrName = [string]$key

            # A typed object array keeps a $null value as positional argument ("clear attribute").
            $callArguments = [object[]]::new(3)
            $callArguments[0] = $identityKey
            $callArguments[1] = $attrName
            $callArguments[2] = $attributes[$key]

            $result = $Provider.Invoke('EnsureAttribute', $callArguments)

            $changed = $null -ne $result -and ($result.PSObject.Properties.Name -contains 'Changed') -and [bool]$result.Changed
            if ($changed) {
                $anyChanged = $true
            }

            $attributeResults += @{
                Name    = $attrName
                Changed = $changed
                Error   = $null
            }
        }
    }

    return @{
        Changed = $anyChanged
        Data    = @{ Attributes = $attributeResults }
    }
}
