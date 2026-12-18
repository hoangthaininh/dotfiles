# 0011. Layered tests, including mutation tests and a real-HOME e2e run

- Status: Accepted
- Date: 2026-12-17

## Context

A configuration repo fails silently: a wrong key is offered, a commit uses the wrong email, a file is refused for its permissions. Each test technique has a blind spot: an isolated `$HOME` with `ssh -F` skips OpenSSH's permission check; a passing doctor proves nothing if the doctor itself cannot fail.

## Decision

`make check` = lint + `tests/run`:

| Layer | Catches |
|---|---|
| `lint` (shellcheck, shfmt) | shell bugs, style drift |
| `lib.test.sh` | primitive behaviour: idempotency, backups, symlink replacement, fail-closed templates, `local.env` not executed |
| `e2e.test.sh` | install into a fresh `$HOME`, then `./doctor --sign` (drift, invariants, signed commits) |
| `multi-account.test.sh` | several forges (one self-hosted), several directories, nested identities, default nested in a tagged catch-all, extras, registry refusals |
| `idempotency.test.sh` | second install is a no-op; hand edits are detected and restored; offboarding |
| `mutation.test.sh` | each doctor check can fail: one known-bad change per invariant must be caught (run on the multi-account fixture) |
| `privacy.test.sh` | personal data or keys in tracked files (also the pre-commit hook) |

CI additionally runs `e2e` as a real user with a real `$HOME`, umask 002 and a group-writable checkout.

## Consequences

- Every new invariant needs a mutant (definition of done).
- The agent and `--online` checks cannot run in CI; they are verified by `./doctor` on the real machine.

## Evidence

Mutation testing found two real blind spots during development: `ssh -G` printing nothing on error was read as "clean channel"; a credential-helper reset was only checked by its effect, which passes on a machine without a global helper. Both checks were fixed.
