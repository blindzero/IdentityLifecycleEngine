---
title: Walkthrough 2 - Request
sidebar_label: "2. Request"
doc_type: tutorial
---

## Goal

You create the requests for two new employees. One works in the sales department, the other in the IT department.

## Instructions

### 1. Create the request for sales

```powershell
$salesRequest = New-IdleRequest -LifecycleEvent 'Joiner' -Actor 'HR system' -IdentityKeys @{
  UserPrincipalName = 'max.power@example.com'
} -Intent @{
  GivenName  = 'Max'
  Surname    = 'Power'
  Department = 'Sales'
}
```

- `IdentityKeys` says who it is.
- `Intent` contains the values that the account should have. The workflow decides which values are necessary.
- `Actor` says who or what started the change.

In real use, a script or a service creates the request, for example from the data of the HR system.

### 2. Create the request for IT

```powershell
$itRequest = New-IdleRequest -LifecycleEvent 'Joiner' -Actor 'HR system' -IdentityKeys @{
  UserPrincipalName = 'anna.field@example.com'
} -Intent @{
  GivenName  = 'Anna'
  Surname    = 'Field'
  Department = 'IT'
}
```

## Result

Both requests are for the same workflow. Only the values are different:

```powershell
$salesRequest, $itRequest | ForEach-Object { "$($_.LifecycleEvent): $($_.Intent.GivenName), $($_.Intent.Department)" }
```

```text
Joiner: Max, Sales
Joiner: Anna, IT
```

IdLE also gave each request a `CorrelationId`. All events of a run contain it, so you can find them later.

## Next

- [3. Plan](./03-plan-creation.md): see what IdLE would do, before it changes anything
