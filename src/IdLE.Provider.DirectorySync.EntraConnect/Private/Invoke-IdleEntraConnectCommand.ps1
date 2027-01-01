function Invoke-IdleEntraConnectCommand {
    <#
    .SYNOPSIS
    Runs a script on the Entra Connect server.

    .PARAMETER ComputerName
    Name of the server.

    .PARAMETER AuthSession
    Auth session of the broker. Must be a PSCredential.

    .PARAMETER Action
    What the script does, for the error message. Example: 'start sync cycle'

    .PARAMETER ScriptBlock
    Script. The server can have Windows PowerShell 5.1.

    .PARAMETER ArgumentList
    Arguments of the script.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [Parameter(Mandatory)]
        [object] $AuthSession,

        [Parameter(Mandatory)]
        [string] $Action,

        [Parameter(Mandatory)]
        [scriptblock] $ScriptBlock,

        [Parameter()]
        [object[]] $ArgumentList = @()
    )

    if ($AuthSession -isnot [pscredential]) {
        throw "AuthSession must be a [PSCredential] for PSRemoting session creation. Received: [$($AuthSession.GetType().FullName)]"
    }

    try {
        # With ComputerName, the command opens a remote session and closes it again.
        return Invoke-Command -ComputerName $ComputerName -Credential $AuthSession -ScriptBlock $ScriptBlock -ArgumentList $ArgumentList -ErrorAction Stop
    }
    catch {
        $message = $_.Exception.Message
        if ($_.Exception -is [System.Management.Automation.Remoting.PSRemotingTransportException]) {
            $message = "Failed to establish PSRemoting session to '$ComputerName': $message"
        }
        if ($message -match 'access.*denied|permission|privilege|elevation|administrator|unauthorized') {
            throw "Failed to $Action. Missing privileges or elevation. The AuthSession must provide an elevated execution context. Original error: $message"
        }
        throw "Failed to ${Action}: $message"
    }
}
