function Get-IdleADNewUserParameter {
    <#
    .SYNOPSIS
    Returns the parameters of New-ADUser for the attributes of a workflow, without the password.

    .PARAMETER Adapter
    Adapter of the auth session.

    .PARAMETER IdentityKey
    GUID, UPN or sAMAccountName of the new user.

    .PARAMETER Attributes
    Attributes from the workflow.

    .OUTPUTS
    System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [object] $Adapter,

        [Parameter(Mandatory)]
        [string] $IdentityKey,

        [Parameter(Mandatory)]
        [hashtable] $Attributes
    )

    $parameters = @{}
    foreach ($name in 'SamAccountName', 'UserPrincipalName', 'Path', 'GivenName', 'Surname', 'DisplayName', 'Description', 'Department', 'Title', 'EmailAddress') {
        if ($Attributes.ContainsKey($name)) { $parameters[$name] = $Attributes[$name] }
    }

    $keyType = Get-IdleADKeyType -Key $IdentityKey
    if ([string]::IsNullOrWhiteSpace($parameters['SamAccountName'])) {
        if ($keyType -ne 'sAMAccountName') {
            throw "SamAccountName is required when IdentityKey is a $keyType. Please provide 'SamAccountName' in Attributes. IdentityKey: '$IdentityKey'"
        }
        $parameters['SamAccountName'] = $IdentityKey
    }
    if ($keyType -eq 'UPN' -and [string]::IsNullOrWhiteSpace($parameters['UserPrincipalName'])) {
        $parameters['UserPrincipalName'] = $IdentityKey
    }

    # Common name (CN) of the user
    $fullName = if (-not [string]::IsNullOrWhiteSpace($Attributes['GivenName']) -and -not [string]::IsNullOrWhiteSpace($Attributes['Surname'])) {
        "$($Attributes['GivenName']) $($Attributes['Surname'])"
    }
    $parameters['Name'] = @($Attributes['Name'], $Attributes['DisplayName'], $fullName, $IdentityKey) |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        Select-Object -First 1

    if ($null -ne $Attributes['Manager']) {
        $parameters['Manager'] = Resolve-IdleADManager -Adapter $Adapter -Value $Attributes['Manager']
    }
    if ($null -ne $Attributes['OtherAttributes'] -and $Attributes['OtherAttributes'].PSBase.Count -gt 0) {
        $parameters['OtherAttributes'] = $Attributes['OtherAttributes']
    }

    return $parameters
}
