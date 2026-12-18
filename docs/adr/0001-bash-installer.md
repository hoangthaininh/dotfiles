# 0001. Use a small bash installer instead of stow or chezmoi

- Status: Accepted
- Date: 2026-12-17

## Context

The repo must deploy static files, files that need machine-local data (emails, hostnames), and files that must be regular files with mode 600 (see 0006). It must support `--dry-run`, drift detection and backups, and it must be testable in an isolated `$HOME`.

- **GNU stow** only symlinks: no templating, and symlinking `~/.ssh/config` breaks under umask 002.
- **chezmoi** templates and copies well, but adds a dependency with its own model (`chezmoi edit`, its source-state naming) and its own test story.

## Decision

A bash installer: `install`, `doctor`, and four small libraries (`lib/log.sh`, `lib/fs.sh`, `lib/env.sh`, `lib/render.sh`). All filesystem changes go through `lib/fs.sh`, which records each change, honours `--dry-run`/`--check`, backs up replaced files and refuses paths outside `$HOME`.

## Consequences

- No runtime dependency beyond bash, coreutils, git and openssh-client.
- Every behaviour is visible in about 300 lines and covered by `tests/`.
- We maintain the installer ourselves; scope stays deliberately small (no secrets management, no multi-OS support — see 0010).

## Evidence

`tests/lib.test.sh` (primitives), `tests/idempotency.test.sh` (second run changes nothing, drift is detected, backups are made).
