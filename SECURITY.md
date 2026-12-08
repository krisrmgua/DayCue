# Security Policy

## Supported versions

Security fixes are applied on the latest `main` branch.

## Automated scanning

Public GitHub security features are enabled on this repo:

- **CodeQL** (`.github/workflows/codeql.yml`) — Swift analysis on push/PR to `main`, plus a weekly schedule
- **Secret scanning** + push protection
- **Dependabot** security updates and weekly Actions version bumps (`.github/dependabot.yml`)

Findings show up under the repo **Security** tab.

## Reporting a vulnerability

Please **do not** open a public issue for security problems.

Use GitHub private vulnerability reporting (Security → Advisories / Report a vulnerability), or open a draft GitHub Security Advisory.

Include:

- A short description of the issue
- Steps to reproduce
- Impact (e.g. unexpected calendar data exposure, code execution)
- DayCue version / commit if known

You should receive an acknowledgment when the report is seen. Please allow reasonable time for a fix before public disclosure.

## Scope notes

DayCue is a local macOS app using EventKit and ad-hoc code signing. Calendar TCC grants are tied to the app’s code identity; reinstalls or identifier changes may require re-granting Full Access.
