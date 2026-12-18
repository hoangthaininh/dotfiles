# 0014. Zsh: shared config in the repo, a managed block in a local ~/.zshrc

- Status: Accepted
- Date: 2026-12-17

## Context

Zsh configuration has two owners. The shared part (options, history, completion, keys, tool integrations) belongs in this repo. But installers (nvm, SDKMAN, Toolbox, squadrn, …) append to `~/.zshrc` and `~/.zshenv` on their own, and their lines are specific to the machine. On the machine this was designed on, an installer had appended the same `PATH` line to both files, after the plugin that must load last.

Measured on that machine: `nvm.sh` took 140 of 200 ms of startup; `compinit` ran twice (Ubuntu's `/etc/zsh/zshrc` calls it too); ↑ was bound for `\e[A` only, while Ubuntu's global zshrc puts the terminal in application mode, where ↑ sends `\eOA`.

Git already solved the same problem with a local layer (`~/.gitconfig`, ADR 0004).

## Decision

- Shared configuration lives in `zsh/config/`; `~/.config/zsh` is a symlink to it. Interactive code is split into numbered `rc.d/*.zsh` files; `env.zsh` holds only what non-interactive shells need.
- `~/.zshrc` and `~/.zshenv` are **local** files. `./install` keeps a managed block (between marker lines) at their top that sources the shared files; everything else in them is left alone (`put_block` in `lib/fs.sh`). A block that is missing, outdated or not on top is drift. Unbalanced markers stop the install instead of guessing.
- An existing `~/.zshrc` is kept below the block (with a backup and a warning), never discarded.
- ZLE plugins load at the first prompt (a one-shot `precmd` hook), so they come after the local lines too — zsh-syntax-highlighting must wrap every widget.
- `skip_global_compinit=1` in `env.zsh`; `compinit` runs once, with a full scan at most daily.
- Plugins and tools come from apt; there is no plugin manager. Every integration is skipped when its tool is missing.
- Standard command names keep their behaviour (`ls`, `cat`, `cd` are not aliased).
- `fd` and `bat` get their upstream names through links in `~/.local/bin`, not aliases, so scripts and fzf see them.
- Rejected:
  - `ZDOTDIR=~/.config/zsh` — installers that respect it would then append into the repo;
  - oh-my-zsh, zinit or another plugin manager — run-time `git clone`, no apt updates, slower;
  - moving history to `$XDG_STATE_HOME` — shells started before the move keep writing the old file; no functional gain;
  - `EXTENDED_GLOB` — breaks `git reset HEAD^`.

## Consequences

- A tool's installer never dirties the repo, and its lines survive re-installs.
- What runs on a machine is the repo's config plus a visible, short local tail.
- The doctor checks behaviour, not just files: silent startup, a single compinit, a unique `PATH` in nested shells, `~/.local/bin` first, `compaudit`, history mode 600, and a startup-time budget.

## Evidence

- `tests/zsh.test.sh`:
  - an existing `~/.zshrc` is kept and backed up;
  - appended lines are neither drift nor touched;
  - a prepended line is drift and the block moves back on top;
  - an unbalanced block is refused without losing lines;
  - plugins are absent during `~/.zshrc` and loaded at the first prompt.
- Mutants killed (`tests/mutation.test.sh`): compinit twice, `PATH` not unique, `~/.local/bin` appended, history group-readable, startup error, managed block dropped.
- Startup in an isolated `$HOME` without the optional tools: 14 ms.
