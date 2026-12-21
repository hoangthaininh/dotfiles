# Architecture

How the pieces fit: what runs, in which order, what it reads and what it writes.
For *why* each piece is the way it is, follow the ADR links; for what it defends against, see the [threat model](threat-model.md).

## Overview

```mermaid
flowchart LR
  subgraph repo["Engine (this repository)"]
    entry["install · doctor · restore"]
    lib["lib/: fs · env · profile · validate · platform · render · check · json"]
    mods["modules: ssh · git · identity · zsh · starship · tmux · secrets · agents · healthcheck"]
  end
  subgraph data["Data"]
    layers["profile layers<br/>identities, hosts, forge pins"]
    localenv["~/.config/dotfiles/local.env<br/>e-mails, hostnames, PROFILE_PATH"]
  end
  subgraph home["$HOME"]
    linked["linked: static files"]
    rendered["rendered: generated files"]
    localfiles["machine-local files<br/>(never overwritten)"]
  end
  entry --> lib --> mods
  layers --> mods
  localenv --> mods
  mods --> linked & rendered
  mods -.->|managed block only| localfiles
```

- The **engine** is the same for everyone. The **data** — who the identities are, which hosts exist, which forges are pinned — lives in profile layers and in `local.env` ([ADR 0026](adr/0026-engine-and-profile-layers.md), [ADR 0005](adr/0005-machine-local-data.md)).
- Static files are **linked** (an edit in the repo applies at once). Files that need local data or a strict mode are **rendered** as regular files ([ADR 0006](adr/0006-render-ssh-files.md)). Files the user or other installers also write (`~/.zshrc`, `~/.gitconfig`, `local.conf`) keep a managed block at most ([ADR 0014](adr/0014-zsh-local-layer.md)).

## Components

| Component | Responsibility |
|---|---|
| `install` | Parses options, checks module names, takes the lock, runs each module's `module_install` in its own subshell, totals changes |
| `doctor` | `install --check` (drift), then each module's `module_doctor` (invariants); `--json` for machines |
| `restore` | Puts back the files an install run replaced |
| `lib/fs.sh` | The only code that writes to `$HOME`: `ensure_dir`, `link`, `put_file`, `put_block`, `remove_file`, `restore_item`; backups, the lock, pruning. Honours `--dry-run`/`--check` |
| `lib/env.sh` | Parses `local.env` (never sources it), prompts for missing values, rejects placeholders |
| `lib/profile.sh` | Resolves `PROFILE_PATH` into layers and lists their files; layers add, never override |
| `lib/validate.sh` | The one definition of every input rule |
| `lib/platform.sh` | The one place that knows the operating system: file modes, login shell, locks, package hints; refuses an unsupported system ([ADR 0039](adr/0039-portability-seams.md)) |
| `lib/version.sh` | The engine's version; version comparison in pure bash |
| `lib/render.sh` | `{{ NAME }}` templates, fail-closed on undefined values |
| `lib/check.sh`, `lib/json.sh` | Doctor output: PASS/FAIL/WARN lines, and the JSON report |
| `<module>/module.sh` | `MODULE_DESC`, `MODULE_DEPS`, `module_install`, optional `module_doctor` ([modules.md](modules.md)) |
| `bin/` | Commands: `dotfiles` (on `PATH`; every engine command, ADR 0047), `gh-identity` (on `PATH` as `gh`, the per-directory wrapper), `dotfiles-healthcheck` (run by the timer). A module's own tools live in its directory (`identity/doctor`, `secrets/age-env`), reached through `dotfiles` |

## The install pipeline

```mermaid
sequenceDiagram
  autonumber
  participant U as user
  participant I as install
  participant M as module (subshell)
  participant F as lib/fs.sh
  U->>I: ./install [--dry-run | --check] [module…]
  I->>I: check every module name (unknown → stop before anything runs)
  I->>I: take the lock (apply: exclusive; check/dry-run: shared)
  loop each module, in lib/modules.sh order
    I->>M: load local.env, source module.sh, module_install
    M->>M: validate inputs (registry, templates, values)
    M->>F: ensure_dir / link / put_file / put_block / remove_file
    F->>F: compare → record changed|unchanged
    F-->>F: apply only in apply mode: back up, write temp, rename
  end
  I->>U: N changed, M up to date (+ ./restore <run>)
```

Properties that hold for every module, because they live in `lib/fs.sh` rather than in each module:

- **Idempotent**: a second run changes nothing ([ADR 0011](adr/0011-layered-testing.md)).
- **Drift is detectable**: `--check` exits 1 if anything would change.
- **Confined and undoable**: writes stay in `$HOME`, never pass through a symlink, and are backed up first ([ADR 0024](adr/0024-second-review-hardening.md)).
- **Atomic**: a file or link is replaced by rename; a reader never sees it missing.
- **Fail closed**: a module validates everything it will use before its first write; an unexpected failure stops the run and reports file, line and command.

## How a commit gets its identity

The directory decides — not the URL, not the remote name, not an environment variable ([ADR 0003](adr/0003-tag-based-ssh-key-routing.md), [ADR 0013](adr/0013-multi-account-semantics.md)); outside every identity directory, the machine's primary identity, or none ([ADR 0048](adr/0048-primary-identity-per-machine.md)).

```mermaid
flowchart TD
  repo["a repository in ~/Workspace/clients/acme/api"] --> inc{"includeIf gitdir:<br/>most specific directory wins"}
  inc -->|"matches acme"| idf["~/.config/git/identity/acme.gitconfig<br/>user.email · signingkey · core.sshCommand = ssh -P acme"]
  inc -->|"no directory matches"| none["no identity: commit refused<br/>(user.useConfigOnly)"]
  idf --> push["git push → ssh -P acme github.com"]
  push --> route{"~/.ssh/config.d"}
  route -->|"Match host github.com tagged acme"| key["IdentityFile id_ed25519_acme"]
  route -->|"Match host github.com"| pin["host key only from known_hosts.pinned"]
  idf --> sign["commit signed with id_ed25519_acme.pub<br/>verified against allowed_signers"]
  idf --> gh["gh → wrapper reads dotfiles.github → token of that account"]
```

One registry entry per identity generates all of it, so the key that pushes, the key that signs and the key on record for the e-mail are always the same.

## What lives where

| Path | Kind | Written by |
|---|---|---|
| `~/.ssh/config`, `~/.ssh/config.d/10-*`, `20-*`, `40-*` | rendered, 600 | ssh, identity |
| `~/.ssh/config.d/50-*` … `89-*` | machine-local | you |
| `~/.ssh/known_hosts.pinned` | rendered | ssh (engine pins + every layer's) |
| `~/.config/git/config`, `ignore`, `delta.gitconfig` | linked | git |
| `~/.config/git/identities.gitconfig`, `identity/*.gitconfig`, `allowed_signers` | rendered | identity |
| `~/.gitconfig` | machine-local | you, `git config --global` |
| `~/.config/zsh/` | linked | zsh |
| `~/.zshenv`, `~/.zshrc` | managed block + machine-local | zsh, you, other installers |
| `~/.config/starship.toml`, `~/.config/tmux/tmux.conf` | linked | starship, tmux |
| `~/.config/direnv/lib/dotfiles-secrets.sh` | linked | secrets |
| `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md` | managed block + machine-local | agents, you, the agents |
| `~/.claude/settings.json` | merged: repo keys over your own, 600 | agents, you, Claude Code |
| `~/.config/systemd/user/dotfiles-healthcheck.*` | rendered / linked | healthcheck |
| `~/.config/dotfiles/local.env` | machine-local | you, `./install` prompts |
| `~/.config/dotfiles/zsh/{env,rc}.zsh`, `~/.config/dotfiles/tmux/layers.conf` | rendered: lists of your profile's files, read in place | zsh, tmux |
| `~/.config/git/layers.gitconfig` | rendered: your profile's git aliases, checked and copied | git |
| `~/.local/state/dotfiles/` | state: backups, lock, health check reports | install, restore, health check |

## Extension points

| To add | Do | Guide |
|---|---|---|
| An identity, a host, a forge pin | A file in a profile layer | [ssh-git.md](ssh-git.md#add-an-identity), [hosts](ssh-hosts.md) |
| An organisation's baseline | A profile layer first in `PROFILE_PATH` | [ADR 0026](adr/0026-engine-and-profile-layers.md) |
| A tool's configuration | A module | [modules.md](modules.md) |
| A rule about input | A predicate in `lib/validate.sh` | [conventions.md](conventions.md) |
| A design decision | An ADR | [adr/](adr/README.md) |
