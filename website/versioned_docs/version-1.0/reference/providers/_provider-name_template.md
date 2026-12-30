---
title: <Target system> provider
sidebar_label: <Target system>
doc_type: reference
---

<!-- Copy this file to provider-<name>.md. Keep all sections and their order. Write "None." if a section does not apply. -->

## Summary

`<New-Idle...Provider>` creates a provider for <objects> in <target system>. Default alias in the step types: `<Alias>`.

## Requirements

- <Module and version, operating system, network>
- <Permissions, as a table if there are more than two>

## Authentication

The auth session is a <type>. <What the session type `HostProcess` does.>

```powershell
$broker = New-IdleAuthSession -DefaultAuthSession <value> -AuthSessionType '<type>'

$providers = @{
  <Alias>           = <New-Idle...Provider>
  AuthSessionBroker = $broker
}
```

## Step types

| Step type | Effect |
| --- | --- |
| `IdLE.Step.<Name>` | <One sentence> |

- `IdentityKey` is <formats>.
- <Entitlement kinds and the format of `Id`>

## Attributes

<!-- Only for providers of accounts: attributes of CreateIdentity and EnsureAttributes. -->

## Data for context resolvers

| Capability | Values |
| --- | --- |
| `IdLE.Identity.Read` | <Attributes> |

## Options

| Parameter | Default | Description |
| --- | --- | --- |

## Errors

| Message | Cause |
| --- | --- |

## Example

<A workflow, or a step>
