# macOS acceptance test (P4.4)

The steps a person runs on a real Mac before macOS leaves "experimental" (ADR 0043, 0046).
CI runs every test on a macOS runner. What it cannot run is below: the Keychain dialog, launchd in a login session, a notification on screen, and Homebrew's installer on a new Mac.

It takes about 45 minutes. It uses the **fictional example profile**, so no private repository or account is needed, and no account or private data is sent anywhere. (The online check does contact GitHub, with the example's public keys only.)

## Before you start

- A Mac with macOS 15 or later on Apple silicon (Apple menu → About This Mac).
- An administrator account: Homebrew's installer asks for its password.
- **A new user account** for the test (System Settings → Users & Groups → Add User, as an administrator), or a rented or throwaway Mac. The engine changes the account's ssh, git and shell configuration; deleting the account afterwards is the cleanup.
- Terminal.app. Write down the result of each step: **pass**, or **fail** with what you saw.

## 1. Bootstrap

```bash
DOTFILES_EXPERIMENTAL_MACOS=1 bash <(curl -fsSL https://github.com/hoangthaininh/dotfiles/releases/latest/download/bootstrap) \
  --profile example --dir ~/Workspace/personal/dotfiles
```

Expected, in order:

1. If the Xcode command line tools are missing: a window offers to install them, and the bootstrap stops. Install them, then run the **same command** again.
2. Homebrew's installer asks for your password, then installs Homebrew and bash. The bootstrap restarts itself under bash 5, without downloading again.
3. It says `macOS: experimental (ADR 0043)`, installs the packages, then `engine: vX.Y.Z (signature verified)`.
4. For each identity (`personal`, `globex`), a new SSH key is made, and it asks for a passphrase. Choose one and remember it. `./install` asks for each identity's e-mail: any made-up address works (`me@example.com`).
5. It asks whether to add each key to a GitHub account: answer **n** (the example accounts do not exist).
6. The login shell is `/bin/zsh` already on a new account: nothing to do there.
7. It ends with `Done` (not "Done — the doctor reported problems"), then "left for you" lines (the GitHub registration). No step reports an error.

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
Then `cd ~ && git init -q /tmp/x && git -C /tmp/x config --get dotfiles.identity`. `/tmp` is outside every identity directory, so it prints the machine's primary identity (`dotfiles identity primary`), or nothing with `PRIMARY_IDENTITY=none` ([ADR 0048](adr/0048-primary-identity-per-machine.md)).

## 4. The Keychain

ssh asks for a passphrase only when a server accepts the key, and GitHub does not know the example keys. So this Mac is the server: turn on **Remote Login** (System Settings → General → Sharing), then let the `personal` key in:

```bash
cat ~/.ssh/id_ed25519_personal.pub >>~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys
ssh -i ~/.ssh/id_ed25519_personal localhost echo connected
```

(`-i`: the configuration offers no key to a host it does not know, by design.)

1. The first time, ssh asks whether to trust `localhost`'s host key: answer `yes`. Then it asks for the `personal` key's passphrase, once, and prints `connected`.
2. Run the same `ssh` command again. It must **not** ask: the key is in the agent.
3. Log out and log in again (Apple menu → Log Out), then run it a third time. It must **not** ask: the passphrase comes from the Keychain.
4. Keychain Access app → search `id_ed25519_personal`: an entry exists.

Then turn Remote Login off again.

## 5. tmux and the clipboard

`tmux`, then `echo hello-clipboard`. Enter copy mode (`Ctrl-Space [`, or `Ctrl-b [` if macOS takes Ctrl-Space to switch input sources), select the line (`v`, move, `y`), leave tmux (`exit`), then run `pbpaste`.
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

- within a minute or two, a notification "dotfiles doctor: N FAIL, M WARN (online)". The FAILs are expected: the online checks find no GitHub login for the example's made-up accounts;
- `grep -c tmux.conf ~/.local/state/dotfiles/healthcheck/last.log` prints at least `1`: the planted problem was found;
- `cat ~/.local/state/dotfiles/healthcheck/last.status` starts with the time of the run, in seconds: `date -r <that number>` shows it.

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

## Cleanup

Delete the test user account (System Settings → Users & Groups), with its home folder. Homebrew can stay.
Removing the engine by hand from an account you keep is not supported: `./restore` puts back what one run replaced, it does not uninstall.
