function Test-IdleEntraIDAlreadyMemberMessage {
    <#
    .SYNOPSIS
    Tests if a Microsoft Graph error message says that the object already is a member.

    .DESCRIPTION
    Graph returns status 400 for this case and for invalid requests, so only the message tells them apart. Example:
    "One or more added object references already exist for the following modified properties: 'members'."

    .PARAMETER Message
    The value of error.message in the Graph response.

    .OUTPUTS
    System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Message
    )

    return $Message -match 'references already exist|already exists|already a member'
}
