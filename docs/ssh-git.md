# SSH + Git with per-directory identities

Modules: `ssh`, `git`, `identity`.
Tested on Ubuntu 26.04 LTS (OpenSSH 10.2p1, Git 2.53, gcr 3.41, uutils coreutils 0.10, sudo-rs).

- [Overview](#overview)
- [Set up a new machine](#set-up-a-new-machine)
- [Day to day](#day-to-day)
- [GitHub CLI (gh)](#github-cli-gh)
- [Reading diffs (delta)](#reading-diffs-delta)
- [Git defaults worth knowing](#git-defaults-worth-knowing)
- [Operations](#operations)
- [Optional SSH hosts](#optional-ssh-hosts)
- [Pitfalls](#pitfalls)
- [Troubleshooting](#troubleshooting)
- [Reference](#reference)
- [Appendix: Ubuntu 24.04](#appendix-ubuntu-2404)

## Overview

The **directory** a repository lives in decides everything about who you are in it: commit email, signing key and the SSH key used to push. Everywhere else, the machine's **primary identity** does — the one you chose for this machine — or nobody. You never switch accounts by hand.

### Invariants

The configuration exists to keep these four statements true. `./doctor` checks each of them.

| | Invariant | Mechanism |
|---|---|---|
| **I1** | One directory → one identity, for email **and** SSH key, from one source | `includeIf "gitdir:<dir>/"` (on macOS `gitdir/i:`, as its disk ignores case: ADR 0045) loads the identity file, which sets email, signing key and `core.sshCommand = ssh -P <tag>` |
| **I2** | Outside the identity directories, a repository is the **whole** primary identity or stops; a repository of another identity stops; nothing ever mixes two identities | `primary.gitconfig` in every repository (`includeIf "gitdir:/"`), or none (`PRIMARY_IDENTITY=none`) + `user.useConfigOnly`; guards on the other identities' remotes ([ADR 0048](adr/0048-primary-identity-per-machine.md)); `Host *`: `IdentitiesOnly yes` and `IdentityFile none` (no implicit `~/.ssh/id_*` keys); routes are selected by tag, never by URL or alias |
| **I3** | No key ever leaves this machine | `ForwardAgent no` for every host |
| **I4** | No host key is trusted on first use for the forges | Keys pinned in the repo (`ssh/known_hosts.pinned`); every forge in the registry uses only that file with `StrictHostKeyChecking yes`; no alias of a forge exists, and the doctor fails on one |

### Identities

| Identity | Directory | Tag | Key | Forges |
|---|---|---|---|---|
| `personal` (primary on a personal machine) | `~/Workspace/personal/` | `personal` (its id) | `id_ed25519_personal` | github.com (GitLab: add `forge = gitlab.com` when needed — already pinned) |
| `globex` (Globex Corp) | `~/Workspace/clients/globex/` | `globex` | `id_ed25519_globex` | github.com |

Defined in your profile's `identity/` (`profile/identity/`; a fictional example: [`examples/profile/identity/`](../examples/profile/identity/)) and any other profile layer ([ADR 0026](adr/0026-engine-and-profile-layers.md)). Emails come from `local.env`.

### The machine's primary identity

Each machine chooses, once, which identity it belongs to: `PRIMARY_IDENTITY` in `local.env`, asked by the bootstrap and by `dotfiles identity add`, set with `dotfiles identity primary <id>|none` ([ADR 0048](adr/0048-primary-identity-per-machine.md)).

| Machine | `PRIMARY_IDENTITY` | A repository outside every identity directory (`/tmp`, a tool's own clone, another disk) |
|---|---|---|
| Your own laptop | `personal` | commits, signs and pushes as `personal`; `gh` runs as its account |
| A company's laptop, same profile | `globex` | the same, as `globex`; `personal` keeps its directory |
| Strict | `none` | **cannot commit** (`no email was given and auto-detection is disabled`) and is offered no key |
| Not chosen yet | (unset) | as `none` for commits, while the profile's identity without a tag keeps the plain route; `./install` warns |

The primary identity owns the plain route too: a bare `ssh -T github.com` uses its key.
Outside any repository git gives no identity at all, so a tool that reads it in a client's directory before `git init` (`npm init`, `cargo new`) gets nothing.

**Another identity's repository is still protected.** A **guard** stops a repository whose remote belongs to another identity — an `org` it declares, or its `github` login, in any URL form and any case — when it lies outside that identity's directories: no commit (signing fails with a message saying which identity and where to move it), no key, and neither the primary's name nor its e-mail, even with `--no-gpg-sign`. `gh` refuses there, and the prompt says `blocked: belongs to <id>`. Owners the primary declares too are not guarded.

What a guard cannot see: an organisation the identity does not list (declare every organisation of a client in its identity), a repository with no remote yet, a `pushurl`, and git clients that ignore `includeIf "hasconfig:"` (libgit2, JGit, go-git). The directory stays the rule: clone a client's repositories into its directory.

`dotfiles identity which [path]` tells which identity a repository there commits as, and why; `dotfiles identity list` shows each identity's role.

### What happens on `git clone`

```text
cd ~/Workspace/clients/globex && git clone https://github.com/Globex-Corp/api.git
  │
  │ ~/.config/git/identities.gitconfig: includeIf "gitdir:~/Workspace/clients/globex/" → match
  ▼
~/.config/git/identity/globex.gitconfig
  │ user.email      = $EMAIL_GLOBEX
  │ core.sshCommand = ssh -P globex                         ← tag chosen by DIRECTORY
  │ url."git@github.com:Globex-Corp/".insteadOf = https://github.com/Globex-Corp/
  ▼
ssh -P globex git@github.com …
  │ ~/.ssh/config.d/10-forges.conf
  │   Match host github.com → known_hosts.pinned only    ← no trust on first use
  │ ~/.ssh/config.d/20-identity-globex.conf
  │   Match host github.com tagged globex → IdentityFile id_ed25519_globex
  │ ~/.ssh/config: Host * → IdentitiesOnly yes, IdentityFile none   ← offer ONLY that key
  ▼
gcr-ssh-agent signs with the unlocked key → GitHub: "Hi alice-globex!"
```

The URL does **not** choose the key. An undeclared org, a lower-case org name or a bare `git@github.com:` URL all carry `-P globex` and use the globex key. `insteadOf` is only a convenience that turns pasted `https://` URLs into SSH. There are no `<forge>-<tag>` aliases: an alias would let a remote URL pick a key against the directory, and would bypass the pinned host keys ([ADR 0023](adr/0023-review-hardening.md)).

## Set up a new machine

This section covers SSH and Git. For the whole machine (shell, tmux, health check) follow the [machine guide](guide.md#set-up-a-new-machine), which sends you here for the keys and their registration.

The repo needs SSH to clone, and SSH needs the repo to be configured. Break that cycle in this order:

```text
packages → local.env → keys → clone (HTTPS) → ./install → re-login → register keys → ./doctor → switch remote to SSH
```

### 1. Packages

For SSH and Git alone:

```bash
sudo apt update
sudo apt install -y git openssh-client gh
ssh -V && git --version     # need OpenSSH >= 9.4, Git >= 2.36
```

For the whole machine (shell, tmux, …), use the single package list in the [machine guide](guide.md#2-packages).

Do **not** install `ssh-askpass` ([pitfall P1](#p1-ssh-keygen-swallows-the-passphrase)).

### 2. Keys

Run in a real terminal (GNOME Terminal / Ptyxis), not from an IDE or a script.

```bash
mkdir -p ~/.ssh && chmod 700 ~/.ssh
ssh-keygen -t ed25519 -a 100 -C "<personal email>" -f ~/.ssh/id_ed25519_personal         # passphrase: REQUIRED
ssh-keygen -t ed25519 -a 100 -C "<work email>"     -f ~/.ssh/id_ed25519_globex              # passphrase: REQUIRED
```

Then prove the passphrase was really set — do not trust the success message:

```bash
for k in personal globex; do
  ssh-keygen -y -P "" -f ~/.ssh/id_ed25519_$k >/dev/null 2>&1 && echo "$k: EMPTY — see pitfall P1" || echo "$k: encrypted"
done
```

Passphrase policy ([ADR 0009](adr/0009-passphrase-policy.md), [ADR 0025](adr/0025-passphrase-required-for-every-identity.md)): every identity key **must** have one — each key both pushes and signs. An existing unencrypted key gets one in place, unchanged otherwise: `ssh-keygen -p -a 100 -f ~/.ssh/id_ed25519_personal`.
`-a 100` slows down offline guessing if a key file is ever copied.

### 3. Clone and install

The repo is private and this machine has no registered key yet, so clone over HTTPS with a fine-grained personal access token (read-only, this repo only, 7-day expiry):

```bash
git clone https://github.com/<you>/dotfiles.git ~/Workspace/personal/shared/dotfiles
cd ~/Workspace/personal/shared/dotfiles
cat local.env.example profile/local.env.example | install -D -m 600 /dev/stdin ~/.config/dotfiles/local.env
"${EDITOR:-nano}" ~/.config/dotfiles/local.env     # set real values; placeholders are rejected
./install --dry-run
./install
```

`./install` also disables the redundant `ssh-agent.socket` so that gcr is the only agent ([ADR 0008](adr/0008-gcr-sole-ssh-agent.md)). **Log out and back in** once, then check:

```bash
echo "$SSH_AUTH_SOCK"       # must be /run/user/<uid>/gcr/ssh
```

### 4. Register keys

```bash
cat ~/.ssh/id_ed25519_personal.pub   # → personal GitHub account (+ GitLab, if enabled)
cat ~/.ssh/id_ed25519_globex.pub        # → GitHub alice-globex
```

| Where | What |
|---|---|
| GitHub (each account) | Settings → SSH and GPG keys: add the key **twice** — once as *Authentication Key*, once as *Signing Key*. Without the second, commits show *Unverified*. |
| GitHub (each account) | Enable **Vigilant mode**, so unsigned commits in your name are flagged. |
| GitLab (only if an identity lists `forge = gitlab.com`) | Add the key with usage type **Authentication & Signing**. |

Log `gh` in to every account named by a registry `github` field, once (choose SSH, and skip uploading a key — they are registered above):

```bash
gh auth login --hostname github.com --git-protocol ssh   # repeat per account
./doctor --online                                        # "gh is logged in as …" for each
```

The first use of each key after login opens a GNOME passphrase dialog. If it offers *"Automatically unlock … whenever I'm logged in"*, tick it: the passphrase is then kept in the login keyring. Otherwise unlock once a day with `ssh-add -t 10h ~/.ssh/id_ed25519_personal ~/.ssh/id_ed25519_globex`.

### 5. Verify, then switch the remote to SSH

```bash
./doctor --sign --online     # must end with: doctor: all good
git remote set-url origin git@github.com:<you>/dotfiles.git
make hooks
```

The repo lives under `~/Workspace/personal/`, so it pushes and signs as the personal identity.

`./doctor` proves each identity with a short-lived probe repository, `.dotfiles-doctor.XXXXXX`, created **inside** that identity's directory (`includeIf` only applies there) and removed on exit; `--sign` makes and verifies one signed commit in it, nothing is pushed.

## Day to day

Nothing to do. Clone into the right directory and Git does the rest:

```bash
cd ~/Workspace/clients/globex && git clone https://github.com/Globex-Corp/api.git   # globex identity
cd ~/Workspace/personal        && git clone git@github.com:<you>/x.git            # personal identity
```

After `git pull` in this repo, run `./install` if `./doctor` reports drift.

## GitHub CLI (gh)

`gh` uses the GitHub account of the directory it runs in, like Git uses its identity:

```bash
cd ~/Workspace/clients/globex && gh repo clone Globex-Corp/api   # as alice-globex
cd api && gh pr create                                           # as alice-globex
cd ~/Workspace/personal/x       && gh pr list                    # as alice
```

How it works:

- `~/.local/bin/gh` is a wrapper (`bin/gh-identity`, [ADR 0018](adr/0018-gh-follows-the-directory.md)) ahead of the real gh on `PATH`.
- It finds the directory's identity:
  - inside a repository, from its git config (`dotfiles.github`);
  - elsewhere, from `~/.config/dotfiles/identities.tsv`, where the most specific directory wins.
- It reads that account's token from gh's own store (`gh auth token --user`) and runs the real gh with `GH_TOKEN`, for that one process.
- `gh auth switch` is never used, so terminals do not affect each other and the active account does not matter.

| Situation | gh runs as |
|---|---|
| In an identity directory whose registry entry has `github = <login>` | `<login>`; if gh is not logged in to it, gh **refuses to run** with instructions (never as another account) |
| Outside every identity directory | The primary identity's `github` login ([ADR 0048](adr/0048-primary-identity-per-machine.md)); none, or no `github`: gh's active account, unchanged |
| A repository a guard blocks (another identity's, outside its directories) | gh **refuses to run** |
| Identity without `github` | gh's active account, unchanged |
| `gh auth …` | Unchanged: login, status and switch behave as usual |
| `GH_TOKEN` / `GITHUB_TOKEN` already set, or `GH_HOST` other than github.com | Unchanged |

Each account must be logged in once (step 4 of the setup). To see the decision without running anything: `DOTFILES_GH_EXPLAIN=1 gh pr list`.
After installing gh in an open shell, run `hash -r` (zsh caches `/usr/bin/gh`).

## Reading diffs (delta)

With `git-delta` installed, every paged git output goes through delta (`git/delta.gitconfig`, [ADR 0019](adr/0019-delta-pager.md)):

- `git diff`, `git show`, `git log -p`, `git blame`;
- syntax highlighting and line numbers;
- a light or dark theme chosen from the terminal's background.

```bash
sudo apt install -y git-delta && ./install git
```

| Do | How |
|---|---|
| Next / previous file | `n` / `N` in the pager |
| Side by side | `DELTA_FEATURES=+side-by-side git diff` |
| Quit | `q` (short output is printed without the pager) |
| Plain output once | `git --no-pager diff`, or pipe it: `git diff \| cat` |

`git add -p` keeps working: it uses `delta --color-only`, which keeps one line per diff line (checked by `./doctor git`).
Without delta, the include points at nothing and git pages through `less` as usual — never a broken pager.

## Git defaults worth knowing

`git/config` sets a few defaults that change everyday behaviour:

| Setting | Effect |
|---|---|
| `pull.ff = only` | `git pull` never creates a merge commit: if the branch diverged it stops. Then `git pull --rebase` (or merge on purpose) |
| `commit.gpgsign`, `tag.gpgsign` | Every commit and tag is signed with the identity's SSH key |
| `transfer.fsckObjects` | Fetches refuse corrupt objects; a legacy repo with known-bad objects needs `fetch.fsck.skipList` in that repo, not a global switch-off |
| `rebase.autoStash`, `rebase.updateRefs` | A rebase stashes local changes and moves stacked branches along |
| `push.autoSetupRemote` | The first `git push` of a branch sets its upstream |
| `merge.conflictStyle = zdiff3`, `diff.algorithm = histogram`, `rerere.enabled` | Clearer conflicts and diffs; resolutions are remembered (not staged automatically) |

Machine-only overrides go in `~/.gitconfig`, which is read last.

## Operations

### Add an identity

With questions ([ADR 0036](adr/0036-dotfiles-cli-identity-wizard.md)) — only the name and the e-mail need typing; everything else is derived and can be changed:

```bash
dotfiles identity add
```

It derives the id from the name (in any language: `Công ty Á Châu` → `cong-ty-a-chau`), suggests a directory next to your most recent identity's, fills the commit name and a noreply e-mail from the GitHub account when `gh` is logged in to it, creates the key with a passphrase, writes the file to your own profile layer only after the engine accepts it, runs `./install`, and can add the key to the GitHub account for authentication and signing (`--register`).
While the machine has no primary identity, it also asks whether the new one is it (`--primary` / `--no-primary`).
Every question has a flag, and `--yes` asks nothing (for scripts and company provisioning); `--dry-run` prints the file. `dotfiles identity list` shows every identity with its role and key status.

By hand, the same result:

1. Create the key, with a passphrase (ADR 0025):

   ```bash
   ssh-keygen -t ed25519 -a 100 -C "<email>" -f ~/.ssh/id_ed25519_acme
   ```

2. Add `profile/identity/acme.conf` (or the same file in another profile layer) (git-config syntax, tab-indented):

   ```ini
   [identity]
   	dir = ~/Workspace/clients/acme      ; repeat `dir` for more directories
   	tag = acme                          ; optional: the id when omitted
   	name = <name shown in commits>
   	key = id_ed25519_acme
   	passphrase = required               ; enforced by the doctor
   	forge = github.com                  ; repeat for more forges
   	forge = git.acme.example            ; a self-hosted forge must be pinned first
   	org = Acme-Inc                      ; optional: https URLs of this org → SSH
   [core]                                ; optional: any other git setting for this identity
   	autocrlf = input
   ```

3. If a forge is new, [pin it](#pin-a-forge).
4. `./install` (prompts for `EMAIL_ACME`), register the key ([step 4](#4-register-keys)), then `./doctor --sign --online`.

#### Registry fields

| Field | Required | Repeatable | Meaning |
|---|---|---|---|
| `dir` | yes | yes | Directories whose repositories use this identity (`~/` or absolute). |
| `tag` | no | no | SSH route tag; the id when omitted. Unique. A plain `ssh github.com` (no tag) uses the machine's primary identity ([ADR 0048](adr/0048-primary-identity-per-machine.md)). |
| `name` | yes | no | `user.name` for commits. |
| `key` | yes | no | Key file name in `~/.ssh`: a plain file name, never a path, never an OpenSSH default name. |
| `passphrase` | no | no | Absent or `required`: the doctor fails on an unencrypted key. `optional` is the only way out ([ADR 0035](adr/0035-profile-format-v1.md)). |
| `email` | no | no | The commit e-mail, if the profile is private; `EMAIL_<ID>` in `local.env` wins over it. |
| `forge` | yes | yes | SSH hosts this identity pushes to. Each must have a pinned host key. |
| `org` | no | yes | Organisations/groups (GitLab subgroups as `a/b`) whose `https://` URLs are rewritten to SSH. |
| `github` | no | no | GitHub login that `gh` uses in this identity's directories ([GitHub CLI](#github-cli-gh)). Requires `forge = github.com`. |
| other sections | no | — | Copied into the identity's git config, for its directories only (not into the primary's fallback). `user.*`, `author.*`, `committer.*`, `core.sshCommand`, `credential.*`, `url.*`, `gpg.*`, `include*`, `dotfiles.*` are reserved and rejected. |

The file name is the id: 2–32 characters of `a-z 0-9 -`, starting with a letter, not ending with `-`, not a reserved word (`default`, `none`, `all`, `root`, `profile`, `engine`).
The e-mail comes from `EMAIL_<ID>` in `local.env` (`<ID>` = the id upper-cased, `-` → `_`), else from `email` in the file, else `./install` asks.

#### How identities combine

| Situation | Result |
|---|---|
| Several accounts on the same forge | One tagged identity each; each gets its own route (`Match host <forge> tagged <tag>`), selected by the directory. |
| One account on several forges | Repeat `forge`; one key serves all of them. |
| One identity, several directories | Repeat `dir`. |
| A directory **inside** another identity's directory | The **most specific directory wins**, whatever the file names: includes are ordered by depth. |
| An identity nested inside another's directory (e.g. a catch-all `~/Workspace`) | Every identity sets its own tag, GitHub account (empty when none) and scope, so it never inherits the parent's. |
| The machine's primary identity, and a directory | The directory wins: the primary applies only where no identity directory does. |
| Another identity's repository inside the primary's directory | The directory wins: it commits as the primary. The guard protects only the rest of the machine. |
| The same directory claimed twice | Refused at install. |

The registry is validated before anything is written: unique tags, at most one default, no duplicate directories, no OpenSSH default key names, every forge pinned, no reserved keys in extra settings.

### Pin a forge

`github.com` and `gitlab.com` are pinned by `make refresh-hostkeys`, which needs `curl` and `jq` (`sudo apt install -y curl jq`). For any other forge (self-hosted GitLab, Gitea, Bitbucket…):

1. Get the host key **fingerprint from the forge's administrators or documentation**, over a channel you trust.
2. Scan, compare, and only then append:

   ```bash
   ssh-keyscan -t ed25519 git.acme.example 2>/dev/null | tee /tmp/hk | ssh-keygen -lf -   # compare with step 1
   cat /tmp/hk >> profile/ssh/known_hosts.pinned && rm /tmp/hk
   ```

3. Commit the change (in the profile layer that uses the forge: an organisation's forge belongs in the organisation's profile). `./install` deploys the engine's pins followed by every layer's.

An identity whose forge is not pinned is refused by `./install`; an unpinned host would otherwise fail every connection (`StrictHostKeyChecking yes`).

### A repository outside every identity directory

It commits as the machine's primary identity; with `PRIMARY_IDENTITY=none`, or in a repository a guard blocks, it cannot commit. To give that one repository another identity, attach the **whole** identity file, never just an email:

```bash
git config --local include.path ~/.config/git/identity/<id>.gitconfig
```

It is read after the guards and the primary, so it wins over both. Setting only `user.email` locally would sign and push with another identity's key — a split identity the doctor cannot see.

### Rotate a key

Every 12 months, or immediately on suspicion of compromise.

1. Move the old key aside and create the new one **under the same name**:

   ```bash
   mv ~/.ssh/id_ed25519_globex{,.old} && mv ~/.ssh/id_ed25519_globex.pub{,.old}
   ssh-keygen -t ed25519 -a 100 -C "<email>" -f ~/.ssh/id_ed25519_globex
   ```

2. Keep old signatures verifiable — append the old key, with an end date, to the local history file:

   ```bash
   printf '%s namespaces="git",valid-before="%s" %s\n' "<email>" "$(date +%Y%m%d)" \
     "$(cut -d' ' -f1,2 ~/.ssh/id_ed25519_globex.pub.old)" >> ~/.config/git/allowed_signers.history
   ```

   Git passes each commit's timestamp to `ssh-keygen`, so commits made before that date still verify.
3. `./install`, register the new key (Authentication + Signing), `systemctl --user restart gcr-ssh-agent.service`, then `./doctor --sign --online`.
4. Remove the old **Authentication** key from GitHub. Keep the old **Signing** key there if historic commits must stay *Verified* on the web.
5. `shred -u ~/.ssh/id_ed25519_globex.old ~/.ssh/id_ed25519_globex.pub.old`

`allowed_signers.history` is machine-local and not in the repo. Copy it when you move to a new machine.

### Lost machine, suspected compromise, or machine change

In order of decreasing damage; aim to finish steps 1–2 within ten minutes.

| # | Action | Why first |
|---|---|---|
| 1 | GitHub `alice-globex`: delete the globex key (Authentication **and** Signing) | Stops pushes and forged *Verified* commits to client code |
| 2 | Tell Globex Corp IT | Company process (org audit, other access the machine had) |
| 3 | Personal GitHub and GitLab: delete the keys | Damage limited to personal repos |
| 4 | Review GitHub *Security log* and the org audit log for new pushes and tags | Find what was used |
| 5 | Rebuild with new keys ([Set up a new machine](#set-up-a-new-machine)) | |

A planned **machine change** is steps 1 and 3 for the old machine's keys.

### Offboard an identity

1. Remove the key from the client's GitHub/GitLab account.
2. Append the key to `~/.config/git/allowed_signers.history` with `valid-before=<today>` (see [Rotate a key](#rotate-a-key)).
3. `dotfiles identity remove <id>` does steps 2–3: it keeps the key as a retired signer (`valid-before` now) so commits it signed stay Verified here, removes the identity file and runs `./install`. By hand: delete `profile/identity/<id>.conf` and run `./install`. The generated SSH route and Git identity file are removed (with a backup).
4. `shred -u ~/.ssh/id_ed25519_<id> ~/.ssh/id_ed25519_<id>.pub`
5. Archive or delete `~/Workspace/clients/<id>/` as the contract requires.

## Optional SSH hosts

For machines other than the forges (a team server, a client's or another person's machine), use one of two places:

| Needed on | Put it in | Managed by |
|---|---|---|
| several of your machines | a template `profile/ssh/hosts/<name>.conf.tmpl`, enabled per machine with `SSH_HOSTS` in `local.env` | the repo: `~/.ssh/config.d/40-<name>.conf` |
| this machine only, or must never enter the repo | your own `~/.ssh/config.d/50-<name>.conf` | you; `./install` never touches 50–89 |

Both get the safe defaults of `~/.ssh/config`, and `./doctor` checks every host:

- no agent forwarding, `IdentitiesOnly`;
- a verified host key;
- exactly one existing key.

Templates that would weaken the defaults, or contain a real hostname, are refused at install.

How to, with a checklist for organisations and other people's machines (one key per party, out-of-band host key check, `ProxyJump` instead of agent forwarding, offboarding): [docs/ssh-hosts.md](ssh-hosts.md). The repo ships no host today.

## Pitfalls

All of these are **silent**: no error message points at the cause.

### P1. `ssh-keygen` swallows the passphrase

With a display (`DISPLAY`/`WAYLAND_DISPLAY`) and a non-TTY stdin, `ssh-keygen` calls the compiled-in askpass `/usr/bin/ssh-askpass` (package `ssh-askpass`, not installed). The call fails, the passphrase becomes empty — and it still prints success. Set passphrases in a real terminal, or:

```bash
ssh-keygen -p -P "" -N "$(systemd-ask-password 'New passphrase:')" -f ~/.ssh/id_ed25519_globex
```

Always verify with `ssh-keygen -y -P "" -f <key>` (must fail). The fingerprint does not change, so nothing needs re-registering. Afterwards: `systemctl --user restart gcr-ssh-agent.service`.

### P2. `ssh-add -l` lists keys that are not unlocked

gcr advertises every `~/.ssh/*.pub` it finds. To see what is really unlocked:

```bash
SSH_AUTH_SOCK=$XDG_RUNTIME_DIR/gcr/.ssh ssh-add -l
```

This is also why `IdentitiesOnly yes` must apply to every host.

### P3. `SSH_AUTH_SOCK` changes between logins

Ubuntu enables `gcr-ssh-agent.socket` **and** `ssh-agent.socket`; both set `SSH_AUTH_SOCK` with `systemctl --user set-environment`, and the last one wins. Symptom: Git asks for the passphrase on some days and not others. `./install` masks `ssh-agent.socket`; undo with `systemctl --user unmask ssh-agent.socket && systemctl --user enable --now ssh-agent.socket`.

### P4. A symlinked `~/.ssh/config` is refused

With umask 002 the checkout is group-writable (`664`). OpenSSH follows the symlink, sees a group-writable file and refuses it ("Bad owner or permissions"). That is why `~/.ssh/*` are **rendered** copies with mode 600 ([ADR 0006](adr/0006-render-ssh-files.md)).

### P5. `git config --global` does not show the dotfiles config

Once `~/.gitconfig` exists, `git config --global` reads **only** that file and ignores `~/.config/git/config` (Git 2.53). Git itself still reads both. Inspect the effective config with:

```bash
git config --list --show-origin     # run outside a repository
```

`~/.gitconfig` must exist anyway: without it, `git config --global` (and tools like `gh auth setup-git`) would write into the tracked file.

### P6. `ControlMaster` on forges leaks identities

`%C` hashes local host, `HostName`, port and user — not the tag. `ssh github.com` and `ssh -P globex github.com` share all four, so they would share one multiplexed connection, authenticated with whichever key opened it. Multiplex only non-forge hosts.

### P7. `insteadOf` is case-sensitive

`https://github.com/globex-corp/x` does not match `https://github.com/Globex-Corp/`. With tag routing this cannot leak a key; it only means HTTPS fetch asks for credentials instead of switching to SSH.

### P8. `includeIf` without a trailing slash matches nothing

`gitdir:~/dir/` means `~/dir/**`. Without the slash, the pattern is compared with the `.git` path itself, so no repository inside matches. The generator always adds the slash; the doctor fails on a hand-written one.

## Known limitations

| Limitation | Why | Workaround |
|---|---|---|
| Editor GitHub extensions (VS Code, JetBrains) do not follow the directory. | They keep their own login, outside git config and `gh`. | Sign the editor in to the account of the workspace you open. (`gh` itself follows the directory: [GitHub CLI](#github-cli-gh).) |
| HTTPS-only forges or enforced SSO with tokens | The design routes identities through SSH keys. | Per-identity extras can hold `credential.<url>.username`-style settings only if `credential.*` is unreserved — deliberately not supported today. |
| `ssh.github.com:443` (SSH over HTTPS port) | Different host name and known_hosts entry. | Add it as a separate `forge` and pin `[ssh.github.com]:443`. |
| A sub-module whose remote belongs to another account | It is fetched with the directory's identity. | Clone it into that account's directory, or accept the (visible) authentication failure. |

## Troubleshooting

Start with `./doctor`: the first FAIL is usually the cause.

| Symptom | Look at |
|---|---|
| `Permission denied (publickey)` | `ssh -v [-P <tag>] -T <host> 2>&1 \| grep -E 'Offering\|Will attempt'`. No line = no route matched (wrong tag? alias not declared?). Right key but refused = not registered on the forge. |
| Git asks for the passphrase all the time | `echo $SSH_AUTH_SOCK` must point at `…/gcr/ssh` ([P3](#p3-ssh_auth_sock-changes-between-logins)). |
| `no email was given and auto-detection is disabled` | The repo is outside every identity directory and the machine has no primary identity (`dotfiles identity primary`). |
| `Couldn't load public key /dotfiles-blocked/…belongs-to-identity-<id>…` | A guard: the repository's remote belongs to `<id>` and it is outside `<id>`'s directories. Move it there, or attach that identity (above). `dotfiles identity which` explains. |
| HTTPS clone asks for a password under `clients/globex` | URL did not match `insteadOf` (case? [P7](#p7-insteadof-is-case-sensitive)). Clone with `git@github.com:…`; it still goes through `-P globex`. |
| Commit shows *Unverified* on GitHub | Key not added a second time as **Signing Key**, or commit email ≠ an email of that account. |
| `No principal matched` | `allowed_signers` is stale (`./install`); for old commits check `allowed_signers.history`. |
| `Host key verification failed` (forge) | The forge rotated a key: `make refresh-hostkeys`, review the diff, commit, `./install`. Never delete the line and type `yes`. |
| `Bad configuration option: tag` | OpenSSH older than 9.4 — [appendix](#appendix-ubuntu-2404). |
| `./doctor` reports drift | A deployed file differs from the repo: `./install --dry-run` shows which; `./install` restores it (with a backup). |
| Passphrase set but key still unencrypted | [P1](#p1-ssh-keygen-swallows-the-passphrase). |

## Reference

### Generated files

| File | Kind | Source |
|---|---|---|
| `~/.ssh/config` | rendered, 600 | `ssh/config.tmpl` |
| `~/.ssh/known_hosts.pinned` | copy, 644 | `ssh/known_hosts.pinned` (`make refresh-hostkeys`) |
| `~/.ssh/config.d/40-<host>.conf` | rendered, 600, **only for hosts in `SSH_HOSTS`**; any other `40-*` is removed | `profile/ssh/hosts/<host>.conf.tmpl` + `local.env` |
| `~/.ssh/config.d/50-*.conf` … `89-*` | **yours**, never touched by `./install`, checked by `./doctor` | written by hand |
| `~/.ssh/config.d/10-forges.conf` | generated, 600 | every `forge` in the registry → pinned host keys only |
| `~/.ssh/config.d/20-identity-<id>.conf` | generated, 600 | `profile/identity/<id>.conf` |
| `~/.config/git/config`, `~/.config/git/ignore` | symlink | `git/config`, `git/ignore` |
| `~/.config/git/delta.gitconfig` | symlink, **only while delta is installed** | `git/delta.gitconfig` |
| `~/.gitconfig` | created once, never touched again | machine-local layer, untracked |
| `~/.config/git/identities.gitconfig` | generated | the primary identity (`includeIf "gitdir:/"`), the guards (`includeIf "hasconfig:remote.*.url:…"`), then `includeIf` per directory, ordered by depth |
| `~/.config/git/primary.gitconfig` | generated, **only with a primary identity** | its name, e-mail, signing key, tag, account and push rewrites |
| `~/.config/git/guard/<id>.gitconfig` | generated, **only with a primary identity** | per other identity with an `org` or `github`: what a repository of it outside its directories gets |
| `~/.config/git/identity/<id>.gitconfig` | generated | registry + `EMAIL_<ID>`; also `dotfiles.identity` (shown by the prompt) and `dotfiles.github` (used by gh) |
| `~/.config/git/allowed_signers` | generated | registry + `~/.ssh/<key>.pub` + `allowed_signers.history` |
| `~/.local/bin/dotfiles` | symlink | `bin/dotfiles` (`dotfiles doctor identity` runs `identity/doctor`) |
| `~/.local/bin/gh` | symlink, **only while a real gh is installed** | `bin/gh-identity` |
| `~/.config/dotfiles/identities.tsv` | generated | registry: directory → identity → GitHub login, for tools outside a repository; `/` for the primary identity |
| `~/.local/state/dotfiles/backup/<time>-<pid>/` | backups | anything `./install` replaced |

### SSH routing matrix

| ssh invocation | Key offered | Why |
|---|---|---|
| `ssh github.com` | `personal` | plain route: real forge name, no tag — the machine's primary identity (`none`: no key) |
| `ssh -P personal github.com` (Git under `personal/` or as the primary) | `personal` | `Match host github.com tagged personal` |
| `ssh -P dotfiles.blocked github.com` (a guarded repository) | **none** | no identity can have that tag |
| `ssh -P globex github.com` (Git under `clients/globex/`) | `globex` | `Match host github.com tagged globex` |
| `ssh github.com-globex` | **none** (no such host) | there are no forge aliases ([ADR 0023](adr/0023-review-hardening.md)) |
| `ssh -P globex gitlab.com`, `ssh gitlab.com` | **none** | no identity routes GitLab yet → stops |
| `ssh -P typo github.com` | **none** | no route; `IdentityFile none` stops OpenSSH's default `~/.ssh/id_*` even if such files exist |
| new alias with `HostName github.com`, nothing else | **none** | `originalhost` does not match; `IdentitiesOnly` blocks agent keys; `./doctor` fails it as an unpinned forge alias |

### Outside the identity directories (measured, Git 2.53)

| Situation | Result |
|---|---|
| `git commit` outside every identity directory | as the primary identity; with `PRIMARY_IDENTITY=none`, refused — even with `$EMAIL` set |
| `git commit` in a repository a guard blocks | refused (signing fails); `--no-gpg-sign` records a `blocked.invalid` author, never the primary |
| `git config user.email` outside any repository | nothing, whatever the primary identity |
| `git stash` outside every identity directory | works |
| `git worktree add /tmp/x` from a repo under `clients/globex/` | keeps the globex identity (the worktree's gitdir lives in the main repo) |

## Appendix: Ubuntu 24.04

Ubuntu 24.04 ships OpenSSH 9.6, which has `Tag` / `Match tagged` (9.4+), the only OpenSSH feature the identity routing needs, and Git 2.43. It should work; it is not tested.
