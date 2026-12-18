# 0023. Review hardening: no forge aliases, no implicit keys, stricter boundaries

- Status: Accepted (amends 0003, 0018, 0021, 0022)
- Date: 2026-12-17

## Context

An independent review of the whole repository found these defects, among others. Each was reproduced before being fixed.

1. **Forge aliases escaped the pinned host keys.** `Host github.com-globex` (HostName github.com, Tag globex) was evaluated after `Match host github.com` in `10-forges.conf`, so `ssh -P globex github.com-globex` used `StrictHostKeyChecking ask` and the ordinary `known_hosts`. HTTPS URLs of the `Globex-Corp` organisation were rewritten to that alias, so the first such clone would have trusted a host key on first use (ADR 0007 violated).
2. **Aliases let the URL choose the key.** A remote `git@github.com-globex:…` in a personal directory pushed with the globex key while committing and signing as personal.
3. **Unrouted hosts offered OpenSSH's default keys.** `IdentitiesOnly` does not stop the implicit `~/.ssh/id_rsa`, `id_ecdsa`, `id_ed25519`… when no `IdentityFile` applies. A stray default-named key would be offered to any host.
4. **gh wrapper.** An empty PATH entry made `./gh` in the current directory the "real" gh, which then received the token. Account-free commands (`gh --version`, `help`) required a login. A symlinked spelling of an identity directory fell back to the active account.
5. **Template lint gaps.** `Host "*"`, `Host *.org`, `Match exec`, `Include` and `StrictHostKeyChecking false` passed.
6. **Systemd state.** A timer changed by `git pull` (a link into the repo) was never reloaded, and `--check` saw nothing. A stopped timer, and a lost `SSH_AUTH_SOCK` in the user manager, were not drift.
7. Smaller boundary issues: `local.env` could set `PATH`, `BASH_ENV`, `GIT_*`…; `$HOME/../x` passed the in-`$HOME` check.

## Decision

- **No `<forge>-<tag>` aliases.** Organisation `insteadOf` rewrites go to `git@<forge>:<org>/`; the key always comes from the directory's tag. The doctor fails on any host in `config.d` that resolves to a forge without the pinned host keys.
- **`IdentityFile none` in `Host *`.** Routed keys are kept (`IdentityFile` accumulates); nothing implicit is ever offered. Tests keep a stray `~/.ssh/id_ed25519` in every fake `$HOME` to prove it.
- **gh wrapper:** only absolute PATH entries are searched; `help`, `version`, `completion`, `config`, `alias` and `--version`/`--help` need no account; directories are compared by logical and physical path. The doctor checks that a shell's `gh` is the wrapper.
- **Template lint:** templates contain literal `Host <name>` blocks only. No wildcard patterns, quoted or not; no `Match` or `Include`. `StrictHostKeyChecking` may not be no, off or false.
- **Systemd:** `./install` reloads, and `--check` reports drift, when systemd says a unit `NeedDaemonReload`. The timer must be enabled *and* active. The user manager must hold the gcr `SSH_AUTH_SOCK`. `NO_SYSTEMD` is honoured from the environment by install and doctor alike.
- **Boundaries:** `local.env` cannot set behaviour-changing variables (`PATH`, `HOME`, `IFS`, `BASH_ENV`, `ENV`, `LD_*`, `GIT_*`, `SSH_AUTH_SOCK`, `DOTFILES_*`, `XDG_*`, …). Paths with `.` or `..` components are refused by `lib/fs.sh` and in registry directories.
- Shell: the history secret filter also covers `name = value`, `--token value`, `user:password@` URLs, `curl -u` and `mysql -pPASS`. An unwritable cache no longer breaks every shell start. The doctor counts real `compinit` calls (xtrace) instead of trusting a flag.
- Healthcheck: notifications fall back to the session bus at `$XDG_RUNTIME_DIR/bus`.
- Tests:
  - the mutation test reports how each mutant was killed (install refusal, or the doctor's first FAIL);
  - the privacy test accepts `git@host` only as an SSH destination, and finds `local.env` in any directory;
  - the docs test handles repeated headings.

## Consequences

- `ssh github.com-globex` no longer exists. Test a route with `ssh -P globex -T git@github.com`.
- A host with no `IdentityFile` gets no key at all. Every host declares its key, as the doctor already required.
- `local.env` holds data only.

## Evidence

Each defect was reproduced before the fix:

- `ssh -G` output for the alias and the default keys;
- a fake `./gh` printing EVIL;
- a symlinked identity directory;
- unsafe templates;
- a timer-only edit with no reload;
- history lines written to the file.

Tests now covering them:

- `tests/gh.test.sh`: PATH, account-free commands, symlinks both ways;
- `tests/ssh-hosts.test.sh`: forge alias refused by the doctor, eight unsafe templates refused;
- `tests/lib.test.sh`: `local.env` names, `..` paths;
- `tests/zsh.test.sh`: 15 history cases;
- `tests/tmux.test.sh`: symlinked project path;
- `tests/healthcheck.test.sh`: online path, where python3 is available.

New mutant: "default keys offered when unrouted". Old versions of the wrapper and of `install` fail the new tests.
