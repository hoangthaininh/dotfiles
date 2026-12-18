# Acceptance test of a new machine

CI runs the bootstrap end to end on every change, but not the steps that need a person: the `sudo` password, the GitHub login in a browser, the key passphrases, registering keys on real GitHub accounts, changing the login shell.
This test runs them by hand, with your real profile, as a **new local user**: an empty home, no keys, no logins — a new machine as far as dotfiles can tell — while your own user, keys and engine stay untouched.
Run it before a milestone release (1.0.0), and after a change to the bootstrap's interactive steps.

It touches your real GitHub accounts (a login, and the test user's keys): [Clean up](#clean-up) removes the keys.

## Contents

- [1. Create the test user](#1-create-the-test-user)
- [2. A dry run](#2-a-dry-run)
- [3. The real run, interrupted once](#3-the-real-run-interrupted-once)
- [4. Every identity, for real](#4-every-identity-for-real)
- [5. The identity rules, by hand](#5-the-identity-rules-by-hand)
- [6. A second bootstrap](#6-a-second-bootstrap)
- [Clean up](#clean-up)
- [On a server (headless)](#on-a-server-headless)
- [Report](#report)

## 1. Create the test user

As yourself:

```bash
sudo adduser dotfiles-test            # choose a password: sudo and chsh will ask for it
sudo usermod -aG sudo dotfiles-test
```

Log out, and log in as `dotfiles-test` from the login screen (a desktop session: gcr, the clipboard and notifications are part of the test).
Open a terminal. Everything up to [Clean up](#clean-up) runs as `dotfiles-test`.

## 2. A dry run

```bash
bash <(curl -fsSL https://github.com/hoangthaininh/dotfiles/releases/latest/download/bootstrap) \
  --dry-run --profile <you>/<your-profile-repo> --dir ~/Workspace/personal/dotfiles
```

| Expect | Means |
|---|---|
| `machine: desktop (detected; …)` | Detection works on a desktop |
| The list of steps, and nothing created: `ls ~/Workspace` fails | `--dry-run` changes nothing |
| No `WARNING: test override` line | No test hook is set |

## 3. The real run, interrupted once

Run the same command without `--dry-run`.
When it asks for the **first passphrase**, press Ctrl-C.
Then run the same command again.

| Expect | Means |
|---|---|
| Your password asked by `sudo` | Packages: the only step that uses `sudo` |
| `engine: vX.Y.Z (signature verified)` | Only a signed release runs |
| The browser opens for the GitHub login: log in as the account that owns your profile repository | The private profile is cloned |
| On the second run: `Packages…: done before`, `Engine…: done before`, `Your profile: done before` | Resumable |
| A passphrase asked twice per identity key | Keys are created with a passphrase |
| Each identity's e-mail asked, unless your profile holds it | `./install` asks for missing values |
| `Add the key of '<id>' to GitHub account <login>?` — answer **y** for the account `gh` is logged in to | Registration; for another account it lists the command instead |
| Your password asked by `chsh` | The login shell becomes zsh |
| `doctor: all good`, or warnings only | Installed as designed |

## 4. Every identity, for real

For each further GitHub account of your profile:

```bash
gh auth login --hostname github.com --git-protocol https --web   # as that account
dotfiles identity register <id>
```

Log out and back in (the SSH agent and the login shell), then:

```bash
cd ~/Workspace/personal/dotfiles && ./doctor --online --sign   # each key unlocks once, in a GNOME dialog
```

| Expect | Means |
|---|---|
| `SSH_AUTH_SOCK → gcr`; `copies go to the clipboard (wl-copy)` | Desktop invariants |
| `PASS signed + verified commit` for every identity | Signing works |
| `PASS <id> @ github.com → Hi <login>` for every identity, each with its own login | Each directory authenticates as its own account |
| `PASS gh is logged in as <login>` for every account | `gh` follows the directory |
| `systemctl --user list-timers dotfiles-healthcheck.timer` shows the next run | The monthly check is on |
| `doctor: all good` | This machine behaves like your usual one |

## 5. The identity rules, by hand

```bash
mkdir -p /tmp/outside-$USER && cd "$_" && git init -q && git commit --allow-empty -m x
# expect: refused — no identity outside the identity directories
mkdir -p ~/Workspace/clients/<client>/demo && cd "$_" && git init -q && git commit --allow-empty -m x && git log -1 --format='%G? %ae'
# expect: G and the client's e-mail
```

## 6. A second bootstrap

```bash
bash <(curl -fsSL https://github.com/hoangthaininh/dotfiles/releases/latest/download/bootstrap) --profile <you>/<your-profile-repo>
```

Expect `dotfiles is already installed on this machine, from /home/dotfiles-test/Workspace/personal/dotfiles`, the update command, and nothing under `~/.local/share/dotfiles`.

## Clean up

Still as `dotfiles-test`, print the fingerprints of its keys:

```bash
for k in ~/.ssh/id_ed25519_*.pub; do ssh-keygen -lf "$k"; done
```

On GitHub, for **each** account you registered a key to, open Settings → SSH and GPG keys and delete the keys whose `SHA256:…` fingerprint is in that list: an authentication key and a signing key per identity.
Match the **fingerprint**, not the title: the title is `<host name> <id>`, the same as your usual user's keys on this machine.

Log out, log in as yourself, and remove the user with its home (its keys, logins, `local.env` and timer go with it):

```bash
sudo deluser --remove-home dotfiles-test
```

`gh`'s login for the test user is gone with its home; its token stays listed under Settings → Applications → Authorized OAuth Apps → GitHub CLI, shared with your other machines' logins: leave it.

## On a server (headless)

To test a machine without a graphical session, run the same steps in a virtual machine:

```bash
sudo snap install multipass
multipass launch 26.04 --name dotfiles-test --cpus 2 --memory 4G --disk 20G   # multipass find: the releases available
multipass shell dotfiles-test
```

The differences: `machine: headless (detected: …)`; no `wl-clipboard` or `libnotify-bin` installed; `gh auth login` prints a one-time code to enter at `https://github.com/login/device` on your computer; the user `ubuntu` has no password, so `chsh` is left to you (`sudo chsh -s /usr/bin/zsh ubuntu`); there is no gcr, so start an agent before the doctor:

```bash
eval "$(ssh-agent -s)"
for k in ~/.ssh/id_ed25519_*; do [[ $k == *.pub ]] || ssh-add "$k"; done   # one passphrase per key
```

Clean up the keys on GitHub by fingerprint as above, then `multipass delete --purge dotfiles-test`.

## Report

Note for each row whether the expectation held; anything else is a bug: [open an issue](https://github.com/hoangthaininh/dotfiles/issues) with the step, the command and its output (remove e-mails and keys first).
