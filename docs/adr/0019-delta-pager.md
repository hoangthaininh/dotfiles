# 0019. delta is the git pager only while it is installed

- Status: Accepted
- Date: 2026-12-17

## Context

delta makes diffs readable: syntax highlighting, line numbers, moved-line colours, file navigation.
Three traps come with it:

- `core.pager = delta` in a tracked, symlinked config breaks every paged git command on a machine where delta is not installed (yet);
- `git add -p` refuses an `interactive.diffFilter` that changes the number of lines, which decorations such as line numbers and side by side do;
- a fixed syntax theme suits only one terminal background.

## Decision

- delta's settings live in `git/delta.gitconfig`. `git/config` includes `~/.config/git/delta.gitconfig`, which the git module links **only while `delta` is on `PATH`**, and unlinks when it is gone. git ignores a missing include, so without delta git pages through `less`.
- `interactive.diffFilter = delta --color-only`, which keeps one line per diff line.
- `navigate` and `line-numbers` on; side by side on demand (`DELTA_FEATURES=+side-by-side`), because it needs a wide pane.
- `detect-dark-light = auto`: the theme follows the terminal background, like the prompt (ADR 0016) and tmux (ADR 0017).
- delta's default `less` flags are kept: no `-X`, so the pager uses the alternate screen and tmux 3.6 sends the mouse wheel to it.
- The git module gets a doctor:
  - `core.pager` is delta exactly when delta is installed;
  - `delta --show-config` reports no error;
  - the `add -p` filter keeps the line count.
- Rejected:
  - a pager wrapper script that falls back to `less` — an extra process per git command, and the drift check already reports a newly installed delta;
  - delta in `~/.gitconfig` — machine-local, so each machine would drift apart.

## Consequences

- Installing or removing git-delta is followed by `./install git`; until then `./doctor` reports drift.
- Diffs look the same on every machine that has delta, and still work on one that does not.

## Evidence

`tests/git.test.sh`, with a fake delta:

- linked when present;
- `git diff` on a terminal goes through it;
- removing it is drift, and the next install unlinks it, with no pager override left.

Mutation test: "[delta] git: add -p filter changes lines" is killed where delta is installed (CI) and reported as skipped elsewhere.
