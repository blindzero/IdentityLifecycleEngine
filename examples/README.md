# Examples

This folder contains runnable examples for IdLE, organized into categories based on their requirements and intended use.

## Workflow Categories

### Mock
Workflows that run out-of-the-box with `IdLE.Provider.Mock`. These are fully functional demonstrations requiring no external systems.

**Prerequisites:**
- `IdLE` + `IdLE.Steps.Common`
- `IdLE.Provider.Mock`

**Workflows:**
- `joiner-minimal.psd1` — minimal workflow with a single EmitEvent step
- `joiner-minimal-ensureattributes.psd1` — demonstrates EnsureAttributes step with multiple attributes
- `joiner-ensureentitlement.psd1` — demonstrates EnsureEntitlement step for group assignment
- `joiner-with-condition.psd1` — demonstrates conditional step execution
- `joiner-with-context-resolvers.psd1` — reads provider data at planning time and uses it in conditions
- `joiner-with-onfailure.psd1` — demonstrates OnFailureSteps for cleanup and notifications
- `joiner-with-retry-profiles.psd1` — demonstrates different retry profiles per step

### Templates
Starting points for production workflows with real systems (Active Directory, Entra ID, Exchange Online, Entra Connect).
CI validates every template and builds a plan with stub providers. CI does not execute them.

**Prerequisites:**
- A test environment for the target systems, with matching accounts and permissions
- The providers are part of the `IdLE` package. Their external modules (for example `ActiveDirectory`,
  `ExchangeOnlineManagement`) must be installed
- A host script that creates the providers and the request. See [Providers](../docs/use/providers.md)

**Workflows:**
- `ad-joiner.psd1` — Active Directory joiner with optional mover steps
- `ad-leaver.psd1` — Active Directory leaver with optional group cleanup and OU move
- `ad-joiner-entraconnect-entraid.psd1` — AD joiner, Entra Connect sync and Entra ID group assignment
- `directorysync-entraconnect-trigger-sync.psd1` — triggers an Entra Connect sync cycle
- `entraid-joiner.psd1` — Entra ID joiner with optional mover steps
- `entraid-leaver.psd1` — Entra ID leaver with optional cleanup
- `entraid-exo-leaver.psd1` — Entra ID and Exchange Online leaver
- `exo-joiner.psd1` — Exchange Online mailbox settings for joiners
- `exo-leaver.psd1` — Exchange Online mailbox offboarding with manager contact

## Run the demo

From the repository root:

```powershell
pwsh -File .\examples\Invoke-IdleDemo.ps1
```

By default, the demo runs **Mock** workflows only (deterministic, no external dependencies).

### List available workflows

```powershell
# List Mock workflows (default)
.\examples\Invoke-IdleDemo.ps1 -List

# List templates
.\examples\Invoke-IdleDemo.ps1 -List -Category Templates

# List all workflows
.\examples\Invoke-IdleDemo.ps1 -List -Category All
```

### Run specific workflows

```powershell
# Run specific Mock workflow by name
.\examples\Invoke-IdleDemo.ps1 -Example joiner-minimal

# Run all Mock workflows (default category)
.\examples\Invoke-IdleDemo.ps1 -All
```

**Note:** The demo script runs all workflows with the mock provider and without request values. This works for Mock
workflows only. Templates need real providers and a matching request, so use the demo script only to list them.

### Interactive selection

If you run the script without parameters, it will interactively prompt you to select from available Mock workflows.

## How it works

The demo:

- validates the workflow using `Test-IdleWorkflow`
- builds a plan from the workflow (`.psd1`) using `New-IdlePlan`
- executes the plan using `Invoke-IdlePlan` with the mock provider
- prints step results and buffered events

## Host example: leaver with manager contact

`Invoke-LeaverWithManagerOOF.ps1` shows how a host reads the manager of a leaver from Active Directory or Entra ID, adds
the data to the request and builds a plan for `exo-leaver.psd1`. It uses a stub instead of the Exchange Online provider
and stops after planning, so it does not change a mailbox. The manager lookup needs access to the selected directory.

```powershell
.\examples\Invoke-LeaverWithManagerOOF.ps1 -UserPrincipalName user@contoso.com
.\examples\Invoke-LeaverWithManagerOOF.ps1 -UserPrincipalName user@contoso.com -DirectorySource EntraID
```

## Workflow structure

Workflows are **data-only** PSD1 files. A minimal workflow looks like:

```powershell
@{
  Name           = 'Joiner - Minimal Demo'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{
      Name = 'EmitHello'
      Type = 'IdLE.Step.EmitEvent'
      With = @{ Message = 'Hello from workflow.' }
    }
  )
}
```

For details, see [Workflows](../docs/use/workflows.md).

## Events

IdLE buffers all emitted events in the execution result:

```powershell
$result.Events | Select-Object Type, StepName, Message
```

Hosts can optionally stream events live by providing `-EventSink` as an object implementing `WriteEvent(event)`.

## Workflow Matrix

| Workflow File | Category | Runnable with Mock | Required Providers | External Prerequisites |
|---------------|----------|--------------------|--------------------|------------------------|
| joiner-minimal.psd1 | Mock | ✅ Yes | Identity (Mock) | None |
| joiner-minimal-ensureattributes.psd1 | Mock | ✅ Yes | Identity (Mock) | None |
| joiner-ensureentitlement.psd1 | Mock | ✅ Yes | Identity (Mock) | None |
| joiner-with-condition.psd1 | Mock | ✅ Yes | Identity (Mock) | None |
| joiner-with-context-resolvers.psd1 | Mock | ✅ Yes | Identity (Mock) | None |
| joiner-with-onfailure.psd1 | Mock | ✅ Yes | Identity (Mock) | None |
| joiner-with-retry-profiles.psd1 | Mock | ✅ Yes | Identity (Mock) | None |
| ad-joiner.psd1 | Templates | ❌ No | Identity (AD) | Active Directory, credentials |
| ad-leaver.psd1 | Templates | ❌ No | Identity (AD) | Active Directory, credentials |
| ad-joiner-entraconnect-entraid.psd1 | Templates | ❌ No | Directory (AD), DirectorySync, Identity (Entra ID) | AD, Entra Connect, Entra ID, credentials |
| directorysync-entraconnect-trigger-sync.psd1 | Templates | ❌ No | DirectorySync | Entra Connect, credentials |
| entraid-joiner.psd1 | Templates | ❌ No | Identity (Entra ID) | Entra ID, credentials |
| entraid-leaver.psd1 | Templates | ❌ No | Identity (Entra ID) | Entra ID, credentials |
| entraid-exo-leaver.psd1 | Templates | ❌ No | Identity (Entra ID), ExchangeOnline | Entra ID, Exchange Online, credentials |
| exo-joiner.psd1 | Templates | ❌ No | ExchangeOnline | Exchange Online, credentials |
| exo-leaver.psd1 | Templates | ❌ No | ExchangeOnline | Exchange Online, credentials |
