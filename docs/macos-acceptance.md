# macOS acceptance test (P4.4)

The steps a person runs on a real Mac before macOS leaves "experimental" (ADR 0043, 0046).
CI runs every test on a macOS runner. What it cannot run is below: the Keychain dialog, launchd in a login session, a notification on screen, and Homebrew's installer on a new Mac.

It takes about 45 minutes. It uses the **fictional example profile**, so no private repository or account is needed, and nothing is sent to GitHub.

## Before you start

- A Mac with macOS 15 or later on Apple silicon (Apple menu → About This Mac).
- An administrator account: Homebrew's installer asks for its password.
- A Mac you can change: a new user account is best (System Settings → Users & Groups). A rented or throwaway Mac needs no cleanup.
- Terminal.app. Write down the result of each step: **pass**, or **fail** with what you saw.

## 1. Bootstrap

```bash
DOTFILES_EXPERIMENTAL_MACOS=1 bash <(curl -fsSL https://github.com/hoangthaininh/dotfiles/releases/latest/download/bootstrap) \
  --profile example --dir ~/Workspace/personal/dotfiles
```

Expected, in order:

1. It says `macOS: experimental (ADR 0043)` and the release it verified.
2. If the Xcode command line tools are missing: a window offers to install them, and the bootstrap stops. Install them, then run the **same command** again.
3. Homebrew's installer asks for your password, then installs Homebrew, bash and the packages. The bootstrap restarts itself under bash 5, without downloading again.
4. For each identity (`personal`, `globex`), a new SSH key is made, and it asks for a passphrase. Choose one and remember it. `./install` asks for each identity's e-mail: any made-up address works (`me@example.com`).
5. The GitHub registration step is listed at the end as left for you. Skip it: the example accounts do not exist.
6. The login shell becomes `/bin/zsh` (it may ask for your password).
7. It ends with `doctor: all good`.

**If it stops anywhere:** run the same command again. Every step resumes. Note the step and the message.

## 2. The shell

Open a **new** Terminal window.

| Check | Expected |
|---|---|
| The window opens | No error text; a prompt with the directory |
| `echo $PATH \| tr : '\n' \| head -3` | `~/.local/bin` first (shown as the full path), then `/opt/homebrew/bin` |
| `type gh` | `~/.local/bin/gh` (the per-directory wrapper) |
| `bash --version \| head -1` | version 5 |
| Type `dotfiles upd` then Tab | completes to `dotfiles update` |

## 3. Identities, whatever the case

```bash
mkdir -p ~/Workspace/personal/t && cd ~/workspace/PERSONAL/t && git init -q && git config user.email
```

Expected: the e-mail you gave `personal`, although the path was typed in another case.
Then `cd ~ && git init -q /tmp/x && git -C /tmp/x commit --allow-empty -m x`. It must **fail**, because `/tmp` is outside every identity directory.

## 4. The Keychain

The example keys are not registered on GitHub, so authentication fails. The test is only whether you are asked for the passphrase.

1. `ssh -T git@github.com`. It asks for the `personal` key's passphrase once, then says `Permission denied (publickey)`. That is expected.
2. Run it again. It must **not** ask: the key is in the agent.
3. Log out and log in again (Apple menu → Log Out), then run it a third time. It must **not** ask: the passphrase comes from the Keychain.
4. Keychain Access app → search `id_ed25519_personal`: an entry exists.

## 5. tmux and the clipboard

`tmux`, then `echo hello-clipboard`. Enter copy mode (`Ctrl-Space [`), select the line (`v`, move, `y`), leave tmux (`exit`), then run `pbpaste`.
Expected: `hello-clipboard`.

## 6. The monthly check (launchd)

```bash
launchctl print gui/$(id -u)/dotfiles.healthcheck | head -5
```

Expected: a description of the job, no "Could not find service".

Run it now with a problem planted, so that it notifies:

```bash
touch ~/.tmux.conf
launchctl kickstart gui/$(id -u)/dotfiles.healthcheck
```

Expected:

- within a minute, a notification "dotfiles doctor: 0 FAIL, 1 WARN …";
- `cat ~/.local/state/dotfiles/healthcheck/last.status` shows a fresh time and `0 0 1`.

If macOS asks whether "Script Editor" or "osascript" may send notifications, allow it, and note that it asked.

Then remove the problem: `rm ~/.tmux.conf`.

## 7. Twice is the same

```bash
cd ~/Workspace/personal/dotfiles && ./install && ./doctor --json | jq '.ok, .summary'
```

Expected:

- `./install` says `0 changed`;
- `true`, then 0 fail and 0 drift.

## Send back

Run the command below, then send `~/Desktop/dotfiles-acceptance.txt` together with your pass/fail notes. It contains file names and checks, never keys. Look through it before sending.

```bash
{ sw_vers; uname -m; cd ~/Workspace/personal/dotfiles && git describe --tags; ./doctor; } >~/Desktop/dotfiles-acceptance.txt 2>&1
```

Never send anything from `~/.ssh` except `*.pub` files.

## Cleanup (a Mac you keep)

```bash
launchctl bootout gui/$(id -u)/dotfiles.healthcheck
rm -f ~/Library/LaunchAgents/dotfiles.healthcheck.plist
```

Then delete the test user account, or remove `~/Workspace/personal/dotfiles`, `~/.config/dotfiles` and the keys `~/.ssh/id_ed25519_personal*` and `~/.ssh/id_ed25519_globex*` by hand. Homebrew can stay.
