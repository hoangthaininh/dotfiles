# 0013. Multi-account semantics: most specific directory wins; forges come from the registry

- Status: Accepted (extends 0002, 0003, 0007); amended by 0048 (every identity sets its own tag; several identities without a tag allowed)
- Date: 2026-12-17

## Context

A review with a multi-account fixture (several forges, one self-hosted; nested directories; a catch-all) found:

1. **Nested directories were resolved by registry file-name order.** A catch-all `~/Workspace` identity named `zz-…` silently took over every other identity: git applies later includes over earlier ones, and includes were emitted in glob order.
2. **The doctor could not see it**: it only checked that email and key were consistent *with each other*, not that a directory resolved to *its* identity.
3. **A default identity nested in a tagged one inherited the parent's `core.sshCommand`** (the default never set it), and so the parent's key.
4. **Pinned forges were hard-coded** (`github.com,gitlab.com`); a self-hosted forge silently fell back to trust-on-first-use.
5. **The doctor hard-coded GitHub/GitLab** for tagged identities (false failures for an identity on GitLab).
6. One `dir` per identity; no place for per-account git settings; `refresh-hostkeys` would erase hand-pinned hosts.

## Decision

- `includeIf` entries are ordered by directory depth (shallow first), so the **most specific directory wins**. The same directory in two identities is refused.
- `dir` and `forge` are repeatable.
- The default identity sets `core.sshCommand = ssh` explicitly.
- `~/.ssh/config.d/10-forges.conf` is generated from every `forge` in the registry: pinned host keys only, `StrictHostKeyChecking yes`. An identity whose forge has no pinned key is refused at install. `refresh-hostkeys` keeps hosts other than GitHub/GitLab.
- Sections other than `[identity]` in a registry file are copied into that identity's git config; keys that carry the invariant (`user.*`, `core.sshCommand`, `credential.*`, `url.*`, `gpg.*`, `include*`) are rejected.
- The doctor derives forges from the registry and asserts, per directory, that a fresh repository resolves to that directory's identity (email and `core.sshCommand`).
- Rejected: routing by remote URL (`includeIf "hasconfig:remote.*.url:…"`). It is case-sensitive, does not apply before a remote exists, and overlaps with directory routing without a clear precedence.

## Consequences

- Catch-all and nested layouts are safe and predictable; adding an account on a new forge is one registry file plus one pinned host key.
- Tools with their own accounts (`gh`, editor extensions) remain outside this model — documented as a known limitation.

## Evidence

`tests/multi-account.test.sh` (nested beats parent; default nested in a tagged catch-all keeps `ssh`; second directory and extras applied; self-hosted forge routed and pinned-only; five refusals). New mutants killed: "includeIf in file-name order", "default identity inherits a tag", "no HTTPS push rewrite". While writing this, mutation testing also caught a regression in the doctor itself (the "new alias" check ran against an unrelated forge and could never fail) — fixed by running off-route checks on every forge.
