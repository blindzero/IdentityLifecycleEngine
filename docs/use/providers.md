---
title: Providers
sidebar_label: Providers
---

Providers are **system-specific adapters** (for example: Active Directory, Entra ID, Exchange Online) that connect IdLE steps to external systems.

In IdLE, providers are **supplied by your host** (script, CI job, service). Workflows and requests remain **data-only**.

:::info
**Reference-first:** Provider contracts, authentication models, and provider-specific details live in the Reference section.
This page explains how providers are used in the **lifecycle flow** (plan build and execution) without duplicating reference content.
:::

---

## What providers do

A provider typically:

- translates generic IdLE **operations to a system API**
- **exposes capabilities** used during plan validation
- **uses an AuthSessionBroker** (supplied by the host) to access systems
- supports mocking for tests

See the big-picture responsibility model in [Concepts](../about/concepts.md#responsibilities).

---

## Provider mapping (alias → provider instance)

IdLE expects a hashtable of providers keyed by **alias**.

The alias is what workflow steps reference via `With.Provider`.

```powershell
Import-Module -Name IdLE

$providers = @{
  Identity = New-IdleMockIdentityProvider
}
```

:::tip
You can use any provider alias, it is just a string used as a reference.
:::

In your workflow, a step references that alias:

```powershell
@{
  Name = 'Ensure demo attributes'
  Type = 'IdLE.Step.EnsureAttributes'
  With = @{
    Provider    = 'Identity'
    IdentityKey = '{{Request.IdentityKeys.EmployeeId}}'
    Attributes  = @{ Department = '{{Request.Intent.Department}}' }
  }
}
```

---

## When providers are supplied

There are two supported patterns:

### 1) Supply providers during plan build (recommended)

This enables **fail-fast** validation (capabilities, required provider presence) at plan-build time.

```powershell
$plan = New-IdlePlan -WorkflowPath ./joiner.psd1 -Request $request -Providers $providers
$result = Invoke-IdlePlan -Plan $plan
```

### 2) Override providers for the execution

This is useful when:

- you want to run the plan with other provider instances than the ones used during planning

```powershell
$plan = New-IdlePlan -WorkflowPath ./joiner.psd1 -Request $request -Providers $providers

$result = Invoke-IdlePlan -Plan $plan -Providers $otherProviders
```

`-Providers` of `Invoke-IdlePlan` replaces the complete map of the plan, including `AuthSessionBroker`. It does not
replace `-Providers` of `New-IdlePlan`: planning fails if a step needs a capability that no provider offers.

An exported plan (JSON) cannot be executed. See [Plan Export](./plan-export.md).

---

## Authentication (host responsibility)

IdLE workflows **shall not** contain secrets.

Authentication is provided by your host via an **AuthSessionBroker**. Steps that use the Active Directory, Entra ID,
Exchange Online or Entra Connect provider fail without one, also if they do not set `With.AuthSessionName`. The mock
provider does not need a broker.

At a high level, the host is responsible for:

- choosing the auth mechanism (token, certificate, managed identity, workload identity, etc.)
- acquiring and caching sessions as needed
- supplying the broker as `AuthSessionBroker` in the provider map

Generic example (host-managed auth, provider-agnostic):

```powershell
# A step can request an auth session by name and optional options.
$workflowStep = @{
  Name = 'Ensure attributes (example)'
  Type = 'IdLE.Step.EnsureAttributes'
  With = @{
    Provider           = 'Identity'
    AuthSessionName    = 'AD'
    AuthSessionOptions = @{ Role = 'Tier0' }

    IdentityKey = '{{Request.IdentityKeys.EmployeeId}}'
    Attributes  = @{ Department = '{{Request.Intent.Department}}' }
  }
}

# Host configures a broker and supplies it alongside providers.
$adCred   = Get-Credential
$exoToken = '<token-or-object-from-your-exo-login-flow>'

$authSessionBroker = New-IdleAuthSession -SessionMap @{
  @{ AuthSessionName = 'AD' }  = @{ AuthSessionType = 'Credential'; Credential = $adCred }
  @{ AuthSessionName = 'EXO' } = @{ AuthSessionType = 'OAuth';       Credential = $exoToken }
}

$providers = @{
  Identity          = New-IdleMockIdentityProvider
  AuthSessionBroker = $authSessionBroker
}

# In a real host, $request would typically be created earlier from your JML/event payload.
$request = New-IdleRequest -LifecycleEvent 'Joiner' -IdentityKeys @{ EmployeeId = '12345' } -Intent @{ Department = 'IT' }
$plan = New-IdlePlan -WorkflowPath ./joiner.psd1 -Request $request -Providers $providers
Invoke-IdlePlan -Plan $plan
```

During execution, the step will call `Context.AcquireAuthSession(AuthSessionName, AuthSessionOptions)` and pass the returned `AuthSession` to the provider method (if the provider supports an `AuthSession` parameter).

### Use the identity of the host process

The Active Directory and Exchange Online providers can work without a session object: Active Directory then uses the
account that runs the process, Exchange Online the connection opened with `Connect-ExchangeOnline`. Supply a broker
that returns `$null`:

```powershell
$authSessionBroker = [pscustomobject]@{}
$authSessionBroker | Add-Member -MemberType ScriptMethod -Name AcquireAuthSession -Value { param($Name, $Options) $null }
```

:::warning
Do not store credentials, tokens, or executable ScriptBlocks in workflow files.
Keep workflows and requests **data-only**.
:::

Provider-specific authentication variants and required options are documented in the provider reference. For authentication patterns and provider contracts, see:

- [Reference: Providers](../reference/providers.md)

---

## Next steps

- If you have not done so yet, start with the [Quick Start](quickstart.md).
- For the full end-to-end flow, follow the [Walkthrough](walkthrough/01-workflow-definition.md).
- For full specifications and examples, use the [Reference](../reference/intro-reference.md) section.
