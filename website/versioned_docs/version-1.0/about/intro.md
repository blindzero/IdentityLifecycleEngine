---
title: About IdLE
sidebar_label: Introduction
doc_type: explanation
---

![IdLE Logo](/assets/idle_logo_flat_white_text_small.png)

IdLE (IdentityLifecycleEngine) is a headless PowerShell engine for joiner, mover and leaver (JML) workflows. A person
joins, changes the role or leaves, and IdLE makes the changes in Active Directory, Entra ID, Exchange Online and other
systems. It can also start a synchronization in Entra Connect.

## Why IdLE exists

Manual changes for joiners, movers and leavers take time and cause errors. The usual alternatives have disadvantages too:

- **Your own scripts** start small. Later they contain the rules, the order of the steps and the access to each system in
  one place. They are hard to test, and a change is a risk.
- **Identity management systems** are expensive or complex. Often they do not support all systems that a company uses.

IdLE is between the two. You write what should happen as data, and tested modules make the changes.

## Who IdLE is for

IdLE is for teams that want to automate JML processes with PowerShell and replace manual work or scripts that became too
large:

- **Administrators** save time and avoid mistakes: every joiner, mover and leaver follows a defined workflow. Basic
  PowerShell knowledge is enough, even for more complex workflows.
- **Engineers** maintain one engine instead of many scripts: it runs headless in their jobs and services, and their own
  providers connect more systems.
- **IT, security and governance leads** keep control: they can approve a plan before anything changes, and every run is
  traceable.

IdLE is worth it if several systems depend on each other, if roles need different rules, or if somebody must approve
changes first.

For a few accounts each year or just one central system, a simple script is enough. For a self-service portal or access
reviews, use an identity management system.

## What is different to a script

- **Workflows are data, not code.** Read and review a workflow without knowing the engine or the commands of each system.
  A workflow file lists steps, values and conditions. IdLE rejects code or scripts in workflows. Test a workflow with the
  mock provider before you run it in production.
- **Plan first, then run.** IdLE creates a plan first. See every step and its values before it runs, or export the plan for
  an approval. Then execute the plan. An event for each step makes the run traceable.
- **Provider-independent and extensible.** The engine does not depend on any system. The same step works with Active
  Directory or Entra ID. Use the built-in providers for common Microsoft systems or extend IdLE with your own.

The [principles](./concepts.md#principles) describe how IdLE behaves in every run.

## What IdLE is not

IdLE has no user interface, no scheduler and no database. It does not decide who joins or leaves. Your host does this: a
script, a CI job or a service that creates a request and calls IdLE.

IdLE does not undo changes. If a step fails, the run stops, and the workflow can define steps that run after a failure.

Next: try the [quick start](../use/quickstart.md), or read how the [concepts](./concepts.md) fit together.
