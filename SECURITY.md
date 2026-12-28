# Security Policy

This document describes how to report security vulnerabilities for **IdentityLifecycleEngine (IdLE)** and what
maintainers/consumers can expect in terms of response and disclosure.

For the security model of IdLE (trust boundaries, untrusted inputs, redaction), see
[Security and Trust Boundaries](docs/about/security.md).

## Supported Versions

| Version | Security fixes |
| --- | --- |
| Latest 1.x release | Yes |
| Older 1.x releases | No, update to the latest 1.x release |
| 0.9.x and older | No |

Security fixes are developed on `main` and released as soon as practical.

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security-sensitive reports.

Preferred channel:

1. Use **GitHub Security Advisories** to privately report a vulnerability:
   - Repository → **Security** → **Advisories** → **New draft security advisory**

What to include:

- A clear description of the issue and potential impact
- Reproduction steps or a minimal proof-of-concept (if available)
- Affected version(s), configuration, and environment details
- Any suggested fix or mitigation (optional)

If you are unsure whether something is security-relevant, report it anyway via Security Advisories.

## Coordinated Disclosure

Maintainers will:

- Acknowledge receipt as soon as reasonably possible
- Work with the reporter to reproduce and validate the issue
- Prepare a fix and a release plan
- Publish an advisory and release notes once a fix is available

We aim to coordinate disclosure to reduce risk for users while ensuring proper credit for reporters.

## Maintainer Notes

Maintainers should keep the security features of the repository enabled (private vulnerability reporting, Dependabot
alerts and updates, code scanning) and monitor their findings.
