# IdentityLifecycleEngine (IdLE)

![IdLE Logo](/docs/assets/logos/idle_logo_flat_white_text_small.png)

[![CI](https://github.com/blindzero/IdentityLifecycleEngine/actions/workflows/ci.yml/badge.svg)](https://github.com/blindzero/IdentityLifecycleEngine/actions/workflows/ci.yml)
[![Latest](https://img.shields.io/github/v/release/blindzero/IdentityLifecycleEngine?sort=semver)](https://github.com/blindzero/IdentityLifecycleEngine/releases?q=prerelease%3Afalse)
[![All Releases](https://img.shields.io/github/v/release/blindzero/IdentityLifecycleEngine?include_prereleases&sort=semver)](https://github.com/blindzero/IdentityLifecycleEngine/releases)

[![PowerShell](https://img.shields.io/badge/PowerShell-7%2B-blue)](docs/use/installation.md)
[![Pester](https://img.shields.io/badge/Tests-Pester%205-blueviolet)](docs/develop/testing.md)
[![License](https://img.shields.io/badge/License-See%20LICENSE-lightgrey)](LICENSE.md)

IdLE runs workflows for joiners, movers and leavers with PowerShell 7. A workflow is a data file that says what should
happen. Providers make the changes in Active Directory, Entra ID, Exchange Online and other systems.

- **Plan, then execute:** you see all changes before IdLE makes them.
- **No code in workflows:** a workflow is easy to review.
- **Testable:** the same workflow runs with a mock provider.
- **Documented:** IdLE writes an event for every step.

Why IdLE exists, and what it is not: [About IdLE](docs/about/intro.md)

## Start

```powershell
Install-Module -Name IdLE -Scope CurrentUser
```

Then follow the [quick start](docs/use/quickstart.md). It needs no other systems and changes nothing.

To see the demo workflows, clone this repository and run:

```powershell
pwsh -File ./examples/Invoke-IdleDemo.ps1 -All
```

## Documentation

- Website: [idle-engine.io](https://idle-engine.io)
- On GitHub: [docs](docs/index.md)
- [Examples](examples/README.md): demo workflows, and templates for real systems

## Contribute

Pull requests are welcome, see [CONTRIBUTING.md](CONTRIBUTING.md). The plans are in the
[issues](https://github.com/blindzero/IdentityLifecycleEngine/issues) and
[milestones](https://github.com/blindzero/IdentityLifecycleEngine/milestones). To report a vulnerability, see
[SECURITY.md](SECURITY.md).

License: [LICENSE.md](LICENSE.md)
