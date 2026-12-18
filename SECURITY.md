# Security policy

This repository configures SSH keys, commit signing, Git identities and secrets on a workstation, so a defect here can expose keys or let a commit carry the wrong identity.
What it protects and how each protection is tested: [docs/threat-model.md](docs/threat-model.md).

## Supported versions

| Version | Supported |
|---|---|
| Latest release, and `main` | Yes |
| Older releases | No — upgrade (see [CHANGELOG.md](CHANGELOG.md), *Upgrading*) |

## Reporting a vulnerability

Report privately through GitHub: **Security → Report a vulnerability** on the repository page (private vulnerability reporting).
Do not open a public issue or pull request for a security problem, and do not include real keys, tokens or personal data in a report.

Please include what you observed, how to reproduce it (an isolated `$HOME` is enough: the tests show how), and what you think the impact is.
You will get an answer within seven days; a confirmed problem is fixed with a test that fails without the fix, and credited in the changelog unless you prefer otherwise.

## In scope

- Anything that lets a key be offered to the wrong host, a commit be made or signed with the wrong identity, or a host key be trusted on first use.
- Writes outside `$HOME`, through a symlink, or without a backup; a way to make `install`, `doctor` or `restore` run input as code.
- A profile layer, `local.env` value or repository content that weakens the safe defaults or injects configuration.
- Secrets written in plaintext, logged, or committed.

## Out of scope

- The security of GitHub, GitLab, the operating system or its packages.
- An attacker who already controls the user's account or an unlocked session (see *Residual risks* in the threat model).
