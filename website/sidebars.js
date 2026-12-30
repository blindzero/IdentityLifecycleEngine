// @ts-check

// This runs in Node.js - Don't use client-side code here (browser APIs, JSX...)

/**
 * Creating a sidebar enables you to:
 - create an ordered group of docs
 - render a sidebar for each doc of that group
 - provide next/previous navigation

 The sidebars can be generated from the filesystem, or explicitly defined here.

 Create as many sidebars as you want.

 @type {import('@docusaurus/plugin-content-docs').SidebarsConfig}
 */
const sidebars = {
  docs: [
    {
      type: 'category',
      label: 'About',
      collapsed: false,
      items: [
        'about/intro',
        'about/concepts',
        'about/security',
      ],
    },
    {
      type: 'category',
      label: 'Use IdLE',
      link: { type: 'doc', id: 'use/intro-use' },
      collapsed: false,
      items: [
        'use/installation',
        'use/quickstart',
        {
          type: 'category',
          label: 'Walkthrough',
          collapsed: true,
          items: [
            'use/walkthrough/01-workflow-definition',
            'use/walkthrough/02-request-creation',
            'use/walkthrough/03-plan-creation',
            'use/walkthrough/04-invoke-results',
            'use/walkthrough/05-active-directory',
            'use/walkthrough/06-entra-id',
          ],
        },
        {
          type: 'category',
          label: 'Workflows',
          collapsed: true,
          items: [
            'use/workflows',
            'use/workflows/conditions',
            'use/workflows/preconditions',
            'use/workflows/templates',
            'use/workflows/context-resolver',
            'use/workflows/retry',
          ],
        },
        'use/providers',
        {
          type: 'category',
          label: 'How-to guides',
          link: { type: 'doc', id: 'use/how-to/overview' },
          collapsed: true,
          items: [
            'use/how-to/skip-step-for-protected-accounts',
            'use/how-to/stop-until-manual-task-is-done',
            'use/how-to/find-the-path-of-a-value',
            'use/how-to/set-an-automatic-reply-from-a-file',
            'use/how-to/use-the-account-of-the-host-process',
            'use/how-to/get-an-access-token-for-entra-id',
            'use/plan-export',
            'use/how-to/run-only-an-approved-plan',
            'use/how-to/read-the-password-of-a-new-account',
          ],
        },
      ],
    },
    // The guides in docs/extend/ follow after 1.0 (#422).
    'extend/extensibility',
    {
      type: 'category',
      label: 'Reference',
      link: { type: 'doc', id: 'reference/intro-reference' },
      collapsed: true,
      items: [
        {
          type: 'category',
          label: 'Cmdlets',
          link: { type: 'doc', id: 'reference/cmdlets' },
          collapsed: true,
          items: [
            'reference/cmdlets/Export-IdlePlan',
            'reference/cmdlets/Invoke-IdlePlan',
            'reference/cmdlets/New-IdleAuthSession',
            'reference/cmdlets/New-IdleRequest',
            'reference/cmdlets/New-IdlePlan',
            'reference/cmdlets/Test-IdleWorkflow',
            'reference/cmdlets/New-IdleADIdentityProvider',
            'reference/cmdlets/New-IdleEntraIDIdentityProvider',
            'reference/cmdlets/New-IdleExchangeOnlineProvider',
            'reference/cmdlets/New-IdleEntraConnectDirectorySyncProvider',
            'reference/cmdlets/New-IdleMockIdentityProvider',
          ],
        },
        {
          type: 'category',
          label: 'Steps',
          link: { type: 'doc', id: 'reference/steps' },
          collapsed: true,
          items: [
            'reference/steps/step-create-identity',
            'reference/steps/step-delete-identity',
            'reference/steps/step-disable-identity',
            'reference/steps/step-revoke-identity-sessions',
            'reference/steps/step-enable-identity',
            'reference/steps/step-emit-event',
            'reference/steps/step-ensure-attributes',
            'reference/steps/step-ensure-entitlement',
            'reference/steps/step-prune-entitlements',
            'reference/steps/step-prune-entitlements-ensure-keep',
            'reference/steps/step-move-identity',
            'reference/steps/step-trigger-directory-sync',
            'reference/steps/step-mailbox-get-info',
            'reference/steps/step-mailbox-ensure-type',
            'reference/steps/step-mailbox-ensure-out-of-office',
            'reference/steps/step-mailbox-ensure-permissions',
          ]
        },
        {
          type: 'category',
          label: 'Providers',
          link: { type: 'doc', id: 'reference/providers' },
          collapsed: true,
          items: [
            'reference/providers/provider-ad',
            'reference/providers/provider-entraID',
            'reference/providers/provider-directorysync-entraconnect',
            'reference/providers/provider-exchangeonline',
            'reference/providers/provider-mock',
          ],
        },
        'reference/capabilities',
        'reference/plan-export-format',
      ],
    },
  ],
};

export default sidebars;
