function Assert-IdleADAttribute {
    <#
    .SYNOPSIS
    Fails if the workflow uses an attribute that the operation does not support.

    .PARAMETER Operation
    CreateIdentity or EnsureAttributes.

    .PARAMETER Attributes
    Attributes from the workflow.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('CreateIdentity', 'EnsureAttributes')]
        [string] $Operation,

        [Parameter(Mandatory)]
        [hashtable] $Attributes
    )

    $supported = if ($Operation -eq 'CreateIdentity') {
        'SamAccountName', 'UserPrincipalName', 'Name', 'Path', 'Enabled', 'GivenName', 'Surname', 'DisplayName', 'Description', 'Department',
        'Title', 'EmailAddress', 'Manager', 'AccountPassword', 'AccountPasswordAsPlainText', 'ResetOnFirstLogin', 'AllowPlainTextPasswordOutput'
    }
    else {
        (Get-IdleADLdapAttributeName).Keys
    }

    $unsupported = @($Attributes.PSBase.Keys | Where-Object { $_ -ne 'OtherAttributes' -and $_ -notin $supported })
    if ($unsupported.Count -gt 0) {
        $hint = "For other attributes, use 'OtherAttributes' with the LDAP names, for example OtherAttributes = @{ mobile = '123' }."
        throw "AD Provider: Unsupported attributes: $($unsupported -join ', '). Supported for ${Operation}: $(($supported | Sort-Object) -join ', '). $hint"
    }

    $otherAttributes = $Attributes['OtherAttributes']
    if ($null -ne $otherAttributes -and $otherAttributes -isnot [hashtable]) {
        throw "AD Provider: 'OtherAttributes' must be a hashtable. Received type: $($otherAttributes.GetType().FullName)"
    }
}
