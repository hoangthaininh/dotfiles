# 0046. macOS: the modules, ported

- Status: Accepted (amends 0043)
- Date: 2026-12-19

## Context

ADR 0043 let the engine read on macOS and nothing more until its modules were ported (P4.2). The case-insensitive identity directories are settled by ADR 0045. This ADR records the rest of the port: what each module does on a Mac, and how the whole test suite came to run there.

The first run of every test on the macOS runner failed 24 of 34 tests. Most failures were in the tests' own GNU habits, but several were in the engine, and no review had found them:

- the doctor's JSON report used `date -Is`;
- a LaunchAgent written with a `#` header was not a property list;
- the default ssh route never matched on Apple's OpenSSH;
- identity ids came out as `c^ong-ty` (macOS's `iconv`);
- BSD `wc` padded counts in messages;
- a tmux probe socket was too long under macOS's `$TMPDIR`.

## Decision

**The modules on macOS:**

- **ssh:** macOS's own agent (launchd), and the Keychain: `~/.ssh/config.d/00-macos.conf` sets `UseKeychain yes` and `AddKeysToAgent yes` under `IgnoreUnknown UseKeychain`, so an OpenSSH that is not Apple's still reads the config. The doctor checks `AddKeysToAgent` with `ssh -G` (which prints it as `true`), and `UseKeychain` there too when `ssh -G` lists it. Apple's 9.9 does not list it, so for Apple's ssh (`/usr/bin/ssh`) only, the file is read instead; another ssh would ignore the option. It also checks `SSH_AUTH_SOCK` against launchd's agent, unless the agent checks are skipped. The file is read before the forge pinning, so it must hold nothing a host sets. Passphrases in the Keychain are a risk of their own in the threat model. On Linux the file is removed if present.
- **The default ssh route** is `Match … !tagged ?*`, not `!tagged *`. OpenSSH before 10 compares a missing tag as the empty string, which `*` matches, so `!tagged *` never matched there (measured on macOS 15's OpenSSH 9.9). `?*` (at least one character) means "a tag is set" for both. This amends a detail of ADR 0003.
- **zsh:**
  - `~/.local/bin` (the `gh` wrapper) comes first, then Homebrew's directories. They are set again after `/etc/zprofile`, whose `path_helper` reorders `PATH` in login shells. The doctor checks a login shell for this.
  - The plugins come from `/usr/share` or Homebrew's `share`.
  - `ls` uses `-G` (BSD).
  - The doctor's package list uses Homebrew's names.
- **tmux:**
  - Copies go to `pbcopy`.
  - Without a `tmux-256color` terminfo (macOS has none), `screen-256color` is used, without italics.
  - `WAYLAND_DISPLAY` is added to `update-environment` only when the list does not have it already: a newer tmux has it by default, and it must never appear twice.
- **healthcheck:**
  - A LaunchAgent, `~/Library/LaunchAgents/dotfiles.healthcheck.plist`, runs the check on the 1st of every month at 10:00. `launchd` runs a time missed while the Mac slept when it wakes.
  - Its `PATH` holds `~/.local/bin` and Homebrew: launchd's own (`/usr/bin:/bin:…`) would start the check under bash 3.2, without Homebrew's tools. The doctor checks it.
  - The plist is rendered without `render`'s `#` header, and a repository path with `<`, `>` or `&` is refused.
  - It is loaded with `launchctl bootstrap gui/<uid>`, and only when it changed or is not loaded. After a `bootout` it waits, briefly, until the job is gone.
  - Notifications go through `osascript`.
  - The doctor checks the plist with `plutil`, and checks that it is loaded.
- **Every entry point** (`install`, `doctor`, `restore`, `dotfiles`, `git-ssh-doctor`) checks for bash 5 first, in code that bash 3.2 can run. Under macOS's bash 3.2 it says what to do, instead of failing on `shopt -s inherit_errexit`.
- **zsh's `PATH` order holds on Linux too:** `~/.local/bin` is first again after the profile's `env.d` files. A directory those files prepend now comes after it, so the `gh` wrapper is never shadowed.
- **The experiment writes.** With `DOTFILES_EXPERIMENTAL_MACOS=1`, `./install`, `./restore`, `dotfiles update` and the identity commands run on macOS, and the bootstrap's install step is real. It stays experimental until a person has set up a real Mac (P4.4). `platform_require read|write` stays at its call sites, so a system can again be limited to reading without touching them.

**The tests run on macOS, all of them** (`make ci-macos`, on the packages `./install --deps` names):

- **Shared helpers** replace the GNU forms:
  - `t_mode` (`file_mode`), `t_sed_i`, `t_copy_tree` (tar) and `t_timeout` (perl's `alarm`);
  - `touch -t` instead of `touch -d`;
  - perl instead of `grep -P`;
  - the BSD form of `script`.
- **The portability scanner covers every test file,** and has three more rules: `grep -P`, `cp --parents` / `-t`, and `touch -d`.
- **Test roots are real paths.** macOS's `$TMPDIR` ends in `/` and lies under `/var`, which is a link to `/private/var`. A real `$HOME` (`/Users/…`) has neither.
- **Sockets live in a short directory in `/tmp`** (tmux, gpg-agent), since a socket path has 104 bytes.
- **A test that `set -e` stops says so,** with the line when it can, instead of failing without a word.
- **Mutants tagged `[linux]` or `[darwin]`** run on that system only. The macOS ones cover the new doctor checks: the Keychain, the LaunchAgent's program and syntax, `gitdir/i`, and `pbcopy`.

## Consequences

- A change that breaks macOS fails CI before it is merged, for every module, not only the seams.
- Code that runs on macOS only is marked `# darwin-only` (ADR 0043), so the Linux coverage floors hold.
- Still not covered by any automated run: the Keychain dialog, a real launchd session (`launchctl` is faked in the tests: a CI runner has no GUI session), a notification on screen, and Homebrew's installer on a fresh Mac. These are P4.4's acceptance test, by hand.

## Evidence

The macOS CI job runs every test file (`make ci-macos`). `tests/macos-case.test.sh` prints the following facts in each run:

- what git's `includeIf` sees (ADR 0045);
- how this OpenSSH reads `!tagged *` and `!tagged ?*` without a tag;
- what `ssh -G` reports for the Keychain options.
