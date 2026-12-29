---
title: Extensibility
sidebar_label: Extensibility
doc_type: explanation
---

You extend IdLE with modules. You do not change the engine, and you do not need a fork.

## What you can extend

| Extension | You write | IdLE finds it |
| --- | --- | --- |
| Step type | A function and its metadata: the keys of `With`, the capabilities, the provider | In a loaded module with a step catalog, or in the provider map (`StepRegistry`, `StepMetadata`) |
| Provider | An object with methods, and `GetCapabilities()` | In the provider map |
| Broker for auth sessions | An object with `AcquireAuthSession(Name, Options)` | In the provider map, key `AuthSessionBroker` |
| Event sink | An object with `WriteEvent(event)` | Parameter `-EventSink` of `Invoke-IdlePlan` |

The guides for [steps](https://github.com/blindzero/IdentityLifecycleEngine/blob/main/docs/extend/steps.md), [providers](https://github.com/blindzero/IdentityLifecycleEngine/blob/main/docs/extend/providers.md) and [events](https://github.com/blindzero/IdentityLifecycleEngine/blob/main/docs/extend/events.md) contain the contracts.

## Why the parts are separate

A step type contains the logic for one change, and a provider contains the access to one system. If a step called a system
directly, you could not test it without this system, and you could not use it for another one.

The engine does the common work, so your code stays small. It checks `With`, finds the provider, gets the auth session,
repeats the step after a transient error and builds the result.

Your code must not add these things. They belong to the host:

- User interfaces and prompts
- Sign-in to a target system
- Web servers or schedulers

## Names

Names that start with `IdLE.` are reserved. Your names start with your own prefix, for example
`Contoso.IdLE.Step.Hr.SyncManager` for a step type and `Contoso.IdLE.Hr.Manager.Read` for a capability. So an update of
IdLE cannot collide with your extension. You also cannot replace a step type of another module: a workflow always runs the
code that its author expects.

## What stays stable

From 1.0 on, documented contracts work in all 1.x versions. This includes commands, workflows, requests, plan exports,
handlers, metadata, provider methods, event types and capabilities. If a contract changes, the old form writes a warning
that starts with `DEPRECATED` and works until 2.0 at least.

The text of error messages and undocumented properties can change at any time. The complete rules are in
[Releases](https://github.com/blindzero/IdentityLifecycleEngine/blob/main/docs/develop/releases.md#compatibility-rule).
