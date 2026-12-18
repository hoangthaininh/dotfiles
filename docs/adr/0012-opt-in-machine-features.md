# 0012. Machine-specific features are opt-in via `local.env`

- Status: Accepted; amended by 0020 (the Mac host was removed; the mechanism stays, see 0021)
- Date: 2026-12-17

## Context

Not every machine needs every feature. The company Mac entry, for example, is only useful on a machine that reaches the Mac; elsewhere it forces a hostname, a login and a passphrase-protected key that serve no purpose. The repo describes *what can be configured*; which of it is *active* is a property of the machine. Future modules (zsh plugins, tmux integrations) will face the same choice.

Separately, `local.env` is often created by copying `local.env.example`. An unedited placeholder (`you@company.example`) would silently become a signing email or a hostname.

## Decision

- Optional items are enabled by a list in `local.env`. For SSH host entries: `SSH_HOSTS="mac-globex …"`, naming templates in `ssh/hosts/`. Default: empty, nothing enabled.
- An unknown name stops the install (a typo must not silently disable a feature).
- Disabled items are not rendered and their variables are not required; a file generated while the item was enabled is removed (with a backup) on the next `./install`.
- Enabling or disabling an item without re-installing shows up as drift.
- Doctors check an optional feature only while it is enabled.
- `require_var` rejects a value equal to its placeholder in `local.env.example`.

## Consequences

- A minimal machine needs only the identity emails.
- New modules follow the same pattern (`docs/modules.md`, rule 4).

## Evidence

Originally `tests/idempotency.test.sh` with the Mac host; since ADR 0020 the same evidence comes from `tests/ssh-hosts.test.sh` with a fixture host: with no host enabled, install needs none of its variables and renders nothing; enabling it is reported as drift; disabling removes its file; an unknown host name fails. `tests/lib.test.sh`: a placeholder value is rejected, a real one accepted.
