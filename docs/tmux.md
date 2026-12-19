# tmux

The `tmux` module: one session per project, splits that stay in the project's directory, copies that reach the desktop clipboard, and a key to step through to a tmux running on another host.

## Contents

- [Layout](#layout)
- [Set up](#set-up)
- [Keys](#keys)
- [Projects: tmux-project](#projects-tmux-project)
- [Copy and paste](#copy-and-paste)
- [Nested tmux (SSH)](#nested-tmux-ssh)
- [Change the configuration](#change-the-configuration)
- [Troubleshooting](#troubleshooting)

## Layout

```text
~/.config/tmux/tmux.conf     → symlink to tmux/tmux.conf (shared)
~/.config/tmux/local.conf      this machine's overrides; created once, sourced last, never touched
~/.local/bin/tmux-project    → symlink to tmux/bin/tmux-project (alias: tp)
```

`~/.tmux.conf` must not exist: tmux loads it *as well*, before the managed file; `./install` and `./doctor` warn about it.

## Set up

```bash
sudo apt install -y tmux wl-clipboard
./install tmux
./doctor tmux
```

A server that was already running keeps its old configuration until reloaded: prefix r.

## Keys

`prefix ?` lists every key, with what it does: tmux's own bindings, and every one this configuration adds.
The same keys, generated from the configuration: [reference § Keys](reference.md#keys).

The prefix is **Ctrl-Space**; **Ctrl-b** works too, for terminals or input methods that take Ctrl-Space (fcitx5's default trigger).
Press the prefix twice to send it to the program in the pane.

| After the prefix | Does |
|---|---|
| `c` | New window, in the current directory |
| `\|` / `-` | Split left-right / top-bottom, in the current directory (`%` and `"` too) |
| `h` `j` `k` `l` | Move to the pane on the left / below / above / right |
| `H` `J` `K` `L` | Resize the pane (repeatable without the prefix) |
| `z` | Zoom the pane (again: unzoom) |
| `<` / `>` | Move the window left / right |
| `f` | Open a project in its own session (popup, [below](#projects-tmux-project)) |
| `S` / `s` | Pick a session / a session or window |
| `[` | Copy mode ([below](#copy-and-paste)) |
| `d` | Detach (everything keeps running) |
| `r` | Reload the configuration |
| `?` | List every binding |

| Without the prefix | Does |
|---|---|
| Alt-← ↑ → ↓ | Move between panes |
| Mouse | Select a pane, resize borders, scroll, select text to copy |
| F12 | Suspend / resume this tmux ([nested](#nested-tmux-ssh)) |

Windows are numbered from 1 and renumbered when one closes.
A window is named after its directory while the shell is idle, after the program while one runs.
Closing the last window of a session moves to another session instead of leaving tmux.

The status bar, at the bottom:

- on the left, the session;
- in the middle, the windows: the current one in cyan, activity in yellow, `(zoom)` on a zoomed window;
- on the right, `PREFIX`, `copy-mode` or `OFF (F12)` when active, then the host.

Its colours come from the terminal theme, like the prompt.

## Projects: tmux-project

```bash
tp                      # pick a directory with fzf from zoxide's history
tp ~/Workspace/clients/globex/web
tp -d .                 # create the session if needed, print its name, stay here
```

- Each project directory gets one session, named after the directory, and opening it again returns to it.
- When two projects share a name (`a/web`, `b/web`), the second one is named `b-web`.
- Inside tmux it switches sessions; outside, it attaches.
- Prefix f runs it in a popup.

## Copy and paste

- With the mouse: drag to select. The selection is copied when the button is released.
- With the keyboard: prefix `[`, move with vi keys (`h j k l`, `/` to search), `v` to start, `Ctrl-v` for a rectangle, `y` to copy, `Esc` to leave.

A copy goes to:

- the desktop clipboard, through `wl-copy` (package `wl-clipboard`);
- terminals that accept OSC 52, which also works through SSH;
- tmux's own buffer: prefix `]` pastes it.

Ctrl-Shift-V in the terminal pastes the desktop clipboard as usual.

## Nested tmux (SSH)

When you `ssh` to a host and run tmux there, it runs inside this tmux.
To drive the inner one, press **F12**: this tmux stops reacting to its prefix and the status bar shows `OFF (F12)`. Press F12 again to come back.
Without F12, Ctrl-b Ctrl-b also reaches an inner tmux whose prefix is Ctrl-b.

## Change the configuration

| Change | Where |
|---|---|
| Shared by every machine | `tmux/tmux.conf`, then prefix r |
| Yours, on every machine | Your profile's `tmux/*.conf`, with `[shell] enabled = true` in its `profile.conf`; then `./install tmux` and prefix r ([ADR 0040](adr/0040-profile-shell-code.md)) |
| This machine only | `~/.config/tmux/local.conf` (loaded last, so it wins) |

Array options (`terminal-features`, `update-environment`) use fixed indexes (`[90]`) so that a reload does not append duplicates.
`./doctor tmux` loads the configuration in a separate tmux server and checks the decisions it implements ([ADR 0017](adr/0017-tmux.md)).

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| A change does not apply | The server still has the old config: prefix r |
| Colours look washed out | The outer terminal lacks truecolor or `TERM` is not `xterm-256color`: `tmux info \| grep RGB` |
| Ctrl-Space does nothing | An input method takes it: use Ctrl-b, or change the input method's trigger |
| Copies do not reach the clipboard | `wl-copy` missing (`sudo apt install wl-clipboard`), or the server was started outside the desktop session: detach and re-attach from a desktop terminal |
| Esc is slow in an editor | Another `escape-time` in `~/.tmux.conf` or `local.conf` |
| Settings appear twice or not at all | `~/.tmux.conf` exists: move what it needs into `local.conf`, delete it |
