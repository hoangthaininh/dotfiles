# 0002. Split into `ssh`, `git` and `identity`; declare identities in a registry

- Status: Accepted
- Date: 2026-12-17

## Context

The core invariant — *the key that pushes is the key that signs is the key on record for that email* — spans SSH and Git. Splitting by tool (`ssh/`, `git/`) would scatter it across two modules. Hand-writing each identity in four places (SSH block, Git identity file, `includeIf`, `allowed_signers`) invites drift.

## Decision

- `ssh`: tool-level SSH defaults, pinned host keys, host entries, agent. Works alone.
- `git`: tool-level Git defaults, signing, no global identity. Works alone and fails closed without `identity`.
- `identity`: one file per identity in `identity/registry/` (git-config syntax, read with `git config -f`, never executed) generates all four artifacts. It also owns `git-ssh-doctor`, which checks the cross-cutting invariant.

The registry is validated before anything is written: unique tags, at most one untagged (default) identity, no OpenSSH default key names, absolute or `~/` directories.

## Consequences

- Adding an identity = one registry file + one email in `local.env`.
- Removing a registry file removes its generated files on the next `./install` (offboarding).
- `ssh` and `git` stay reusable for future modules; only `identity` knows about clients.

## Evidence

`tests/idempotency.test.sh` (offboarding removes stale files), `tests/e2e.test.sh` (all artifacts consistent, signed commits verify).
