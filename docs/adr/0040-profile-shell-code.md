# 0040. Your shell, tmux and git aliases in your profile

- Status: Accepted (amends 0035: profile schema 2)
- Date: 2026-12-19

## Context

A person's shell preferences (aliases, `EDITOR`, a tmux key, git aliases) could live only in each machine's `~/.zshrc`, `~/.config/tmux/local.conf` or `~/.gitconfig`. They did not follow the person to a new machine, although the profile repository does.

A profile layer can come from an organisation, placed before the person's own (ADR 0026). Shell code runs in every shell, with the person's keys unlocked in the agent. Git configuration decides who commits and through which key, so a layer able to set `user.email`, `core.sshCommand` or `url.*` would undo the per-directory identities (ADR 0004, 0013).

## Decision

- **Where:**
  - `zsh/env.d/*.zsh`: every zsh, scripts included; environment only.
  - `zsh/rc.d/*.zsh`: interactive shells.
  - `tmux/*.conf`.
  - `git/*.gitconfig`.
  - Each directory may hold a `linux/` (later `darwin/`) subdirectory, read after the common files (ADR 0039).
- **Whose:**
  - Only your own layer may add these files: the **last** in `PROFILE_PATH`, owned by you, whose `profile.conf` says `[shell] enabled = true`.
  - The same directories in an earlier layer are ignored, with a warning naming them.
  - A flag in a layer's own `profile.conf` would not be enough, because an organisation writes its own `profile.conf`.
- **Order:** the engine's configuration, then your profile's, then the machine's own (`~/.zshrc` below the managed block, `local.conf`, `~/.gitconfig`). The more specific one wins.
- **zsh and tmux files are read in place.** `./install` writes `~/.config/dotfiles/zsh/{env,rc}.zsh` and `~/.config/dotfiles/tmux/layers.conf`, which list them. An edit applies to the next shell; adding or removing a file is drift until the next install. A zsh file that does not parse (`zsh -n`) stops the install.
- **Git files are checked, then copied.** They may hold `[alias]` only; any other key stops the install and is named. What git reads (`~/.config/git/layers.gitconfig`) is the checked copy, so an edit in the profile is drift until the next install, never live.
- **The files themselves:**
  - A plain name: letters, digits, `.`, `_`, `-`.
  - A regular file, not a link.
  - A path of letters, digits, space and `/ . _ + @ -`, because it is written inside quotes in generated zsh and tmux files.
- **The format:** `[shell]` is new in profile schema 2. A schema 1 file with `[shell]` is refused. An engine that reads only schema 1 refuses a schema 2 profile and asks for an update. Schema 1 profiles are read as before.

## Consequences

- Your aliases, editor and tmux keys follow you to every machine through your profile; nothing to copy by hand.
- An organisation's layer cannot add code to your shell or redirect your commits through git configuration.
- Shell code from your own layer is trusted like the rest of your profile: it is your repository. The checks catch mistakes (syntax, names, links), not intent.
- The generated files exist even when empty, so that removing a file from the profile is enough to stop it being read (after an install).

## Evidence

`tests/shell-layers.test.sh`, on a copy of the example profile, checks the following:

- **Reading and order:** `env.d` reaches scripts; `rc.d` reaches interactive shells; `~/.zshrc` overrides the profile; common files load before `linux/`, and `darwin/` never loads. tmux lists its file; a git alias works while the identity is untouched.
- **Drift:** an added zsh file is drift and is read after install; a removed one stops being read. An edited git file is drift, and git keeps the checked copy.
- **Refusals:** `user.email`, `include.path`, `core.sshCommand`, a zsh file that does not parse, a bad name and a symlink are each refused and named, and no refused key reaches git.
- **Whose layer:** an organisation layer's `zsh/rc.d` is ignored with a warning; `enabled = false` reads nothing.
- **Format:** schema 1 with `[shell]` and schema 3 are refused.
