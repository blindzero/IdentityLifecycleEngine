function Invoke-IdleEntitlementChange {
    # Grants or revokes entitlements, with one bulk call if the provider supports it.
    # Returns one result (Id, Changed, Error, Exception, IsTransient) per entitlement: an error does not prevent the others.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Grant', 'Revoke')]
        [string] $Action,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Provider,

        [Parameter(Mandatory)]
        [string] $IdentityKey,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $Entitlement
    )

    if ($Entitlement.Count -eq 0) { return }

    $bulkMethod = "Bulk${Action}Entitlements"
    if ($Provider.HasMethod($bulkMethod)) {
        foreach ($item in @($Provider.Invoke($bulkMethod, @($IdentityKey, $Entitlement)))) {
            [pscustomobject]@{
                Id          = [string]$item.Entitlement.Id
                Changed     = [bool]$item.Changed
                Error       = [string]$item.Error
                Exception   = $null
                # The marker of the retry logic is on exceptions, a bulk result has only a text.
                IsTransient = $item.PSObject.Properties.Name -contains 'IsTransient' -and $item.IsTransient -eq $true
            }
        }
        return
    }

    foreach ($item in $Entitlement) {
        $change = [pscustomobject]@{ Id = [string]$item.Id; Changed = $false; Error = ''; Exception = $null; IsTransient = $false }
        try {
            $result = $Provider.Invoke("${Action}Entitlement", @($IdentityKey, $item))

            # Providers without a result object are assumed to have changed the assignment.
            $change.Changed = $null -eq $result -or $result.PSObject.Properties.Name -notcontains 'Changed' -or [bool]$result.Changed
        }
        catch {
            $change.Error = $_.Exception.Message
            $change.Exception = $_.Exception
            # PowerShell wraps an exception of a script method, so the marker is on an inner exception.
            # Test-IdleTransientError in IdLE.Core defines the marker, but it is not available in this module.
            for ($inner = $_.Exception; $null -ne $inner; $inner = $inner.InnerException) {
                if ($inner.Data['Idle.IsTransient'] -eq $true) { $change.IsTransient = $true }
            }
        }
        $change
    }
}
