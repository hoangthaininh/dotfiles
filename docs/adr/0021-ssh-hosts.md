# 0021. SSH hosts: repo templates and machine-local files, both linted and checked

- Status: Accepted (extends 0012); amended by 0023 (stricter template lint, forge aliases refused)
- Date: 2026-12-17

## Context

With the company Mac gone (ADR 0020), `ssh/hosts/` is the extension point for any future machine: a team server, a client organisation's host, another person's computer.
A review of that path found:

1. Only one kind of host: a repo template. A client's or a person's machine may not belong in a repo at all, and hand edits to `~/.ssh/config` escaped every check.
2. For each option ssh takes the first value it finds, and host files are included before `Host *`. One line (`ForwardAgent yes`, `StrictHostKeyChecking no`, `UserKnownHostsFile /dev/null`, `Host *`) silently overrode the safe defaults.
3. The doctor checked hosts for `IdentitiesOnly`/`ForwardAgent` only, not the host key policy or that exactly one existing key is offered.
4. A `40-<name>.conf` stayed forever once its template left the repo.
5. Nothing stopped a template from carrying a real hostname into the repo.

## Decision

- **Two owners, two ranges in `~/.ssh/config.d/`.**
  - `10-`, `20-` and `40-*` belong to the repo. `40-<name>` exists exactly for the enabled templates; any other `40-*` is removed, with a backup.
  - `50-*` to `89-*` belong to the machine: written by hand, never touched by `./install`.
- **Lint at install, before writing:** templates may not use `Host *`/`Match all`, a literal `HostName` (it must be a `{{ VARIABLE }}` from `local.env`), `ForwardAgent`, X11 forwarding, `IdentitiesOnly no`, `StrictHostKeyChecking no` or `UserKnownHostsFile /dev/null`. Template names match `[a-z0-9-]`.
- **The doctor checks every `Host` in `config.d`** other than forges and identities:
  - `IdentitiesOnly yes` and `ForwardAgent no`, as evaluated by `ssh -G`;
  - a host key that is verified: neither `StrictHostKeyChecking no` nor `/dev/null`;
  - exactly one key, which exists.

  Hand-written files fail the same checks as templates; the lint only stops them from being committed.
- Documented practice for machines you do not control:
  - one key per organisation or person, with a passphrase;
  - the host key verified out of band, or an `@cert-authority` line;
  - `ProxyJump`, never agent forwarding;
  - offboarding steps.

## Consequences

- Adding a host is one file, either kind, with no change to code.
- A private host never needs to be committed, and is still verified.
- Settings that would weaken a host cannot be committed. On the machine, `./doctor` reports them.

## Evidence

`tests/ssh-hosts.test.sh`:

- opt-in, drift, rendering from `local.env` with mode 600;
- the doctor fails on a missing key and passes with it;
- a local `50-` file is kept and is not drift; the doctor checks it, and fails it for `ForwardAgent yes` and `StrictHostKeyChecking no`;
- an orphan `40-` file is removed;
- disabling a host removes its file; an unknown name fails;
- seven unsafe templates are refused, including one with a real hostname.
