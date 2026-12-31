function Get-IdleADLdapAttributeName {
    <#
    .SYNOPSIS
    Returns the attributes of EnsureAttributes and their LDAP names.

    .DESCRIPTION
    The keys are parameters of Set-ADUser. To clear an attribute, Set-ADUser needs the LDAP name.

    .OUTPUTS
    System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    return @{
        GivenName         = 'givenName'
        Surname           = 'sn'
        DisplayName       = 'displayName'
        Initials          = 'initials'
        SamAccountName    = 'sAMAccountName'
        UserPrincipalName = 'userPrincipalName'
        Description       = 'description'
        Department        = 'department'
        Title             = 'title'
        Company           = 'company'
        Division          = 'division'
        Office            = 'physicalDeliveryOfficeName'
        EmployeeID        = 'employeeID'
        EmployeeNumber    = 'employeeNumber'
        Manager           = 'manager'
        EmailAddress      = 'mail'
        OfficePhone       = 'telephoneNumber'
        MobilePhone       = 'mobile'
        HomePhone         = 'homePhone'
        Fax               = 'facsimileTelephoneNumber'
        HomePage          = 'wWWHomePage'
        StreetAddress     = 'streetAddress'
        City              = 'l'
        State             = 'st'
        PostalCode        = 'postalCode'
        POBox             = 'postOfficeBox'
        Country           = 'c' # Two-letter code. The name of the country is 'co'.
        HomeDirectory     = 'homeDirectory'
        HomeDrive         = 'homeDrive'
        ProfilePath       = 'profilePath'
        ScriptPath        = 'scriptPath'
    }
}
