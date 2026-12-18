# 0006. Render `~/.ssh` files as regular files; never symlink them

- Status: Accepted
- Date: 2026-12-17

## Context

Ubuntu users have umask 002, so a checkout is group-writable (`664`). OpenSSH follows a symlinked `~/.ssh/config`, sees a group-writable target and refuses it ("Bad owner or permissions"). Git does not track `600`, so `chmod` in the repo would be undone by the next checkout.

OpenSSH also expands `~` from the passwd entry, not `$HOME`, so `~` paths in a config break any isolated test run.

## Decision

- `~/.ssh/config` and `~/.ssh/config.d/*.conf` are rendered copies, mode 600, replacing any symlink.
- Paths inside them are absolute (`{{HOME}}/.ssh/...`).
- The doctor requires `~/.ssh/config` to be a regular file with mode 600.

## Consequences

- Editing `~/.ssh/config` directly is drift: `./doctor` reports it, `./install` restores the repo version (with a backup).
- Local tests use `ssh -F`, which skips OpenSSH's permission check; CI therefore also runs e2e as a real user with umask 002 and a group-writable checkout (0011).

## Evidence

Killed mutant "ssh config mode 664". `tests/lib.test.sh`: `put_file` replaces a symlink with a regular file of the requested mode.
