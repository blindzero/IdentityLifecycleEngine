---
title: About IdLE
sidebar_label: Introduction
doc_type: explanation
---

![IdLE Logo](/assets/idle_logo_flat_white_text_small.png)

IdLE (IdentityLifecycleEngine) runs identity lifecycle workflows with PowerShell 7. A person joins, changes the role or
leaves. IdLE makes the changes for this in Active Directory, Entra ID, Exchange Online and other systems.

## Why IdLE exists

Manual changes for joiners, movers and leavers take time and cause errors. The usual alternatives have disadvantages too:

- **Your own scripts** start small. Later they contain the rules, the order of the steps and the access to each system in
  one place. They are hard to test, and a change is a risk.
- **Identity management systems** are expensive or complex. Often they do not support all systems that a company uses.

IdLE is between the two. You write what should happen as data, and tested modules make the changes.

## What is different to a script

- **You see the changes first.** IdLE builds a plan and executes it later. You can review the plan or export it.
- **The workflow contains no code.** You can review a change of the workflow without reading a script.
- **The target system can be replaced.** The same step works with Active Directory, with Entra ID or with a mock provider
  for tests.
- **Every run is documented.** IdLE writes an event for each step.

## What IdLE is not

IdLE has no user interface, no scheduler and no database. It does not decide who joins or leaves. Your host does this: a
script, a CI job or a service that creates a request and calls IdLE.

IdLE does not undo changes. If a step fails, the run stops, and the workflow can define steps that run after a failure.

Next: try the [quick start](../use/quickstart.md), or read how the [concepts](./concepts.md) fit together.
