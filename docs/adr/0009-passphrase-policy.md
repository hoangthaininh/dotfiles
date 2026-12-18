# 0009. Passphrase policy P1

- Status: Accepted; amended by 0020 (the company Mac key was removed) and 0025 (the personal key requires a passphrase too)
- Date: 2026-12-17

## Context

Full-disk encryption and screen lock protect a lost machine. They do not protect against the most common current threat: code running as the user (package install scripts, editor extensions, AI agents, `curl | sh`). An unencrypted key file is copied with one `cat`; a key held only in an agent can be used while the session is open but not taken away.

The client key both pushes to client repositories and signs commits; with it, an attacker can produce *Verified* commits in your name. "Revocation takes 30 seconds" measures revocation, not detection.

## Decision

| Key | Passphrase |
|---|---|
| `id_ed25519_globex` (client identity) | required |
| `id_ed25519_macos-work` (company Mac login) | required |
| `id_ed25519_personal` | optional |

Declared in the registry (`passphrase = required`) and `ssh/keys.conf`; enforced by `git-ssh-doctor`. Keys are created with `-a 100`. Day-to-day cost is handled by gcr (keyring auto-unlock, or `ssh-add -t 10h`).

## Consequences

- One passphrase prompt per login at most.
- Hardware-backed keys (`ed25519-sk`) remain an upgrade path for client and login keys.

## Evidence

`tests/e2e.test.sh` runs with this policy (encrypted keys unlocked through an agent) and signs commits successfully.
