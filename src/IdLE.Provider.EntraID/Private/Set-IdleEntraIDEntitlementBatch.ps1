function Set-IdleEntraIDEntitlementBatch {
    <#
    .SYNOPSIS
    Implements BulkGrantEntitlements and BulkRevokeEntitlements of the provider.

    .DESCRIPTION
    Sends the changes in batches. An error of one entitlement is in its result and does not prevent the others.

    .PARAMETER Adapter
    Adapter of the auth session.

    .PARAMETER Action
    Grant or Revoke.

    .PARAMETER IdentityKey
    Object ID, UPN or mail address of the user.

    .PARAMETER Entitlements
    Entitlements from the workflow.

    .OUTPUTS
    One PSCustomObject (PSTypeName: IdLE.BulkProviderResult) for each entitlement.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Internal function. IdLE plans changes before it executes them.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object] $Adapter,

        [Parameter(Mandatory)]
        [ValidateSet('Grant', 'Revoke')]
        [string] $Action,

        [Parameter(Mandatory)]
        [string] $IdentityKey,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $Entitlements
    )

    $user = Get-IdleEntraIDUser -Adapter $Adapter -IdentityKey $IdentityKey

    # Resolve all entries first, so that a wrong one fails before any change.
    $resolved = @(foreach ($entitlement in $Entitlements) { Resolve-IdleEntraIDEntitlement -Adapter $Adapter -Entitlement $entitlement -TrustObjectId })

    # Microsoft Graph allows 20 requests in one batch.
    for ($start = 0; $start -lt $resolved.Count; $start += 20) {
        $batch = @($resolved | Select-Object -Skip $start -First 20)

        $requests = @(
            for ($i = 0; $i -lt $batch.Count; $i++) {
                $request = Get-IdleEntraIDMemberRequest -Adapter $Adapter -Action $Action -Entitlement $batch[$i] -UserId $user.id
                $entry = @{ id = "$i"; method = $request.Method; url = $request.Path }
                if ($null -ne $request.Body) {
                    $entry['headers'] = @{ 'Content-Type' = 'application/json' }
                    $entry['body'] = $request.Body
                }
                $entry
            }
        )

        # The responses can have another order than the requests.
        foreach ($response in $Adapter.Invoke('POST', '/$batch', @{ requests = $requests }).responses) {
            $message = $null
            $changed = $response.status -ge 200 -and $response.status -lt 300
            if (-not $changed) {
                $body = Get-IdleEntraIDGraphResponseProperty -InputObject $response -PropertyName 'body'
                $graphError = Get-IdleEntraIDGraphResponseProperty -InputObject $body -PropertyName 'error'
                $graphMessage = Get-IdleEntraIDGraphResponseProperty -InputObject $graphError -PropertyName 'message'
                if (-not (Test-IdleEntraIDNoChange -Method $requests[[int]$response.id].method -Status $response.status -Message $graphMessage)) {
                    $message = "HTTP $($response.status): $graphMessage"
                }
            }

            [pscustomobject]@{
                PSTypeName  = 'IdLE.BulkProviderResult'
                Operation   = "${Action}Entitlement"
                IdentityKey = $IdentityKey
                Changed     = $changed
                Error       = $message
                IsTransient = $null -ne $message -and (Test-IdleEntraIDTransientStatus -Status $response.status)
                Entitlement = $batch[[int]$response.id]
            }
        }
    }
}
