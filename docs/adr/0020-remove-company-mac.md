# 0020. Remove the company Mac host; require OpenSSH 9.4 instead of 10.0

- Status: Accepted (amends 0009, 0012; the Mac parts of 0017's context no longer apply)
- Date: 2026-12-17

## Context

The `mac-globex` host (SSH over Tailscale to the company Mac, attaching to tmux) was opt-in and disabled on the only machine: no Tailscale, no Mac key, no `SSH_HOSTS`. It was the only user of `Match sessiontype` (OpenSSH ≥ 10.0), carried a key policy entry, doctor checks, an online check, a mutant and a documentation section, and it was the reason for a planned Tailscale module.

## Decision

- Remove the host template, its key from `ssh/keys.conf`, its variables, doctor checks, mutant and documentation. Git history keeps them.
- Keep the opt-in mechanism (ADR 0012): `ssh/hosts/` ships no host, documents how to add one, and is tested with a fixture host. ADR 0021 hardens it for future hosts.
- `ssh` requires only `Tag` / `Match tagged`, from OpenSSH 9.4. Ubuntu 24.04 (OpenSSH 9.6) is then expected to work, untested.
- Drop the planned Tailscale module.

## Consequences

- Less code and documentation for a feature nobody uses; a supported-platform floor that is lower.
- Restoring the Mac means reverting this change and the template's `Match sessiontype` again needs OpenSSH 10.0.

## Evidence

`tests/ssh-hosts.test.sh`, with a fixture host:

- a disabled host needs no variables and renders nothing;
- enabling it is drift, and install renders it from `local.env` with mode 600;
- the doctor checks it;
- disabling it removes the file;
- an unknown name fails.
