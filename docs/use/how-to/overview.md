---
title: How-to guides
sidebar_label: How-to guides
doc_type: navigation
---

Each guide solves one task. You need the basics from the [walkthrough](../walkthrough/01-workflow-definition.md).

## Control a workflow

- [Skip a step for protected accounts](./skip-step-for-protected-accounts.md): a leaver workflow does not disable accounts that
  are members of a protected group.
- [Stop a run until a manual task is done](./stop-until-manual-task-is-done.md): the run stops with an event that names the
  task. It continues with a new plan when somebody has confirmed the task.
- [Find the path of a context resolver value](./find-the-path-of-a-value.md): a context resolver reads data of an account. You
  find out how to refer to a value in a condition or a template.
- [Set an automatic reply from an HTML file](./set-an-automatic-reply-from-a-file.md): the text for Exchange Online is in a
  file and not in the workflow.

## Sign in to target systems

- [Use the account of the host process](./use-the-account-of-the-host-process.md): IdLE works with the account that runs your
  script. You do not need a stored password.
- [Get an access token for Entra ID](./get-an-access-token-for-entra-id.md): with your own account for tests, or with an app
  registration for scheduled runs.

## Review plans and use results

- [Export a plan for review](../plan-export.md): a JSON file shows what a run would do.
- [Run only an approved plan](./run-only-an-approved-plan.md): the run stops if its plan differs from the plan that somebody has
  approved.
- [Read the password of a new account](./read-the-password-of-a-new-account.md): the provider generated the password. You read
  it from the result and hand it over.
