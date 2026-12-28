# Live tests

Workflows and a runner to test a release candidate against real systems. CI validates and plans these workflows, but
never executes them. A maintainer runs them by hand.

> **Warning:** These workflows change real systems. Use only test environments and test accounts.

## Preparation

1. Download the ZIP of the release candidate from the GitHub pre-release and extract it. Test this version, not the
   repository.
2. Check out the tag in the repository to get the workflows in this folder.
3. Import the extracted module and check its path:

   ```powershell
   Import-Module <extracted folder>/src/IdLE/IdLE.psd1
   (Get-Module IdLE).ModuleBase
   ```

4. Create the test objects:

   | System | Test objects |
   | --- | --- |
   | Active Directory | one OU for the test user, one OU for disabled users, three groups |
   | Entra ID | three security groups, two Administrative Units |
   | Exchange Online | one test user with a mailbox, one delegate |
   | Entra Connect | a server on which a delta sync is allowed |

5. Create the providers. For the authentication of each provider, see its reference page in `docs/reference/providers/`.

   ```powershell
   $broker = New-IdleAuthSession -SessionMap @{ <# sessions for Directory, MicrosoftGraph, ExchangeOnline, EntraConnect #> }

   $adProviders    = @{ Identity = New-IdleADIdentityProvider; AuthSessionBroker = $broker }
   $graphProviders = @{ Identity = New-IdleEntraIDIdentityProvider; AuthSessionBroker = $broker }
   $exoProviders   = @{ ExchangeOnline = New-IdleExchangeOnlineProvider; AuthSessionBroker = $broker }
   $syncProviders  = @{ DirectorySync = New-IdleEntraConnectDirectorySyncProvider; AuthSessionBroker = $broker }
   ```

## Request values

| Workflows | Keys in `-Intent` |
| --- | --- |
| `ad-*` | `SamAccountName`, `UserPrincipalName`, `OuPath`, `DisabledOuPath`, `GroupADn`, `GroupBDn`, `GroupCDn` |
| `entraid-*` | `UserPrincipalName`, `GroupAId`, `GroupBId`, `GroupCId`, `AdministrativeUnitAId`, `AdministrativeUnitBId` |
| `exchangeonline-*` | `MailboxUpn`, `DelegateUpn` |
| `directorysync-*` | `EntraConnectServer` |

The `*-failure` workflows do not use request values. Pass the same `-Intent` anyway.

## Run

Run the numbered workflows of a provider in order. The runner executes each workflow twice and checks the second run.

```powershell
$common = @{
    Intent          = $intent
    OutputDirectory = './artifacts/live'
    Secret          = $secrets   # SecureString[]: tokens and passwords of the test session
}

./tests/Live/Invoke-IdleLiveTest.ps1 -WorkflowPath ./tests/Live/workflows/ad-1-joiner.psd1 -Providers $adProviders @common
./tests/Live/Invoke-IdleLiveTest.ps1 -WorkflowPath ./tests/Live/workflows/ad-2-mover.psd1 -Providers $adProviders @common
./tests/Live/Invoke-IdleLiveTest.ps1 -WorkflowPath ./tests/Live/workflows/ad-3-leaver.psd1 -Providers $adProviders @common
./tests/Live/Invoke-IdleLiveTest.ps1 -WorkflowPath ./tests/Live/workflows/ad-failure.psd1 -Providers $adProviders @common -ExpectFailure
```

- Use `-DelaySeconds 60` for Entra ID and Exchange Online, because both are eventually consistent.
- The runner compares `Changed` of all steps except `RevokeIdentitySessions`, `TriggerDirectorySync` and `EmitEvent`.
  These steps act in every run.
- `Passed` only covers what IdLE reports. Also check the objects in the target system.
- The output files contain names and IDs from your environment. Do not commit or publish them.

**Combined session (#230):** import `Microsoft.Graph.Users` and `ExchangeOnlineManagement` in one new session, connect
both and run one `entraid-*` and one `exchangeonline-*` workflow. Repeat with the other import order. Note all conflicts.

**Clean up:** delete the test users, and set the groups, Administrative Units and the mailbox back.

## Record the results

Copy [results-template.md](results-template.md) into a comment on the release validation issue. Create a separate issue
for every bug.
