---
title: Walkthrough 2 - Request
sidebar_label: "2. Request"
doc_type: tutorial
---

## Goal

You create the request for a new employee in the sales department.

## Steps

### 1. Create the request

```powershell
$request = New-IdleRequest -LifecycleEvent 'Joiner' -Actor 'HR system' -IdentityKeys @{
  EmployeeId = '12345'
} -Intent @{
  GivenName  = 'Max'
  Surname    = 'Power'
  Department = 'Sales'
}
```

### 2. Read it

- `IdentityKeys` says who it is.
- `Intent` contains the values for this person. The workflow decides which values are necessary.
- `Actor` says who or what started the change.

In real use, a script or a service creates the request, for example from the data of the HR system.

### 3. Create a second request

The second employee works in another department. You use this request on the next page.

```powershell
$itRequest = New-IdleRequest -LifecycleEvent 'Joiner' -Actor 'HR system' -IdentityKeys @{
  EmployeeId = '67890'
} -Intent @{
  GivenName  = 'Anna'
  Surname    = 'Field'
  Department = 'IT'
}
```

## Result

```powershell
$request.CorrelationId
$request.Intent
```

IdLE created a correlation ID. All events of this request will contain it, so you can find them later.

## Next

[Walkthrough 3: build the plan](./03-plan-creation.md)
