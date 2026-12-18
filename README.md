# dotfiles

Linux workstation configuration (Ubuntu 26.04), built to be **verifiable**: every module installs idempotently, and a doctor proves that the result behaves as designed — on demand, every month, and in a form machines can read.

- **The directory decides who you are.** Under `~/Workspace/clients/<client>/`, Git commits, SSH pushes, commit signatures, `gh` and the prompt all use that client's identity. Under `~/Workspace/personal/` they use yours, and anywhere else commits are refused. Any number of accounts and forges.
- **Your data stays apart from the engine.** Identities, hosts and forge pins live in profile layers: yours, and optionally an organisation's in front of it.
- **Secrets without plaintext.** Per-project `.env.age` files, encrypted with age, are decrypted by direnv straight into the environment.
- **A fast, plain shell.** zsh starts in about 20 ms ([measured](docs/zsh.md#performance)). It comes with fzf, zoxide, direnv, Node selected per directory, and a prompt that shows the active identity.
- **tmux by project.** One session per project directory; splits stay in it, and copies reach the clipboard.
- **Self-checking, and undoable.** `./doctor` verifies behaviour, not just files, and a monthly timer runs it. `./restore` puts back whatever an install replaced.

## Quick start

On a new Ubuntu machine, one command ([what it does](docs/guide.md#in-one-command)):

```bash
bash <(curl -fsSL https://github.com/hoangthaininh/dotfiles/releases/latest/download/bootstrap)
```

On a machine that already has the repo:

```bash
sudo apt install -y $(./install --deps)   # packages the modules use
./install --dry-run                        # what would change
./install                                  # apply (prompts for missing local values)
./doctor --online --sign                   # drift + invariants + forge logins + signed commits
```

## Commands

```text
./install [--dry-run | --check] [--no-systemd] [--verbose] [module...]
./install --list | --deps         # modules and their packages
./doctor  [--sign] [--online] [--no-systemd] [--json] [--version] [module...]
./restore --list | [-n] <run>     # undo an install
dotfiles identity add | list | remove <id>   # identities by questions (or flags)
age-env   init | edit [file] | recipients [file]
make check                        # lint + all tests: required before every commit (check-fast: pre-push)
make release / make publish       # cut a release (version from CHANGELOG.md), then publish it
```

| Command | Purpose |
|---|---|
| `./install` | Makes `$HOME` match the repo (default: every module in `lib/modules.sh`). Unknown module names are rejected before anything runs. Replaced files are backed up, and the run prints the `./restore` command that undoes it. |
| `./install --check` | Exits 1 if anything on this machine differs from the repo (drift). |
| `./restore` | Puts back every file an install run replaced. What is there now is backed up first, so a restore can itself be undone. The newest 20 runs are kept. |
| `./doctor` | Runs `install --check`, then every module's invariant checks. `--online` authenticates against the forges and checks the `gh` logins. `--sign` makes a signed test commit per identity. `--json` prints one machine-readable report on stdout ([schema](docs/healthcheck.md#machine-readable-report-fleets)). Exit 0: nothing failed. |
| `dotfiles` | One command on your `PATH` for the engine (`dotfiles install`, `doctor`, `restore`, `version`) and for identities: `identity add` asks for a name and an e-mail and derives the rest, `list`, `remove` (keeps old signatures verifiable) ([ADR 0036](docs/adr/0036-dotfiles-cli-identity-wizard.md)). |
| `age-env` | Creates your age identity and edits encrypted `.env.age` files; the plaintext exists only in memory, and only while you edit ([secrets.md](docs/secrets.md)). |

Only one `./install` or `./restore` runs at a time; `--check`, `--dry-run` and the doctor wait for it.

## Modules

| Module | What it manages | Guide |
|---|---|---|
| `ssh` | `~/.ssh/config` with safe defaults, pinned forge host keys (the engine's and the profiles'), extra hosts (templates or machine-local files, both checked), gcr as the only agent | [ssh-git.md](docs/ssh-git.md) |
| `git` | Defaults, SSH commit signing, no global identity; delta as the pager while it is installed | [ssh-git.md](docs/ssh-git.md#reading-diffs-delta) |
| `identity` | Profile identities → SSH routes, Git identities (written by git itself, escaped), `includeIf`, allowed signers; `gh` follows the directory | [ssh-git.md](docs/ssh-git.md) |
| `zsh` | Shared `~/.config/zsh`, a managed block in the local `~/.zshrc`; Node per directory; fzf, zoxide, direnv, eza, bat | [zsh.md](docs/zsh.md) |
| `starship` | Prompt: any font, terminal-theme colours, the repo's identity | [zsh.md](docs/zsh.md#prompt) |
| `tmux` | Ctrl-Space prefix, splits that keep the directory, clipboard, F12 for nested tmux; `tp` (a session per project) | [tmux.md](docs/tmux.md) |
| `secrets` | direnv helpers (`use_age_env`, `use_sops_env`, `use_op_env`) and `age-env`; encrypted `.env.age` files, never plaintext on disk | [secrets.md](docs/secrets.md) |
| `agents` | Machine-wide rules for AI agents (Claude Code, Codex): a managed block in `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`; secrets denied and attribution off in `~/.claude/settings.json`, merged with your own settings | [ADR 0030](docs/adr/0030-agents.md) |
| `healthcheck` | A systemd user timer that runs `./doctor --online` monthly, notifies only on problems, and keeps `last.json` for fleet tools | [healthcheck.md](docs/healthcheck.md) |

## Your data, or an organisation's

The engine (`lib/`, the modules, the doctors, the tests) is separate from the data it works on.
Identities, SSH hosts, key policy and self-hosted forge pins live in **profile layers** ([ADR 0026](docs/adr/0026-engine-and-profile-layers.md)):

```text
<layer>/identity/<id>.conf            an identity (git-config syntax)
<layer>/ssh/hosts/<name>.conf.tmpl    an optional SSH host (enabled per machine with SSH_HOSTS)
<layer>/ssh/keys.conf                 passphrase policy of non-identity keys
<layer>/ssh/known_hosts.pinned        host keys of the layer's own forges
<layer>/local.env.example             the machine values the layer needs
<layer>/agents/instructions.md        rules or preferences for AI agents on every machine
<layer>/agents/claude-settings.json   Claude Code settings to merge (e.g. attribution)
<layer>/profile.conf                  the layer's format (schema) and where identity directories go
```

**Your own data lives in your own repository** — keep it private — cloned into `profile/`, which the engine ignores ([ADR 0031](docs/adr/0031-public-engine-private-profile.md)).
Start one from the fictional [`examples/profile/`](examples/profile/) (`cp -a examples/profile profile`, then edit every file).
An organisation publishes a layer (its identity, forge, servers) that its members put first:

```bash
# ~/.config/dotfiles/local.env
PROFILE_PATH=~/src/acme-dotfiles-profile:profile
```

Layers add to each other and never override: the same identity or host in two layers stops `./install`.
A layer must be owned by you, or by root (installed system-wide).

## Changes

Every release, what it fixed and how to upgrade a machine: [CHANGELOG.md](CHANGELOG.md).
The engine is in **0.y.z, initial development**: the contract may still change, and every change says how to upgrade.

## Documentation

| Kind | Read | For |
|---|---|---|
| Tutorial | [docs/guide.md](docs/guide.md) | **Start here**: set up a machine, day-to-day use, what is machine-local, how to change things, upkeep |
| How-to | [docs/ssh-git.md](docs/ssh-git.md), [zsh.md](docs/zsh.md), [tmux.md](docs/tmux.md), [secrets.md](docs/secrets.md), [healthcheck.md](docs/healthcheck.md) | Module guides: operations, pitfalls, troubleshooting |
| How-to | [docs/ssh-hosts.md](docs/ssh-hosts.md) | Connecting to other machines: servers, organisations, other people |
| How-to | [CONTRIBUTING.md](CONTRIBUTING.md), [docs/modules.md](docs/modules.md), [docs/conventions.md](docs/conventions.md), [AGENTS.md](AGENTS.md), [SECURITY.md](SECURITY.md) | Contributing, writing a module, shell style and commits, the rules for AI agents, reporting a vulnerability |
| Reference | [docs/reference.md](docs/reference.md) | Every command's usage, every module and its packages, every make target — generated from the sources |
| Reference | [docs/glossary.md](docs/glossary.md) | The terms this repository uses with one precise meaning |
| Explanation | [docs/architecture.md](docs/architecture.md) | How the pieces fit: install pipeline, identity resolution, what lives where |
| Explanation | [docs/threat-model.md](docs/threat-model.md) | What is protected, from whom, and the test that proves each control |
| Explanation | [docs/adr/](docs/adr/README.md) | Every design decision, with the evidence behind it |

## Principles

| | Principle | In practice |
|---|---|---|
| 1 | **One source of truth** | Configuration lives in real files in this repo; docs reference them and never copy them. |
| 2 | **Declare data once** | One identity file generates its SSH route, Git identity, `includeIf`, allowed signer and `gh` account. Data lives in profile layers, apart from the engine. |
| 3 | **No personal data or secrets in tracked files** | E-mails and hostnames live in `~/.config/dotfiles/local.env`; secrets are committed only encrypted. A privacy test and gitleaks block leaks. |
| 4 | **Shared repo, local layer** | Each tool keeps a machine-local file the repo never overwrites ([which](docs/guide.md#what-is-yours-on-each-machine)). |
| 5 | **Idempotent and safe** | Re-running changes nothing. Replaced files are backed up, and `./restore` puts them back. `--dry-run` and `--check` exist; one writer runs at a time. No `sudo`, ever. |
| 6 | **Fail closed** | A missing or malformed value, an unknown module or directory, an unlogged `gh` account, an unsafe SSH host or a conflicting profile stops the run instead of guessing. |
| 7 | **Tested like code** | Unit, end-to-end, idempotency, mutation, privacy, profile, secrets and report tests. CI runs them on Ubuntu 26.04, end to end with a real `$HOME`, and scans every commit for secrets. |

## Layout

```text
install, doctor, restore        entry points
lib/                            log, fs (idempotent primitives, backups, lock), env (local.env),
                                profile (layers), render (templates), check + json (doctor output),
                                modules (default list)
ssh/ git/ identity/ zsh/        one directory per module, each with module.sh
starship/ tmux/ secrets/ agents/ healthcheck/
ssh/known_hosts.pinned          GitHub and GitLab host keys (make refresh-hostkeys)
examples/profile/               a fictional profile layer: the tests use it; start yours from it
profile/                        YOUR profile layer: your own (private) repository, ignored by the engine
bin/                            git-ssh-doctor, gh-identity (~/.local/bin/gh), age-env, dotfiles-healthcheck
local.env.example               the engine's machine-local values (a profile adds its own)
docs/                           guides, module contract, conventions, ADRs
tests/                          tests/run + *.test.sh
```

## Development

```bash
sudo apt install -y shellcheck shfmt make gitleaks ruby-mdl codespell kcov   # once
make hooks                                           # once per clone: pre-commit privacy, secrets, doc links, lint
make check-fast                                      # lint + all but the slow tests (about 30 s): before every push
make check                                           # lint (code, docs) + all tests (about 65 s): must pass before every commit
make coverage                                        # line coverage (kcov), enforced floor
make ci-local                                        # every CI job, locally, in ubuntu:26.04 (docker)
```

Shell style, commit format and the definition of done: [docs/conventions.md](docs/conventions.md).
A new module: [docs/modules.md](docs/modules.md).

## Supported platforms

Ubuntu 26.04 LTS, tested in CI. Other Linux systems with OpenSSH ≥ 9.4, Git ≥ 2.36, zsh 5.9 and tmux ≥ 3.3 should work. macOS is out of scope ([ADR 0010](docs/adr/0010-supported-platforms.md)).
