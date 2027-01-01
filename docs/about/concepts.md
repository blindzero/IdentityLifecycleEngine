---
title: Concepts
sidebar_label: Concepts
doc_type: explanation
---

IdLE separates what should happen from how it happens. A workflow names the steps as data. The code for them is in the
modules of the step types and the providers.

## How a run works

1. The host creates a **request**: the lifecycle event, the identity and the values that it should have.
2. **Planning** (`New-IdlePlan`): IdLE reads the workflow, checks it and builds a plan for this request. It does not
   change a target system.
3. The host can show, export or compare the plan.
4. **Execution** (`Invoke-IdlePlan`): IdLE runs the steps of the plan in their order. It returns a result and writes
   events.

Most errors appear during planning, so a run does not stop in the middle because of them. Examples are a typing error in the
workflow, a missing value, or a provider that does not support a step.

## Responsibilities

| Part | Is responsible for | Does not |
| --- | --- | --- |
| Host | Creates the request and the providers, authenticates, receives events | |
| Engine | Checks the workflow, builds the plan, runs the steps, retries, writes events | Know a target system or show prompts |
| Workflow | Says what should happen: the steps, their order and their conditions | Contain code or credentials |
| Step type | One change, for example "the account is disabled". It makes the change only if it is necessary. Exception: `IdLE.Step.EmitEvent` writes its event in every run. | Know which target system it works with, or authenticate |
| Provider | Reads and writes one target system | Decide what should happen, or authenticate |

A step is an entry in a workflow. Its step type is the code that runs, for example `IdLE.Step.DisableIdentity`. Many steps
can use the same step type.

This separation is why you can test a workflow with the mock provider and use the same workflow with a real system.

### Providers

A workflow contains only the alias of a provider, for example `Identity`. The host decides which provider is behind the
alias. See [Providers](../use/providers.md).

### Capabilities

A step type declares which capabilities it needs, for example `IdLE.Identity.Disable`. A provider declares which it has.
IdLE compares them during planning.

See [Capabilities](../reference/capabilities.md).

## Principles

- **Built for automation:** IdLE is headless: it has no user interface and never asks for input. It runs in a script, a CI
  job or a service.
- **Fail fast:** IdLE finds most errors during planning, before anything changes. If a step fails during execution, the run
  stops.
- **The plan is fixed:** IdLE executes the steps and values of the plan and does not read the workflow again. Only values
  from earlier steps are added during execution.
- **Change only what is necessary:** Steps that set a state, for example "the account is disabled", change nothing if it is
  already correct. So you can run them again.
- **The host is in control:** Your host decides when IdLE runs, which modules it loads and which accounts it uses.
- **No code or credentials in workflows:** IdLE rejects a workflow that contains code. For credentials, a workflow contains
  only the name of an auth session. The host supplies them.
- **Stable contracts:** Documented contracts work in every release of a major version. If a contract changes, the old form
  still works until the next major version and writes a warning.

## Data without code

Workflows and requests contain only data. IdLE rejects ScriptBlocks and PowerShell expressions in them. So somebody who can
change a workflow cannot run code with the permissions of the host.

The details are in [Security](./security.md).

## Workflows

A workflow is a file for one lifecycle event. It lists the steps in the order in which they run. One workflow is used for
many requests, so four parts adapt it to the data of the run:

| Part | Phase | What it does |
| --- | --- | --- |
| [Context resolver](../use/workflows/context-resolver.md) | Planning, before the steps | Reads data from a target system into `Request.Context` |
| [Condition](../use/workflows/conditions.md) | Planning | Decides if the step belongs to this run |
| [Template](../use/workflows/templates.md) | Planning, for `State.*` right before the step | Inserts a value into `With` |
| [Precondition](../use/workflows/preconditions.md) | Execution, right before the step | Decides if the step may run now |

### Condition or precondition

Both can keep a step from running, but they answer different questions:

- **Condition:** does this step belong to the run? Example: only employees of the sales department get the sales group. For
  all others, the step is `NotApplicable`. This is a normal result, and you already see it in the plan.
- **Precondition:** may this step run now? Example: IdLE disables an account only after the company data on private devices
  is wiped. The step should run, but something is missing. By default, the run stops with `Blocked`.

The "pre" refers to the step, not to the plan: IdLE evaluates the precondition right before the step runs. So it can use
the results of earlier steps, which a condition cannot know.

### Data during the run

`Request.Context` is a snapshot from planning. A precondition does not read it again. Only `State.*`, the values of
earlier steps, comes from the execution.

A condition that refers to a missing path is an error. Otherwise a guard such as "not a member of the protected group"
would pass because its data is missing.

## Plan and export

A plan belongs to one request. It contains the steps with their values, so the execution does not read the
workflow again. Only values of earlier steps (`State.*`) are still open: the plan and its export show the template.

An export is a JSON copy of the plan for people and tools. IdLE cannot execute it.

A run that must match an approved export
builds a new plan and compares it. See [Export a plan for review](../use/plan-export.md).

## Failures

If a step fails, IdLE stops. The next steps can depend on it, so continuing would be a risk. IdLE does not undo the steps
that already ran, because many changes cannot be undone safely.

A workflow can define `OnFailureSteps`, for example to
inform the service desk.

Temporary errors such as throttling are different. If the provider marks an error as transient, IdLE repeats the step
before it counts as failed. The built-in providers do this for the usual temporary errors.

## Events

IdLE writes an event when a run or a step starts, ends or fails. All events of a run have the same correlation ID. The
result contains them, and the host can receive them during the run.

IdLE replaces known secrets in events before they leave the engine.
