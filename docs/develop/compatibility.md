---
title: Versions and compatibility
doc_type: reference
---

## Summary

IdLE uses [Semantic Versioning](https://semver.org/). All modules in `src/` have the same version and are released together
in the package `IdLE`. From 1.0 on, documented contracts work in all 1.x versions.

## Version numbers

| Part | Changed for |
| --- | --- |
| Major | [Breaking changes](#breaking-changes) |
| Minor | New functions |
| Patch | Bug fixes |

| Tag | Meaning | Published in |
| --- | --- | --- |
| `v1.2.0` | Stable release | GitHub, PowerShell Gallery |
| `v1.2.0-rc.1`, `v1.2.0-preview.1` | Pre-release. `ModuleVersion` is `1.2.0`, without the label. | GitHub |

## Compatibility rule

- If a contract changes, IdLE also supports the old form, for example with an alias. It writes a warning that starts with
  `DEPRECATED` if the old form is used.
- If users must change their own files or code, the change is breaking and needs a new major version. This applies to
  workflows, host scripts, step types and providers.

## Breaking changes

These changes need a new major version, unless the old form still works.

**Commands and data formats**

- Remove or rename a command or a parameter
- Make an optional parameter mandatory, or change its type in an incompatible way
- Remove or rename a field of a workflow, a request or a plan

**Step types, providers and event sinks**

- Change the parameters that a handler gets, or the result that it may return
- Remove or rename a key of the metadata, or reject metadata that was valid before
- Remove, rename or add a required method of a provider, or change its parameters or its result
- Remove or rename an event type of IdLE, or remove a documented data field
- Remove or rename a capability

## Other changes

These changes are allowed in minor and patch versions:

- New commands, and new optional parameters
- New capabilities, event types, optional metadata keys and optional provider methods
- New properties in results
- Other text of error messages
- Internal changes

## Deprecation

Every deprecated item writes a warning when it is used: commands, parameters, fields, metadata keys, provider methods,
event types and capabilities.

```powershell
Write-Warning "DEPRECATED: Parameter 'OldName' is deprecated in v1.2 and will be removed in v2.0. Use 'NewName' instead."
```

- A deprecated item works in all later 1.x versions. It can be removed in the next major version, if it was deprecated for
  at least one minor version before.
- Renamed capabilities are in the list `Deprecated` in `src/IdLE.Core/Data/ReservedNamespaces.psd1`. IdLE then writes the
  warning itself.

## Example

`-OldName` is deprecated in 1.2. It works in 1.3, 1.8 and all other 1.x versions with a warning. It is removed in 2.0.
