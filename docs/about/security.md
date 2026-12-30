---
title: Security
sidebar_label: Security
doc_type: explanation
---

IdLE changes accounts with the permissions of your host. So it matters who can control what IdLE does. IdLE separates data
that may come from anybody from code that only the host may load.

## Untrusted data

Workflows and requests can come from other people or systems. They must contain only data:

- IdLE rejects ScriptBlocks at every level of these inputs and names the place in the error. The same check applies to the
  provider map and to the execution options.
- IdLE reads a workflow without executing it, so PowerShell expressions in the file cause an error too.

Templates cannot be used to execute something either. They insert only values with a simple type, and only from the
allowed paths. IdLE does not search inserted values for templates again.

A workflow still decides which accounts change. Who can edit a workflow can disable every account that the provider
reaches. So protect workflow files and review changes as you do for code.

## Trusted code

The host loads these parts, and they run with its permissions:

- Step types and providers
- The broker for auth sessions
- The event sink

IdLE checks their form, but not what they do. Load only modules that you trust, and do not let the author of a workflow
choose them.

### Built-in step types

The package `IdLE` contains the engine, the built-in step types and the built-in providers. Only its modules can define step
types that start with `IdLE.`. IdLE checks the folder of the module, not only its name.

Other modules use their own prefix and can only add step types. So a module that is loaded by accident cannot replace
`IdLE.Step.DisableIdentity`.

Handlers are names of functions. IdLE rejects a ScriptBlock as a handler or as an event sink.

## Authentication

Credentials do not belong in a workflow or a request. IdLE does not check a request for them, but a template cannot insert
a `PSCredential` or a `SecureString`.

Instead, the host supplies a broker, and the workflow contains only the name
of an auth session. The engine passes the session to the provider. Steps do not see it.

Values that a step gives to later steps must match its schema. IdLE rejects ScriptBlocks, `PSCredential` and
`SecureString` in them.

## Secrets in outputs

IdLE replaces secrets with `[REDACTED]` in the outputs that usually go to a log or a file.

| Output | Redacted |
| --- | --- |
| Events, in the result and for the event sink | Yes |
| Export of a plan | Yes |
| `Providers` in the result | Yes |
| The plan object of `New-IdlePlan` | No |
| `Data` and `State` of the steps in the result, also a generated password | No |
| Text, for example the message of an event or an error | No |

In the redacted outputs, IdLE also replaces ScriptBlocks. It finds secrets by the type (`PSCredential`, `SecureString`) and
by the name of the key, without case:

`password`, `passphrase`, `secret`, `token`, `apiKey`, `clientSecret`, `accessToken`, `refreshToken`, `credential`,
`privateKey`, `AccountPassword`, `AccountPasswordAsPlainText`, `GeneratedAccountPasswordPlainText`,
`GeneratedAccountPasswordProtected`

The name must be exactly the same. IdLE does not find a password with the key `InitialPwd`.
