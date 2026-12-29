# Examples

## Demo workflows

These workflows need no other systems. The demo script validates, plans and executes them with the mock provider.

| Workflow in `workflows/mock` | Shows |
| --- | --- |
| `joiner-minimal.psd1` | One step that writes an event |
| `joiner-minimal-ensureattributes.psd1` | Set attributes |
| `joiner-ensureentitlement.psd1` | Add a group |
| `joiner-with-condition.psd1` | [Conditions](../docs/use/workflows/conditions.md) |
| `joiner-with-context-resolvers.psd1` | [Context resolvers](../docs/use/workflows/context-resolver.md) |
| `joiner-with-onfailure.psd1` | Steps after a failure |
| `joiner-with-retry-profiles.psd1` | Retry profiles |

Run them from the root of the repository:

```powershell
# Show the names
./examples/Invoke-IdleDemo.ps1 -List

# Run one workflow
./examples/Invoke-IdleDemo.ps1 -Example joiner-minimal

# Run all workflows
./examples/Invoke-IdleDemo.ps1 -All
```

Without parameters, the script shows a list to select from.

## Templates

Starting points for real systems. CI validates and plans every template with stubs, but does not execute them. Use a test
environment first. The demo script cannot run them: they need real providers and a request with values, see
[Providers](../docs/use/providers.md).

| Workflow in `workflows/templates` | Systems | Content |
| --- | --- | --- |
| `ad-joiner.psd1` | Active Directory | Create an account, optional steps for movers |
| `ad-leaver.psd1` | Active Directory | Disable an account, optional group cleanup and move to another OU |
| `ad-joiner-entraconnect-entraid.psd1` | Active Directory, Entra Connect, Entra ID | Create an account, synchronize it, add Entra ID groups |
| `directorysync-entraconnect-trigger-sync.psd1` | Entra Connect | Start a synchronization |
| `entraid-joiner.psd1` | Entra ID | Create an account, optional steps for movers |
| `entraid-leaver.psd1` | Entra ID | Disable an account, optional cleanup |
| `entraid-exo-leaver.psd1` | Entra ID, Exchange Online | Disable an account and change the mailbox |
| `exo-joiner.psd1` | Exchange Online | Mailbox settings for joiners |
| `exo-leaver.psd1` | Exchange Online | Mailbox changes for leavers, with the contact data of the manager |

## Host script

`Invoke-LeaverWithManagerOOF.ps1` reads the manager of a leaver from Active Directory or Entra ID, adds the data to the
request and builds a plan for `exo-leaver.psd1`. It stops after planning and uses a stub for Exchange Online, so it does
not change a mailbox. It needs read access to the directory.

```powershell
./examples/Invoke-LeaverWithManagerOOF.ps1 -UserPrincipalName user@contoso.com
./examples/Invoke-LeaverWithManagerOOF.ps1 -UserPrincipalName user@contoso.com -DirectorySource EntraID
```
