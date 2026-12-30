---
title: Entra Connect provider
sidebar_label: Directory Sync (Entra Connect)
doc_type: reference
---

import CodeBlock from '@theme/CodeBlock';

import EntraConnectTriggerSync from '@site/../examples/workflows/templates/directorysync-entraconnect-trigger-sync.psd1';

## Summary

`New-IdleEntraConnectDirectorySyncProvider` creates a provider that starts a synchronization on an Entra Connect server and
reads its state. Default alias in the step type: `DirectorySync`.

## Requirements

- PowerShell remoting (WinRM) from the host to the Entra Connect server
- The module `ADSync` on this server. Entra Connect installs it.
- An account that can run `Start-ADSyncSyncCycle` and `Get-ADSyncScheduler` there with elevated rights

## Authentication

The auth session is a `PSCredential`. The provider opens a remote session with it for every call and closes it again. It
cannot use the account of the host process.

```powershell
$broker = New-IdleAuthSession -DefaultAuthSession $credential -AuthSessionType 'Credential'

$providers = @{
  DirectorySync     = New-IdleEntraConnectDirectorySyncProvider
  AuthSessionBroker = $broker
}
```

## Step types

| Step type | Effect |
| --- | --- |
| `IdLE.Step.TriggerDirectorySync` | Start a synchronization, and optionally wait until it ends |

Keys of `With`:

| Key | Type | Required | Default | Description |
| --- | --- | --- | --- | --- |
| `ComputerName` | String | Yes | – | Name of the Entra Connect server |
| `PolicyType` | String | Yes | – | `Delta` or `Initial` |
| `Wait` | Bool | No | `$false` | Wait until the synchronization ends |
| `TimeoutSeconds` | Int | No | 600 | With `Wait`: the step fails after this time |
| `PollIntervalSeconds` | Int | No | 10 | With `Wait`: time between two checks |

The provider checks `ComputerName` and `PolicyType` during execution. Planning does not report it if one is missing.

The step always waits until the synchronization has started, also without `Wait`. This normally takes some seconds. If it does
not start within 60 seconds, the step fails. With `Wait`, this time counts for `TimeoutSeconds`, but the step checks the
timeout only after the start. So a value below 60 does not make the wait for the start shorter.

## Data for context resolvers

None.

## Options

None.

## Errors

| Message | Cause |
| --- | --- |
| `Failed to establish PSRemoting session` | The server cannot be reached with PowerShell remoting, or the credential is wrong |
| `Missing privileges or elevation` | The account does not have the rights on the server |
| `was triggered, but was not in progress within 60 seconds` | The server accepted the command, but did not start the synchronization. Check the scheduler with `Get-ADSyncScheduler`. The message also comes if the synchronization took less than half a second, because the provider then does not see it. |
| `did not return if a sync cycle is in progress` | `Get-ADSyncScheduler` on the server returned no usable answer |
| `AuthSession must be a [PSCredential]` | The broker returns another type |

## Example

<CodeBlock language="powershell" title="examples/workflows/templates/directorysync-entraconnect-trigger-sync.psd1">{EntraConnectTriggerSync}</CodeBlock>
