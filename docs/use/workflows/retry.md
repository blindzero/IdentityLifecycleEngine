---
title: Retry
sidebar_label: Retry
doc_type: reference
---

## Summary

If a step fails with a transient error, IdLE runs the step again. A transient error is an error that can disappear
without a change, for example throttling. After all other errors, the step fails immediately.

IdLE does not repeat the calls of [context resolvers](./context-resolver.md) during planning.

## Transient errors

| Provider | Transient errors |
| --- | --- |
| Active Directory | No domain controller can be reached, timeout |
| Entra ID | HTTP status 408, 429 and 5xx, failed connections, timeout |
| Exchange Online | Throttling, server errors, "service unavailable", "bad gateway" |
| Entra Connect, Mock | None |
| Other providers | Errors that the provider marks: `$exception.Data['Idle.IsTransient'] = $true` |

## Retry profile

The host defines the retry profiles in `-ExecutionOptions` of [Invoke-IdlePlan](../../reference/cmdlets/Invoke-IdlePlan.md).
A profile is a hashtable with these keys. Without a profile, IdLE uses the defaults.

| Key | Type | Default | Allowed | Description |
| --- | --- | --- | --- | --- |
| `MaxAttempts` | Int | 3 | 0 to 10 | Number of attempts, including the first. 0 and 1 mean: no retry. |
| `InitialDelayMilliseconds` | Int | 250 | 0 to 60000 | Delay before the second attempt |
| `BackoffFactor` | Number | 2.0 | 1.0 or more | Multiplies the delay after each attempt |
| `MaxDelayMilliseconds` | Int | 5000 | 0 to 300000 | Longest delay before the jitter is applied. Not less than `InitialDelayMilliseconds`. |
| `JitterRatio` | Number | 0.2 | 0.0 to 1.0 | Makes each delay longer or shorter by up to this ratio, so that parallel runs do not repeat at the same time |

A profile with `InitialDelayMilliseconds` of more than 5000 also needs `MaxDelayMilliseconds`.

## Selection of the profile

| `RetryProfile` of the step | `-ExecutionOptions` | Used |
| --- | --- | --- |
| Set | Contains the profile | This profile |
| Set | Does not contain the profile | The step fails |
| Not set | `DefaultRetryProfile` is set | The default profile |
| Set or not set | Not used | The defaults of IdLE. `RetryProfile` has no effect. |

The same rules apply to `OnFailureSteps`.

## Result

- `Attempts` is the number of attempts, also for a failed step. It is 0 if the step did not run, for example because of a
  condition, a precondition or an error before the first attempt.
- Before each retry, IdLE writes the event `IdLE.Step.Retrying` with `attempt`, `maxAttempts`, `delayMs`, `errorType` and
  `message`.

## Example

The step in the workflow names the profile:

```powershell
@{
  Name         = 'Set department'
  Type         = 'IdLE.Step.EnsureAttributes'
  RetryProfile = 'Patient'
  With         = @{
    IdentityKey = '{{Request.IdentityKeys.UserPrincipalName}}'
    Attributes  = @{ Department = '{{Request.Intent.Department}}' }
  }
}
```

The host defines the profile:

```powershell
$executionOptions = @{
  RetryProfiles       = @{
    Standard = @{ MaxAttempts = 3 }
    Patient  = @{ MaxAttempts = 6; InitialDelayMilliseconds = 1000; MaxDelayMilliseconds = 30000 }
  }
  DefaultRetryProfile = 'Standard'
}
$result = Invoke-IdlePlan -Plan $plan -ExecutionOptions $executionOptions
$result.Steps | Select-Object Name, Status, Attempts
```
