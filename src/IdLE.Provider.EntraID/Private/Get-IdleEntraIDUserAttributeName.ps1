function Get-IdleEntraIDUserAttributeName {
    <#
    .SYNOPSIS
    Returns the attributes of a user that the provider always reads, with their names in Microsoft Graph.

    .OUTPUTS
    System.Collections.Specialized.OrderedDictionary
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    return [ordered]@{
        GivenName         = 'givenName'
        Surname           = 'surname'
        DisplayName       = 'displayName'
        UserPrincipalName = 'userPrincipalName'
        Mail              = 'mail'
        Department        = 'department'
        JobTitle          = 'jobTitle'
        OfficeLocation    = 'officeLocation'
        CompanyName       = 'companyName'
    }
}
