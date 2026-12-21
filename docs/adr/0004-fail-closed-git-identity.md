# 0004. No global Git identity; `~/.gitconfig` is the untracked local layer

- Status: Superseded by 0048 (a primary identity per machine; `~/.gitconfig` stays the local layer)
- Date: 2026-12-17

## Context

A global `user.email` makes every repository outside the declared directories silently use that identity — always the personal one leaking into client work, never the reverse.

Two Git behaviours shape where config lives:

- If only `~/.config/git/config` exists, `git config --global` writes **into it**. With a symlink to the repo, tools such as `gh auth setup-git` would modify tracked files.
- Once `~/.gitconfig` exists, `git config --global` **reads only** `~/.gitconfig` and ignores the XDG file. Git itself still reads both.

## Decision

- `git/config` → `~/.config/git/config` (symlink), with `user.useConfigOnly = true` and no `user.email`.
- Identities are pulled in via `[include] path = ~/.config/git/identities.gitconfig` (generated, `includeIf "gitdir:<dir>/"`).
- `~/.gitconfig` is created once (comment only) and never managed afterwards: it absorbs `git config --global` writes.
- Inspection tools (the doctor) read the **effective** config outside any repository, not `--global`.

## Consequences

- A commit outside every identity directory fails: `no email was given and auto-detection is disabled`. Temporary repos need `git config --local user.email …`.
- `git config --global --list` shows only the local layer — documented as pitfall P5.
- If `/etc/gitconfig` or `~/.gitconfig` ever sets `user.email`, the doctor fails.

## Evidence

Measured (Git 2.53): `useConfigOnly` also blocks `$EMAIL`; `git stash` still works; a worktree created outside the tree keeps its identity; `--global` reads and writes as described above. Killed mutants: "global user.email", "includeIf without slash".
