# Zsh and the prompt

The `zsh` and `starship` modules: a fast interactive shell (budget: 150 ms to a usable prompt), whose shared configuration lives in this repo and whose machine-specific lines stay on the machine.

## Contents

- [Layout](#layout)
- [Set up](#set-up)
- [Migrate an existing ~/.zshrc](#migrate-an-existing-zshrc)
- [Daily use](#daily-use)
- [Node per directory](#node-per-directory)
- [Completion](#completion)
- [Change the configuration](#change-the-configuration)
- [Performance](#performance)
- [Prompt](#prompt)
- [Troubleshooting](#troubleshooting)

## Layout

```text
~/.zshenv                 LOCAL. Managed block on top → ~/.config/zsh/env.zsh
~/.zshrc                  LOCAL. Managed block on top → ~/.config/zsh/rc.zsh
                          Below the block: this machine's lines, and whatever installers append.
~/.config/zsh/            → symlink to zsh/config/ in this repo
  env.zsh                 every zsh (scripts too): PATH, skip_global_compinit. No output.
  rc.zsh                  interactive shells: loads rc.d/*.zsh in name order
  rc.d/10-options.zsh     shell options
       20-history.zsh     ~/.zsh_history (600), shared live, secret filter
       30-completion.zsh  compinit once, cached in ~/.cache/zsh
       40-keys.zsh        Emacs keys, prefix history search on ↑/↓
       50-aliases.zsh     ll/la/lt (eza), MANPAGER (bat)
       60-node.zsh        Node version per directory; nvm loads on first use
       70-tools.zsh       fzf, zoxide, direnv, starship (init scripts cached)
       80-terminal.zsh    OSC 7 for Ptyxis, window title, command-not-found
       90-plugins.zsh     autosuggestions + syntax highlighting, at the first prompt
~/.config/starship.toml   → symlink to starship/starship.toml
~/.local/bin/fd, bat      → /usr/bin/fdfind, /usr/bin/batcat (Ubuntu renames them)
~/.cache/zsh/             compdump, completion cache, cached tool init scripts
```

Startup order for an interactive shell: `/etc/zsh/zshenv` → `~/.zshenv` (`env.zsh`, then your profile's `zsh/env.d`) → `/etc/zsh/zshrc` → `~/.zshrc`: managed block (`rc.d/10` … `90`, then your profile's `zsh/rc.d`), then the local lines → first prompt: ZLE plugins load.

Why the managed block lives inside `~/.zshrc` rather than replacing it: [ADR 0014](adr/0014-zsh-local-layer.md).

## Set up

```bash
sudo apt install -y zsh zsh-autosuggestions zsh-syntax-highlighting starship \
  fzf zoxide direnv eza bat fd-find
chsh -s /usr/bin/zsh          # then log out and back in
./install zsh starship
./doctor zsh starship
```

Every tool is optional at runtime: the shell starts cleanly without any of them, and `./doctor` lists the missing packages.

## Migrate an existing ~/.zshrc

The first `./install zsh` keeps an existing `~/.zshrc` / `~/.zshenv`: it puts the managed block on top, leaves the old content below it, backs the original up and prints a warning.
The old content then runs *after* the managed configuration, so remove from it everything the module now provides:

| Old line | Now provided by |
|---|---|
| `HISTFILE`, `HISTSIZE`, `setopt …HIST…` | `rc.d/20-history.zsh` |
| `autoload -Uz compinit && compinit` | `rc.d/30-completion.zsh` (a second compinit costs startup time) |
| `bindkey …`, `up-line-or-beginning-search` | `rc.d/40-keys.zsh` |
| `export PATH="$HOME/.local/bin:$PATH"` | `env.zsh` |
| `source $NVM_DIR/nvm.sh` | `rc.d/60-node.zsh` (an eager source undoes the lazy load) |
| `eval "$(starship init zsh)"`, `STARSHIP_CONFIG=…` | `rc.d/70-tools.zsh`, starship module |
| `source /usr/share/zsh-*/…` | `rc.d/90-plugins.zsh` |
| `alias fd=fdfind` | `~/.local/bin/fd` |

Keep what is specific to this machine (an installer's `PATH` line, a tool's completion). `./doctor zsh` then reports the startup time.

## Daily use

Every key, generated from the configuration: [reference § Keys](reference.md#keys).

| Key / command | Does |
|---|---|
| ↑ / ↓ | History entries that start with what is typed |
| Ctrl-R | Fuzzy-search history (fzf) |
| Ctrl-T | Insert a file path (fzf, with a `bat` preview) |
| Alt-C | cd into a subdirectory (fzf) |
| `vim **<Tab>` | fzf completion for paths, `kill **<Tab>` for processes |
| `z part`, `zi` | Jump to the best-matching visited directory; pick with fzf |
| `cd -<Tab>` | Recent directories |
| Ctrl-← / Ctrl-→, Ctrl-Backspace | Word motions, stopping at `/ . - =` |
| Ctrl-X Ctrl-E | Edit the command line in `$EDITOR` |
| `ll`, `la`, `lt` | Long list with git status, all files, tree (eza) |
| `tp [dir]` | Open or return to the directory's tmux session ([tmux.md](tmux.md#projects-tmux-project)) |
| `man <cmd>` | Coloured by bat |

History:

- Shared live across shells (`SHARE_HISTORY`); a leading space keeps a command out.
- Lines that look like they carry a secret (`TOKEN=…`, `--password=…`, `Authorization:`, `Bearer …`) stay usable in the current shell but are never written to `~/.zsh_history`.

direnv: put `export VAR=…` lines in a project's `.envrc`, then run `direnv allow` once; they apply inside that directory only.

## Node per directory

The active Node is derived from the current directory, without running nvm:

1. The nearest `.nvmrc` or `.node-version` in this directory or above (first non-comment line: `22`, `22.12`, `v22.12.0`, `lts/jod`, `node`), else
2. nvm's `default` alias.

Its `bin` directory is put on `PATH` at startup and on every `cd`.
A version that is not installed prints `node: '18' from ~/proj/.nvmrc is not installed — run: nvm install` once and falls back to the default.

The `nvm` command loads the first time it is called; everything else works without it.
A manual `nvm use 20` lasts until the next `cd`.

Details and alternatives: [ADR 0015](adr/0015-node-version-per-directory.md).

## Completion

`dotfiles`, `tmux-project` (and `tp`) and `age-env` complete on Tab: commands, options, module names, installed identities and backup runs.
The completion functions are in `zsh/config/completions/`; a new or updated one rebuilds the completion cache at the next shell.

## Change the configuration

| Change | Where |
|---|---|
| Shared by every machine | A file in `zsh/config/rc.d/` (pick the number for its load order). It is live in new shells immediately — `~/.config/zsh` is a symlink. |
| Yours, on every machine (aliases, `EDITOR`) | Your profile: `zsh/rc.d/*.zsh` (interactive) or `zsh/env.d/*.zsh` (every zsh), with `[shell] enabled = true` in its `profile.conf`; then `./install zsh`. Edits apply to new shells; a new or removed file needs the install. Your own layer only ([ADR 0040](adr/0040-profile-shell-code.md)) |
| Must be available to scripts (non-interactive) | `zsh/config/env.zsh`: environment only, no output, no subprocesses |
| This machine only | `~/.zshrc` below the managed block |
| A secret | Not in any shell file: a project `.envrc` (direnv) or the desktop keyring |

Load order: the engine's `rc.d`, then your profile's `zsh/rc.d` (and `zsh/rc.d/linux/`), then this machine's `~/.zshrc`; the later one wins.
Never edit inside the managed block; `./install` rewrites it.
Run `make check` before committing: `zsh -n` lints every `.zsh` file, and the tests start real shells in an isolated `$HOME`.

## Performance

`./doctor zsh` measures the median of five interactive startups and warns above 150 ms (override: `ZSH_STARTUP_BUDGET_MS`). Measured on the reference machine (Ubuntu 26.04, every tool installed, in a terminal): about 20 ms, against 200 ms before this module (140 ms of it `nvm.sh`).
What keeps it low:

- no `nvm.sh` at startup ([ADR 0015](adr/0015-node-version-per-directory.md));
- one `compinit`, with the full `$fpath` scan at most once a day;
- tool init scripts (`fzf --zsh`, `zoxide init`, `direnv hook`, `starship init`) cached in `~/.cache/zsh/init`, regenerated when a binary changes;
- ZLE plugins load at the first prompt.

To find a slow line:

```bash
zsh -i -c 'zmodload zsh/zprof; source ~/.zshrc; zprof' | head -20
```

## Prompt

```text
~/W/personal/shared/dotfiles on main +1 !2 ↑1 as personal node v22.12.0      took 4s  14:05
❯
```

| Part | Shows |
|---|---|
| `user@host` | Only over SSH or as root |
| Path | Shortened to initials (`~/W/p/…`) above the last 4 directories |
| `on main`, `at a1b2c3`, `(REBASING 2/5)` | Branch, detached commit, operation in progress |
| `+1 !2 ?3 -1 »1 *1 ↑1 ↓2 =1` | Staged, modified, untracked, deleted, renamed, stashed, ahead, behind, conflicted |
| `as personal` | The identity a commit here carries (`dotfiles.identity`, set by the identity module) |
| `no identity` (red) | No `user.email` resolves here: commits are refused ([ssh-git.md](ssh-git.md)) |
| `direnv not allowed` | An `.envrc` waits for `direnv allow` |
| `node v22.12.0`, `py`, `go`, `java`, `docker`, `k8s` | Only in a project that declares them; a production Kubernetes context is red |
| `took 4s  exit 1  jobs 1  14:05` | Last command: duration (≥ 2 s), failure, background jobs; the time |

Any font renders it (no Nerd Font glyphs), and its colours follow the terminal theme. Design: [ADR 0016](adr/0016-prompt-design.md).

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `dotfiles: ~/.config/zsh/rc.zsh is missing` | The repo moved or the link was removed: `./install zsh` |
| `unbalanced dotfiles block markers` | A marker line in `~/.zshrc` was edited: restore both `# >>> dotfiles…` / `# <<< dotfiles <<<` lines by hand, then `./install zsh` |
| A tool's init changed after an upgrade but the shell uses the old one | Stale cache in theory only (it tracks the binary's mtime): `rm -rf ~/.cache/zsh/init` |
| New completions not offered | `rm ~/.cache/zsh/zcompdump-*` (the daily rescan would also pick them up) |
| ↑ does not filter by prefix in some terminal | The terminal sends a sequence not bound in `rc.d/40-keys.zsh`: `cat -v`, press ↑, add the sequence |
| Wrong Node in a project | `cat .nvmrc`; is that version installed (`ls ~/.nvm/versions/node`)? |
| The prompt ignores `~/.config/starship.toml` | `STARSHIP_CONFIG` is set somewhere (`./doctor starship` says where to look) |
