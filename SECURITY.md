# Security Policy

## Supported versions

Security fixes are applied on the latest `main` branch.

## Reporting a vulnerability

Please **do not** open a public issue for security problems.

Email a private report to the repository owner via GitHub (Security advisory / private vulnerability reporting on the repo), or open a draft GitHub Security Advisory.

Include:

- A short description of the issue
- Steps to reproduce
- Impact (e.g. unexpected calendar data exposure, code execution)
- DayCue version / commit if known

You should receive an acknowledgment when the report is seen. Please allow reasonable time for a fix before public disclosure.

## Scope notes

DayCue is a local macOS app using EventKit and ad-hoc code signing. Calendar TCC grants are tied to the app’s code identity; reinstalls or identifier changes may require re-granting Full Access.
