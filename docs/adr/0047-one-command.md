# 0047. One command: `dotfiles`

- Status: Accepted (amends 0036)
- Date: 2026-12-20

## Context

ADR 0036 made `dotfiles` the engine's command, but two older commands were still installed beside it in `~/.local/bin`:

- `git-ssh-doctor`, the identity module's checks. `dotfiles doctor identity` (`./doctor identity`) already runs exactly those checks, takes the same `--online` and `--sign`, and checks drift first.
- `age-env`, the secrets module's tool: `init`, `edit`, `recipients`.

Three commands for one engine, with names that say nothing about each other, leave a person guessing which one to type. `--help` and Tab completion showed different worlds.

## Decision

- **`dotfiles` is the only command for the engine.** Everything the engine does is one of its subcommands:
  - `dotfiles doctor identity [--online] [--sign]` replaces `git-ssh-doctor`;
  - `dotfiles secrets init|edit|recipients` replaces `age-env`.
- The two scripts become module internals: `identity/doctor` (run by the identity module's doctor) and `secrets/age-env` (run by `dotfiles secrets`). `bin/` holds commands only: `dotfiles`, `gh-identity` (on `PATH` as `gh`, which must keep that name) and `dotfiles-healthcheck` (run by the timer, not typed).
- **Existing machines are migrated:** `./install` removes the old links with `retire_link` (`lib/fs.sh`), only while a link still points to the engine's old script. A file or link of the user's own with the same name is left alone.
- The doctor's probe repositories are named `.dotfiles-doctor.XXXXXX`.
- Not in scope: `tmux-project` (`tp`) is a tool used all day inside tmux, not an engine command, and keeps its name.

## Consequences

- One name to remember, one `--help`, one Tab completion.
- **Breaking:** scripts, aliases or habits that call `git-ssh-doctor` or `age-env` must use the new names. The engine is before 1.0.0, so the next release is 0.3.0. No deprecation period: a period would keep the inconsistency this ADR removes, and the replacement is a rename with the same options.
- `bootstrap` still recognises an old engine by its `git-ssh-doctor` link, so a machine set up by an older engine is still refused a second engine.

## Evidence

- `tests/one-command.test.sh` (needs neither age nor direnv):
  - an old `git-ssh-doctor` link is drift until the next install, which removes it; a user's own `age-env` stays; no drift afterwards. It fails without `retire_link`.
  - `dotfiles doctor` passes on the doctor's failure, and leaves no scratch directory.
- `tests/secrets.test.sh`: `dotfiles secrets` round-trips an encrypted file without leaving plaintext, and `age-env` is no longer installed.
- `tests/zsh.test.sh` checks the completions that remain.
- The engine's commands run from `dotfiles` get the caller's `TMPDIR`. A signal that ends `dotfiles` (whose exit removes its own scratch directory) cannot take a running command's temporary files with it.
