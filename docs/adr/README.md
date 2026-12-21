# Architecture decision records

| # | Decision | Status |
|---|---|---|
| [0001](0001-bash-installer.md) | A small bash installer instead of stow or chezmoi | Accepted |
| [0002](0002-module-boundaries.md) | Modules `ssh`, `git`, `identity`; identities in a registry | Accepted |
| [0003](0003-tag-based-ssh-key-routing.md) | Choose SSH keys by tag, never by URL | Accepted |
| [0004](0004-fail-closed-git-identity.md) | No global Git identity; `~/.gitconfig` is the local layer | Superseded by 0048 |
| [0005](0005-machine-local-data.md) | Machine-local data outside the repo (`local.env`) | Accepted |
| [0006](0006-render-ssh-files.md) | Render `~/.ssh` files, never symlink them | Accepted |
| [0007](0007-pinned-forge-host-keys.md) | Pin forge host keys in the repo | Accepted |
| [0008](0008-gcr-sole-ssh-agent.md) | gcr is the only SSH agent on the desktop | Accepted |
| [0009](0009-passphrase-policy.md) | Passphrase policy P1 | Accepted |
| [0010](0010-supported-platforms.md) | Linux only; Ubuntu 26.04 is the tested target | Accepted |
| [0011](0011-layered-testing.md) | Layered tests, including mutation and real-HOME e2e | Accepted |
| [0012](0012-opt-in-machine-features.md) | Machine-specific features are opt-in via `local.env` | Accepted |
| [0013](0013-multi-account-semantics.md) | Multi-account semantics: most specific directory wins, forges from the registry | Accepted |
| [0014](0014-zsh-local-layer.md) | Zsh: shared config in the repo, a managed block in a local `~/.zshrc` | Accepted |
| [0015](0015-node-version-per-directory.md) | Node version per directory, without loading nvm | Accepted |
| [0016](0016-prompt-design.md) | Prompt: any font, theme colours, the repo's identity | Accepted |
| [0017](0017-tmux.md) | tmux: plugin-free config, Ctrl-Space prefix, sessions per project | Accepted |
| [0018](0018-gh-follows-the-directory.md) | gh uses the directory's GitHub account, through a token per process | Accepted |
| [0019](0019-delta-pager.md) | delta is the git pager only while it is installed | Accepted |
| [0020](0020-remove-company-mac.md) | Remove the company Mac host; require OpenSSH 9.4 | Accepted |
| [0021](0021-ssh-hosts.md) | SSH hosts: repo templates and machine-local files, both linted and checked | Accepted |
| [0022](0022-monthly-health-check.md) | A monthly health check: systemd user timer, notify only on problems | Accepted |
| [0023](0023-review-hardening.md) | Review hardening: no forge aliases, no implicit keys, stricter boundaries | Accepted |
| [0024](0024-second-review-hardening.md) | Second review: confined backups, escaped generated config, stricter inputs | Accepted |
| [0025](0025-passphrase-required-for-every-identity.md) | Every git identity key requires a passphrase | Accepted |
| [0026](0026-engine-and-profile-layers.md) | Engine and profile layers: the data lives in profile layers that add to each other | Accepted |
| [0027](0027-secrets-age-direnv.md) | Secrets: age-encrypted dotenv files, loaded by direnv | Accepted |
| [0028](0028-doctor-json-report.md) | A machine-readable doctor report (`--json`), kept by the health check | Accepted |
| [0029](0029-quality-foundation.md) | Quality foundation: parallel tests, attributable leaks, mutants with reasons, one validator, docs lint, coverage floor | Accepted |
| [0030](0030-agents.md) | AI agents: one source of rules, secrets denied, no attribution | Accepted |
| [0031](0031-public-engine-private-profile.md) | A public engine, a private profile, a fictional example profile | Accepted |
| [0032](0032-versioning-and-releases.md) | Versioning and releases: a SemVer contract, released often, mostly as patches | Accepted |
| [0033](0033-restart-at-0.1.0.md) | Restart the public versions at 0.1.0; 0.y.z while the contract settles | Accepted |
| [0034](0034-ci-cd.md) | CI/CD: parallel jobs, one required check, verified and attested releases | Accepted |
| [0035](0035-profile-format-v1.md) | Profile format, schema 1: ids, passphrase by default, e-mail, profile.conf | Accepted |
| [0036](0036-dotfiles-cli-identity-wizard.md) | The `dotfiles` command and the identity wizard | Accepted |
| [0037](0037-bootstrap.md) | A new machine in one command: a verifying, resumable bootstrap | Accepted |
| [0038](0038-headless-machines.md) | Headless machines: detect, do not configure | Accepted |
| [0039](0039-portability-seams.md) | Portability seams for macOS | Accepted |
| [0040](0040-profile-shell-code.md) | Your shell, tmux and git aliases in your profile | Accepted |
| [0041](0041-dotfiles-update.md) | `dotfiles update`: only to a verified release | Accepted |
| [0042](0042-portability-seams-corrections.md) | Portability seams: what the first audit missed | Accepted |
| [0043](0043-macos.md) | macOS: experimental until a person has used it | Accepted |
| [0044](0044-release-numbers-never-reused.md) | A release number is never reused | Accepted |
| [0045](0045-case-insensitive-identity-directories.md) | Identity directories on a disk that ignores case | Accepted |
| [0046](0046-macos-modules.md) | macOS: the modules, ported | Accepted |
| [0047](0047-one-command.md) | One command: `dotfiles` | Accepted |
| [0048](0048-primary-identity-per-machine.md) | A primary identity per machine, with a guard for other identities' repositories | Accepted |

New ADR: copy [0000-template.md](0000-template.md). See [conventions](../conventions.md#decisions-adrs).

Measurements cited as evidence were taken on Ubuntu 26.04 (OpenSSH 10.2p1, Git 2.53.0, zsh 5.9, starship 1.22.1, tmux 3.6a, gh 2.46, delta 0.18.2) in December 2026, in isolated `$HOME`s.
