# Machine guide

How to set up a machine from this repo, work with it day to day, change it, and keep it healthy. Each section links to the module guide that holds the details:

| Guide | Covers |
|---|---|
| [ssh-git.md](ssh-git.md) | SSH, Git, identities, commit signing, `gh`, delta, extra SSH hosts |
| [zsh.md](zsh.md) | The shell, Node per directory, CLI tools, the prompt |
| [tmux.md](tmux.md) | tmux, sessions per project |
| [healthcheck.md](healthcheck.md) | The monthly check |

## Contents

- [The model in one page](#the-model-in-one-page)
- [Set up a new machine](#set-up-a-new-machine)
- [Day to day](#day-to-day)
- [What is yours on each machine](#what-is-yours-on-each-machine)
- [Change something](#change-something)
- [Keep it healthy](#keep-it-healthy)
- [When something is wrong](#when-something-is-wrong)

## The model in one page

**The directory decides who you are.**
Everything that acts on your behalf follows the directory you are in:

| Under | Git commits as | Pushes and signs with | `gh` runs as | Prompt shows |
|---|---|---|---|---|
| `~/Workspace/personal/` | personal e-mail | `id_ed25519_personal` | `alice` | `as personal` |
| `~/Workspace/clients/globex/` | Globex Corp e-mail | `id_ed25519_globex` | `alice-globex` | `as globex` |
| anywhere else, on a machine whose primary identity is `personal` | personal e-mail | `id_ed25519_personal` | `alice` | `as personal*` |
| anywhere else, with `PRIMARY_IDENTITY=none` | **nothing**: commits are refused | no key | gh's active account | `no identity` (red) |
| a Globex repository outside `clients/globex/` | **nothing**: a guard refuses the commit | no key | refused | `blocked: belongs to globex` (red) |

Each machine chooses its **primary identity** once — yours on your laptop, the company's on a company laptop — with `dotfiles identity primary <id>|none` ([ADR 0048](adr/0048-primary-identity-per-machine.md)). The other identities never leave their directories.

One registry file per identity (`profile/identity/<id>.conf`) declares all of this; adding an account is adding a file ([ssh-git.md](ssh-git.md#add-an-identity)).

**The repo is the shared truth; each machine keeps a small local layer.**
`./install` makes `$HOME` match the repo, and `./doctor` proves that the result behaves as designed.
Machine-specific values (e-mails, hostnames) live in `~/.config/dotfiles/local.env`, never in the repo.

**Three commands:**

```bash
./install            # make this machine match the repo (idempotent; --dry-run to preview)
./doctor             # drift + every module's invariants (--online, --sign for more)
make check           # before every commit: lint + all tests
```

## Set up a new machine

Ubuntu 26.04, a user account, and a desktop session.

### In one command

```bash
bash <(curl -fsSL https://github.com/hoangthaininh/dotfiles/releases/latest/download/bootstrap)
```

It asks which profile to use — your existing private one (`owner/repo`, cloned with `gh`), a `new` one made with questions, or the fictional `example` to try — then installs the packages (the only `sudo`), clones **the latest release after verifying its tag signature** against the release keys it carries, sets up your profile, creates each identity's key with a passphrase, runs `./install`, offers to register the keys on GitHub and to make zsh your login shell, and runs the doctor.
It lists at the end what only you can do (log out and back in; Vigilant mode on GitHub).
If something fails, run the same command again: finished steps are skipped.
Options: `--help`; for an unattended machine, `--yes --profile <owner/repo> [--register]`. Design: [ADR 0037](adr/0037-bootstrap.md).

On a machine that is set up already, the bootstrap refuses to install a second engine (it would take over every link): update with `cd <engine> && git pull --ff-only && ./install`, or re-run it with `--dir <engine>`.

On a server or in a container, the bootstrap detects that there is no graphical session and leaves out the packages only a desktop uses (the clipboard, notifications); it prints what it detected, and `--headless` or `--desktop` overrides it (over `ssh -X`, a server looks like a desktop: pass `--headless`) ([ADR 0038](adr/0038-headless-machines.md)). By hand: `sudo apt install -y $(./install --deps --headless)`.

### By hand

The steps the bootstrap automates, for when you want to see or change each one:

```text
clone the engine → packages → your profile → keys → local.env → ./install → log out/in → register keys, gh login → ./doctor → remotes to SSH
```

### 1. Clone the engine

The engine is public: clone it over HTTPS, no key needed yet. Put it inside your personal identity's directory, so that its own commits use that identity.

```bash
sudo apt update && sudo apt install -y git
git clone https://github.com/hoangthaininh/dotfiles.git ~/Workspace/personal/shared/dotfiles
cd ~/Workspace/personal/shared/dotfiles
```

### 2. Packages

Every module declares its apt packages; this installs all of them, and the shell:

```bash
sudo apt install -y make $(./install --deps)   # make: for make hooks / make check
chsh -s /usr/bin/zsh                           # takes effect at the next login
```

`./install --list` shows which module needs what. Do **not** install `ssh-askpass` ([why](ssh-git.md#p1-ssh-keygen-swallows-the-passphrase)).

### 3. Your profile

Your identities, hosts and preferences live in **your own profile repository**, cloned into `profile/` (the engine ignores that directory; [ADR 0031](adr/0031-public-engine-private-profile.md)). Keep it private.

```bash
# an existing profile (private): log gh in once, then clone it
gh auth login --hostname github.com --git-protocol https
gh repo clone <you>/dotfiles-profile profile

# or a new one, from the fictional example: edit every file, then make it a private repository
cp -a examples/profile profile
```

Without `profile/`, `./install` stops and says so. To try the engine first, run it with `PROFILE_PATH=examples/profile` in a throwaway `$HOME`, as the tests do.

### 4. Keys

One SSH key per identity, created in a real terminal (Ptyxis), every key with a passphrase: [ssh-git.md § Keys](ssh-git.md#2-keys).

### 5. Local values and install

```bash
cat local.env.example profile/local.env.example | install -D -m 600 /dev/stdin ~/.config/dotfiles/local.env
"${EDITOR:-nano}" ~/.config/dotfiles/local.env    # real e-mails; placeholders are rejected
./install --dry-run
./install
```

Run it as yourself, never with `sudo` (it refuses to run as root). `./install`:

- backs up every file it replaces to `~/.local/state/dotfiles/backup/<time>-<pid>/` (the newest 20 runs are kept) and prints the `./restore <run>` that undoes it;
- keeps an existing `~/.zshrc` below its managed block and tells you what to remove ([zsh.md](zsh.md#migrate-an-existing-zshrc));
- makes gcr the only SSH agent;
- enables the monthly health check.

### 6. Log out and back in

This picks up the SSH agent and zsh as the login shell. Then check:

```bash
echo "$SHELL $SSH_AUTH_SOCK"     # /usr/bin/zsh /run/user/<uid>/gcr/ssh
```

### 7. Register keys, log in gh

Add each public key to its GitHub account, **twice**: as an Authentication key and as a Signing key. Enable Vigilant mode. Then log `gh` in to each account once: [ssh-git.md § Register keys](ssh-git.md#4-register-keys).

### 8. Verify, switch to SSH

```bash
./doctor --sign --online                                   # every "Result:" line: 0 FAIL, 0 WARN
git -C profile remote set-url origin git@github.com:<you>/dotfiles-profile.git
make hooks                                                 # only if you will change the engine
```

The machine is done. (`gh` keeps its login; the profile now fetches over SSH with your key.)

## Day to day

| Task | How |
|---|---|
| Work on a company repository | `cd ~/Workspace/clients/globex && gh repo clone Globex-Corp/<repo>`. The clone, its commits, pushes and `gh` all use the company account. Clone anywhere under that directory |
| Work on a personal repository | The same under `~/Workspace/personal/` |
| Open a project in tmux | `tp` (pick with fzf), or `tp <dir>`. It opens the project's session, or returns to it. Inside tmux: prefix `f` ([tmux.md](tmux.md#projects-tmux-project)) |
| Jump to a directory | `z <part of the name>` ([zsh.md](zsh.md#daily-use)) |
| Find a command you ran | Ctrl-R (fuzzy), or type its start and press ↑ |
| The right Node version | Automatic: from the nearest `.nvmrc` / `.node-version`, else nvm's default ([zsh.md](zsh.md#node-per-directory)) |
| Per-project environment variables, tokens | `.envrc` in the project, `direnv allow` once. Never in shell files; secret-looking commands are kept out of history |
| Read a diff | `git diff` / `git log -p` go through delta: `n` / `N` between files ([ssh-git.md](ssh-git.md#reading-diffs-delta)) |
| Copy from tmux | Select with the mouse; it lands in the desktop clipboard |
| Check before committing | The prompt says `as personal` / `as globex` (`as personal*`: the machine's primary identity, outside every identity directory); red `no identity` or `blocked` means the commit will be refused. `dotfiles identity which` explains |

## What is yours on each machine

These files belong to the machine. `./install` creates them once, or leaves them alone entirely, and never overwrites them:

| File | For | Loaded |
|---|---|---|
| `~/.config/dotfiles/local.env` | E-mails, enabled SSH hosts and their values | By `./install` (parsed, never executed; must be yours and not writable by others; names the repo does not use are ignored, with a warning) |
| `~/.gitconfig` | Machine-only git settings; `git config --global` writes here | After the shared git config, so it wins. Never set `user.email` in it |
| `~/.config/git/allowed_signers.history` | Retired signing keys, so old signatures stay *Verified* after a rotation ([ssh-git.md](ssh-git.md#rotate-a-key)) | Appended to `allowed_signers` by `./install` |
| `~/.zshrc`, `~/.zshenv`, **below** the managed block | Machine-only shell lines; installers append here | After the shared shell config |
| `~/.config/tmux/local.conf` | Machine-only tmux settings | Last, so it wins |
| `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, **below** the managed block | Notes for AI agents on this machine; the agents add here too | After the machine-wide rules |
| `~/.claude/settings.json`, every key the repo does not set | Your Claude Code settings (theme, model, your own permission rules) | Merged: the repo adds its deny rules and attribution setting, keeps everything else |
| `~/.ssh/config.d/50-*.conf` … `89-*` | Hosts only this machine needs, or that must never enter the repo | Before the safe defaults, and checked by `./doctor` ([docs/ssh-hosts.md](ssh-hosts.md)) |

Everything else under `~/.config/{git,zsh,tmux}`, `~/.config/starship.toml`, `~/.ssh/config` and `~/.ssh/config.d/{10,20,40}-*` is the repo's (generated or linked). Edit it in the repo, then run `./install`.

## Change something

| Change | Where | Then |
|---|---|---|
| A new account / client | `profile/identity/<id>.conf` + its key + `EMAIL_<ID>` ([guide](ssh-git.md#add-an-identity)) | `./install`, register the key, `./doctor --sign --online` |
| A server or someone else's machine | A template in `profile/ssh/hosts/` or your own `config.d/50-*.conf` ([guide](ssh-hosts.md)) | `./install`, `./doctor` |
| A shell setting, alias, tool | `zsh/config/rc.d/` ([guide](zsh.md#change-the-configuration)) | A new shell |
| A tmux setting | `tmux/tmux.conf` ([guide](tmux.md#change-the-configuration)) | prefix `r` |
| The prompt | `starship/starship.toml` (no Nerd Font glyphs, ANSI palette) | A new prompt |
| A new tool or module | A module directory ([docs/modules.md](modules.md)) | `make check`, an ADR for every non-obvious decision |

Every change goes through `make check`; [conventions](conventions.md) has the definition of done.

## Keep it healthy

| When | Do |
|---|---|
| A new release (`./doctor --online` says so) | `dotfiles update`: the latest verified release, then install and doctor ([ADR 0041](adr/0041-dotfiles-update.md)) |
| After `git pull` in a development checkout | `./install`, then `./doctor` |
| A desktop notification "dotfiles doctor: N FAIL…" | `./doctor` in the repo and follow its messages; the full report is `~/.local/state/dotfiles/healthcheck/last.log` ([healthcheck.md](healthcheck.md)) |
| After installing or removing a package a module uses | `./install`: delta, the gh wrapper and the `fd`/`bat` names follow what is installed |
| Rotating a key, a lost machine, leaving a client | [ssh-git.md § Operations](ssh-git.md#operations) |
| Undo an install | `./restore --list`, then `./restore -n <run>` and `./restore <run>`: puts back every file that run replaced (what is there now is backed up first). `./install` prunes runs beyond the newest 20 (`DOTFILES_BACKUP_KEEP`) |

## When something is wrong

Start with `./doctor`: every FAIL names what is wrong and the command that fixes it. Then:

| Area | Troubleshooting |
|---|---|
| SSH, Git, identities, `gh`, signing | [ssh-git.md § Troubleshooting](ssh-git.md#troubleshooting) and [pitfalls](ssh-git.md#pitfalls) |
| The shell, Node, the prompt | [zsh.md § Troubleshooting](zsh.md#troubleshooting) |
| tmux | [tmux.md § Troubleshooting](tmux.md#troubleshooting) |
| The monthly check | [healthcheck.md](healthcheck.md) |
| Why something is the way it is | [Architecture decision records](adr/README.md) |
