# Live test results: v1.0.0-rc.N

- **Date:**
- **Tested by:**
- **Release:** (link to the pre-release)
- **Installed from:** release ZIP
- **PowerShell / OS:**

| Module | Version |
| --- | --- |
| IdLE | |
| ActiveDirectory | |
| Microsoft.Graph.* | |
| ExchangeOnlineManagement | |
| ADSync (Entra Connect server) | |

Result values: `passed`, `failed` (link the issue) or `not tested` (add a reason).

## Active Directory

| Workflow | Run 1 | Run 2: no changes | Checked in the target system |
| --- | --- | --- | --- |
| `ad-1-joiner`: create, attributes, add groups | | | |
| `ad-2-mover`: change and clear attributes (check that `c` is empty, #391), remove group | | | |
| `ad-3-leaver`: disable, prune groups, move | | | |
| `ad-failure`: error event and OnFailureSteps | | n/a | n/a |

## Entra ID

| Workflow | Run 1 | Run 2: no changes | Checked in the target system |
| --- | --- | --- | --- |
| `entraid-1-joiner`: create, attributes, add groups and Administrative Unit | | | |
| `entraid-2-mover`: change and clear attributes, remove group and Administrative Unit | | | |
| `entraid-3-leaver`: disable, revoke sessions, prune | | | |
| `entraid-failure`: error event and OnFailureSteps | | n/a | n/a |

## Exchange Online

| Workflow | Run 1 | Run 2: no changes | Checked in the target system |
| --- | --- | --- | --- |
| `exchangeonline-1-apply`: info, type, Out of Office, permissions | | | |
| `exchangeonline-2-revert`: all settings back | | | |
| `exchangeonline-failure`: error event and OnFailureSteps | | n/a | n/a |

## Entra Connect

| Workflow | Run 1 | Run 2 | Checked in the target system |
| --- | --- | --- | --- |
| `directorysync-1-delta`: delta sync completed | | | |
| `directorysync-failure`: error event and OnFailureSteps | | n/a | n/a |

## Cross-checks

| Check | Result | Notes |
| --- | --- | --- |
| Plan exports, events and results contain no secrets | | |
| Microsoft Graph and Exchange Online in one session (#230), Graph imported first | | |
| Microsoft Graph and Exchange Online in one session (#230), Exchange Online imported first | | |

## Summary

- **Bugs found:** (issue links, mark blocking bugs)
- **Providers that need the note "not validated live":**
- **Decision:** ready for `v1.0.0` / needs `rc.N+1`
