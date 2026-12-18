# 0024. Second review: confined backups, escaped generated config, stricter inputs

- Status: Accepted (amends 0005, 0023)
- Date: 2026-12-17

## Context

A second review of the repository found these defects. Each was reproduced before being fixed, and each fix has a test that fails without it.

1. **A backup was written outside `$HOME` — into the repo.** Backup directories were named by the second, so two runs in the same second shared one. The first run had backed up `~/.config/zsh`, a symlink to a directory; the second run's `cp -P` treated that symlink copy as a target directory and wrote *into the directory it pointed to*, which was the repo's `zsh/config/`. The resulting link (`zsh/config/zsh -> /tmp/dotfiles-test.*`) was committed twice. `mv -f` in `put_file` had the same flaw for a destination that is a symlink to a directory.
2. **The unit tests of `lib/` could not fail.** `tests/lib.test.sh` sourced every `lib/*.sh`, including `lib/check.sh`, whose `fail` counts a doctor failure instead of exiting: every assertion in the file was a no-op.
3. **Generated git config spliced values raw.** `printf 'name = %s'` turned the registry name `Team #1 dev` into `Team` (`#` starts a comment) and a `"` into `fatal: bad config line` for every git command in that identity's directories. An e-mail with a newline — possible from the environment, which wins over `local.env` — injected arbitrary lines, such as a `[core] sshCommand`, past the registry's reserved keys.

4. **`local.env` silently ignored typos** (`EMAIL_PERSONL=` loaded as a variable nothing reads) and was trusted at any mode, although its values become signing e-mails and ssh hostnames.
5. **`require_var` glued a prompted value onto a last line without a newline** (`SSH_HOSTS=EMAIL_X=…`), and **`./install ssh typo` applied `ssh` before dying on the typo.**
6. **Backups grew forever and could only be restored by hand; nothing stopped two `./install` runs (or an install and the monthly doctor) from interleaving.**

## Decision

- **Backups are confined.** One directory per run (`<time>-<pid>`); the first backup of a path in a run wins (it is the pre-run state); no parent below the backup directory may be a symlink; `cp`, `mv` and `ln` run with `-T`, so a destination is never treated as a directory.
- **`link` replaces atomically** (new link, then `mv -T`): git and zsh never see a moment without `~/.config/git/config`, during which the fail-closed identity and commit signing would be off.
- **Git writes every generated git value** (`git config -f`), so it quotes and escapes it. Values that reach any generated file (`require_var`, `render`) must not contain control characters; `EMAIL_*` must look like an address; registry directories must not contain quotes, backslashes or control characters (they are spliced into `includeIf` and `identities.tsv`).
- **`local.env` is an allowlist on top of the denylist of ADR 0023:** only names in `local.env.example`, `EMAIL_<ID>` per identity and the `{{ VARS }}` of host templates are loaded. Others are skipped and listed once per run as a warning — not an error, so that an identity leaving the registry does not break `./install` until its e-mail line is removed. The file must be owned by the user and not group- or world-writable.
- `require_var` adds a missing final newline before appending; `install` and `doctor` reject unknown module names before running any module.
- **`./restore <run>`** puts back every file a run replaced, through `lib/fs.sh` (`restore_item`): what is there now is backed up first, so a restore is undoable; `-n` and `--list` exist. `./install` keeps the newest 20 runs (`DOTFILES_BACKUP_KEEP`) and prints the restore command.
- **A lock** (`flock` on `~/.local/state/dotfiles/lock`): `./install` and `./restore` take it exclusively, `--check`/`--dry-run` (hence the doctor) shared; a writer waits up to `DOTFILES_LOCK_WAIT` seconds (60), then stops with a message.
- **Mutants run in parallel** (`MUTATION_JOBS`, default `nproc`): each has its own repo copy and `$HOME`. Measured on 8 cores with the 37 mutants of the time: 147 s and 156 s sequential, 29 s and 30 s in parallel. With 39 mutants, a later run took 47 s. `make check` as a whole took 186 s before this review (14 test files) and 153 s after it (18 test files).
- **Tracked symlinks must be relative and resolve inside the repo** (`make lint`).
- **Unit tests source only the libraries they test**, and assert that `lib/check.sh` did not leak in.

## Consequences

- Restoring by hand from a backup directory is unchanged: it mirrors `$HOME`.

## Evidence

`tests/lib.test.sh`: replacing a link to a directory leaves that directory empty; a second backup of a path keeps the first; a backup below a symlinked parent is refused and writes nothing. Both fail against the previous `lib/fs.sh`. `tests/multi-account.test.sh`: a name `Team #1 "oss"; dev` reads back unchanged; an e-mail with a newline is refused and injects nothing; a quoted directory is refused. `tests/restore.test.sh`: a replaced hand edit comes back with its mode and shows as drift; restore is idempotent and refuses path-like run names; 30 old runs are pruned to `DOTFILES_BACKUP_KEEP`; install stops while another writer holds the lock. `make lint` fails on `ln -s /tmp/x badlink && git add badlink`.
