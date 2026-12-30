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

| Case | Rule |
| --- | --- |
| A contract changes | IdLE also supports the old form in all 1.x versions. It has an alias, or IdLE converts it to the new form. IdLE writes a warning if the old form is used. |
| Users must change their own workflows, host scripts, step types or providers | Breaking change, needs a new major version |

## Breaking changes

These changes need a new major version, unless the old form still works.

| Contract | Breaking change |
| --- | --- |
| Command | Remove or rename it |
| Parameter | Remove or rename it, make it mandatory, or change its type in an incompatible way |
| Workflow, request, plan | Remove or rename a field |
| Handler of a step type | Change the parameters that it gets, or the result that it may return |
| Metadata of a step type | Remove or rename a key, or reject metadata that was valid before |
| Provider | Remove, rename or add a required method, or change its parameters or its result |
| Broker, event sink | Rename the method that the engine calls, add another required method, or change the parameters or the result |
| Event type of IdLE | Remove or rename it, or remove a documented data field |
| Capability | Remove or rename it |

## Other changes

These changes are allowed in minor and patch versions.

| Contract | Change |
| --- | --- |
| Command | New command, new optional parameter, new property in a result |
| Provider, metadata | New optional method, new optional key |
| Event type, capability | New one |
| Error message | Other text |
| Internal code | Every change |

## Deprecation

| Topic | Rule |
| --- | --- |
| Which items | Commands, parameters, fields, metadata keys, provider methods, event types and capabilities |
| Warning | `DEPRECATED: <item> is deprecated in <version> and will be removed in <major version>. Use <replacement> instead.` The item writes it with `Write-Warning` on every use. |
| Duration | The item works in all later 1.x versions |
| Removal | In the next major version at the earliest, and only if the item was deprecated for at least one minor version before |
| Renamed capabilities | They are in the list `Deprecated` in `src/IdLE.Core/Data/ReservedNamespaces.psd1`. IdLE writes the warning itself. |

## Example

`-OldName` is deprecated in 1.2. It works in 1.3, 1.8 and all other 1.x versions with this warning. It is removed in 2.0.

```powershell
Write-Warning "DEPRECATED: Parameter 'OldName' is deprecated in v1.2 and will be removed in v2.0. Use 'NewName' instead."
```
