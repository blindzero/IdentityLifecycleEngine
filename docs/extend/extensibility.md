---
title: Extend IdLE
sidebar_label: Extend IdLE
doc_type: explanation
---

IdLE does not support every system and every change, and it does not need to. You can extend it with your own modules. You do
not change the engine, and you do not need a fork.

:::note

The guides for developers follow after version 1.0. Until then, you find here what is possible and how the parts fit together.

:::

## What you can extend

- **Step types:** your own changes, for example "assign a phone number". You write a function and its metadata. IdLE finds
  the step type as soon as the host loads your module.
- **Providers:** your own target systems, for example an HR system or a ticket system. A provider can also support the
  built-in step types.
- **The broker for auth sessions:** your own source of credentials, for example a password vault.
- **The event sink:** your own target for events, for example a log system.

## Why the parts are separate

A step type contains the logic for one change, and a provider contains the access to one system. If a step called a system
directly, you could not test it without this system, and you could not use it for another one.

The engine does the common work, so your code stays small:

- It checks the input of the step.
- It finds the provider and gets the auth session.
- It repeats the step after a transient error.
- It builds the result.

User interfaces, prompts, the sign-in to a target system and schedulers do not belong in an extension. They are tasks of the
host.

## Names

Names that start with `IdLE.` are reserved for the built-in step types and capabilities. Your names start with your own
prefix, for example `Contoso.IdLE.Step.Hr.SyncManager` for a step type and `Contoso.IdLE.Hr.Manager.Read` for a capability.

So an update of IdLE cannot collide with your extension. You also cannot replace a step type of another module: a workflow
always runs the code that its author expects.

## What stays stable

From 1.0 on, documented contracts work in all 1.x versions. If a contract changes, the old form writes a warning that starts
with `DEPRECATED` and works until 2.0 at least.

The text of error messages and undocumented properties can change at any time.
