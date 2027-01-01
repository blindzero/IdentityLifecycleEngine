function New-IdleADAdapter {
    <#
    .SYNOPSIS
    Creates the adapter that runs the commands of the module ActiveDirectory.

    .DESCRIPTION
    - Connect(AuthSession) returns the adapter for the credential of an auth session. Every public method of the provider
      calls it once and uses the result for all commands.
    - Invoke(CommandName, Parameters, AllowNotFound) runs a command with this credential.

    .PARAMETER Credential
    Credential for all commands. Without it, they use the account of the host process.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [pscredential] $Credential
    )

    $adapter = [pscustomobject]@{
        PSTypeName = 'IdLE.ADAdapter'
        Credential = $Credential
    }

    $adapter | Add-Member -MemberType ScriptMethod -Name Connect -Value {
        param([object] $AuthSession)

        # The engine never passes $null: the broker selects the account of the host process with the session type
        # 'HostProcess'. $null is only for direct calls of the provider.
        $sessionCredential = $null
        if ($null -ne $AuthSession -and $AuthSession.PSObject.TypeNames -notcontains 'IdLE.HostProcessAuthSession') {
            if ($AuthSession -is [pscredential]) {
                $sessionCredential = $AuthSession
            }
            elseif ($AuthSession.PSObject.Properties.Name -contains 'Credential') {
                $sessionCredential = $AuthSession.Credential
            }

            # Do not use the account of the host process if the session has another form.
            if ($sessionCredential -isnot [pscredential]) {
                throw "AuthSession format not recognized. Expected: PSCredential, object with a Credential property, or the session type 'HostProcess'."
            }
        }

        $prerequisites = Test-IdleADPrerequisites
        if (-not $prerequisites.IsHealthy) {
            throw "AD provider operation cannot proceed. Required prerequisite(s) missing: $($prerequisites.MissingRequired -join ', ')`n$($prerequisites.Notes -join "`n")"
        }

        if ($null -eq $sessionCredential) {
            return $this
        }
        return New-IdleADAdapter -Credential $sessionCredential
    }

    $adapter | Add-Member -MemberType ScriptMethod -Name Invoke -Value {
        param(
            [string] $CommandName,

            [hashtable] $Parameters,

            # Return $null if the object does not exist.
            [bool] $AllowNotFound
        )

        $commonParameters = @{ ErrorAction = 'Stop' }
        if ($null -ne $this.Credential) {
            $commonParameters['Credential'] = $this.Credential
        }

        try {
            return & $CommandName @Parameters @commonParameters
        }
        catch {
            if ($AllowNotFound -and (Test-IdleADNotFoundError -Exception $_.Exception)) {
                return $null
            }

            # Never retry New-ADUser: the first attempt can have created the account. The next one would find it, and a
            # generated password would be lost.
            if ($CommandName -ne 'New-ADUser') {
                # By name, because the type exists only if the ActiveDirectory module is loaded.
                $isServerDown = $_.Exception.GetType().FullName -eq 'Microsoft.ActiveDirectory.Management.ADServerDownException'
                if ($isServerDown -or $_.Exception -is [System.TimeoutException]) {
                    $_.Exception.Data['Idle.IsTransient'] = $true
                }
            }
            throw
        }
    }

    return $adapter
}
