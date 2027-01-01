function Test-IdleEntraIDNoChange {
    <#
    .SYNOPSIS
    Tests if an error response means that there was nothing to change.

    .DESCRIPTION
    - DELETE with status 404: the account does not exist, or it is not a member.
    - Status 400 when adding a member: Graph also uses this status for invalid requests, so only the message tells them
      apart. Example: "One or more added object references already exist for the following modified properties: 'members'."

    .PARAMETER Method
    HTTP method of the request.

    .PARAMETER Status
    HTTP status of the response, or $null if there was no response.

    .PARAMETER Message
    Value of error.message in the response.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string] $Method,

        [Parameter()]
        [AllowNull()]
        [object] $Status,

        [Parameter()]
        [AllowNull()]
        [string] $Message
    )

    if ($Method -eq 'DELETE') {
        return $Status -eq 404
    }
    return $Status -eq 400 -and $Message -match 'references already exist|already exists|already a member'
}
