---
external help file: IdLE-help.xml
Module Name: IdLE
online version:
schema: 2.0.0
---

# New-IdleExchangeOnlineProvider

## SYNOPSIS
Creates an Exchange Online mailbox provider for IdLE.

## SYNTAX

```
New-IdleExchangeOnlineProvider [[-Adapter] &lt;Object&gt;] [-ProgressAction &lt;ActionPreference&gt;] [&lt;CommonParameters&gt;]
```

## DESCRIPTION
This provider integrates with Exchange Online for mailbox lifecycle management operations.
It supports mailbox reporting, type conversions, and Out of Office configuration management.

The provider implements the mailbox-specific provider contract used by IdLE.Steps.Mailbox.

Identity addressing:
- UserPrincipalName (UPN) - preferred
- Primary SMTP address (email)
- Mailbox GUID (for deterministic operations)

The canonical identity key for all outputs is the primary SMTP address.

Authentication:
An AuthSessionBroker in Providers is required.
The auth session is an object with AccessToken, and Organization
or UserPrincipalName.
The provider opens its own connection for each session, so every step runs with the
permissions of its session.
With the session type 'HostProcess', the provider uses the connection that the host
opened with Connect-ExchangeOnline.

Prerequisites:
- ExchangeOnlineManagement PowerShell module must be installed
- App-only authentication with -CertificateThumbprint works only on Windows.
Use -CertificateFilePath on other platforms.
- With the session type 'HostProcess': an open connection before the provider is used

## EXAMPLES

### EXAMPLE 1
```
# The host has an access token for https://outlook.office365.com/.default
$session = [pscustomobject]@{ AccessToken = $token; Organization = 'contoso.onmicrosoft.com' }
$plan = New-IdlePlan -WorkflowPath './workflow.psd1' -Request $request -Providers @{
    ExchangeOnline = New-IdleExchangeOnlineProvider
    AuthSessionBroker = New-IdleAuthSession -DefaultAuthSession $session -AuthSessionType 'OAuth'
}
```

### EXAMPLE 2
```
# Use the connection of the host, for example with a certificate
Connect-ExchangeOnline -CertificateThumbprint $thumbprint -AppId $appId -Organization 'contoso.onmicrosoft.com'
$plan = New-IdlePlan -WorkflowPath './workflow.psd1' -Request $request -Providers @{
    ExchangeOnline = New-IdleExchangeOnlineProvider
    AuthSessionBroker = New-IdleAuthSession -AuthSessionType 'HostProcess'
}
```

## PARAMETERS

### -Adapter
Internal parameter for dependency injection during testing.
Allows unit tests to inject
a fake adapter without requiring a real Exchange Online environment.

```yaml
Type: Object
Parameter Sets: (All)
Aliases:

Required: False
Position: 1
Default value: None
Accept pipeline input: False
Accept wildcard characters: False
```

### -ProgressAction
Common parameter (PowerShell 7.4 and later). Controls how PowerShell responds to progress updates of this command.

```yaml
Type: ActionPreference
Parameter Sets: (All)
Aliases: proga

Required: False
Position: Named
Default value: None
Accept pipeline input: False
Accept wildcard characters: False
```

### CommonParameters
This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable, -InformationAction, -InformationVariable, -OutVariable, -OutBuffer, -PipelineVariable, -Verbose, -WarningAction, and -WarningVariable. For more information, see [about_CommonParameters](http://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

## OUTPUTS

### PSCustomObject with IdLE mailbox provider contract methods
## NOTES
Requires Exchange Online Management module and appropriate permissions:
- Exchange.ManageAsApp (app-only)
- Exchange Administrator or Global Administrator role (delegated)
- Required role: Mail Recipients (manage mailboxes)

See the IdLE provider documentation for detailed setup.

## RELATED LINKS
