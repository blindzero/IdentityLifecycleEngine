function Test-IdleADGroupMember {
    <#
    .SYNOPSIS
    Tests if a user is a direct member of a group.

    .DESCRIPTION
    Uses the user object, like the list of the entitlements. Reading the members of the group is slow for large groups, and
    fails if a member is in another forest.

    .PARAMETER User
    User with the properties MemberOf and PrimaryGroup. MemberOf never contains the primary group.

    .PARAMETER GroupDn
    Distinguished name of the group.

    .OUTPUTS
    System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $User,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $GroupDn
    )

    # AD LDS has no primary groups, so the property can be missing.
    $groups = foreach ($name in 'MemberOf', 'PrimaryGroup') {
        if ($User.PSObject.Properties.Name -contains $name) { $User.$name }
    }
    return @($groups) -contains $GroupDn
}
