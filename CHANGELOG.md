# Changelog

All notable changes to this project.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

**Versions** ([ADR 0033](docs/adr/0033-restart-at-0.1.0.md)): this is **0.y.z, initial development** — the contract (the profile layer format, `local.env` names, command-line options, the `doctor --json` schema) may still change. While in 0.y.z, a **Breaking** change raises the minor number (0.1.4 → 0.2.0) and comes with Upgrading notes; everything else raises the patch number. 1.0.0 will be a deliberate decision, recorded in an ADR. Anything removed is deprecated, with a warning, first.

## [Unreleased]

## [0.3.0] - 2026-12-21

### Changed

- **Breaking:** `dotfiles` is the only command the engine installs (ADR 0047). `git-ssh-doctor` is now `dotfiles doctor identity` (same `--online` and `--sign`), and `age-env` is now `dotfiles secrets init|edit|recipients`. `./install` removes the old links.
- Every identity pushes through its own SSH tag (its `tag`, else its id); the plain route belongs to the machine's primary identity. Several identities without a tag are no longer refused, and `dotfiles identity add` always writes the tag. `--default` / `--tagged` are now `--primary` / `--no-primary` (the old names still work).
- Extra settings in an identity file may no longer set `user.*`, `author.*` or `committer.*`: `author.email` would win over the identity's e-mail.
- The doctor fails when a who-commits key (`user.*`, `author.*`, `committer.*`, `core.sshCommand`, `commit.gpgsign`, a credential helper) comes from `~/.gitconfig`, which git reads after the identities, or `user.*`/`author.*`/`committer.*` from the system's git config, and when `GIT_AUTHOR_*`/`GIT_COMMITTER_*` is set; a credential helper in the system's config (macOS) is a warning.
- `dotfiles identity remove` refuses the machine's primary identity: choose another first (`dotfiles identity primary`).
- The global git ignore file also ignores `.claude/.cc-writes/`, where Claude Code records the files it wrote in a project.

### Fixed

- `dotfiles install|doctor|restore` left an empty temporary directory behind at every run.
- An identity without a `github` account, nested in the directory of one with an account, inherited that account: `gh` ran as the other identity in its repositories. Every identity now declares its account, empty when it has none, and the doctor checks it.

### Upgrading

- Run `dotfiles update --yes` (or `./install`): the old `~/.local/bin/git-ssh-doctor` and `age-env` links are removed, when they point to this engine's old scripts. A link left by an engine at another path stays: remove it by hand (`rm ~/.local/bin/git-ssh-doctor ~/.local/bin/age-env`, after checking they are links).
- Choose this machine's primary identity: `dotfiles identity primary <id>` (or `none` to stay strict). Until then `./install` warns and nothing changes in behaviour. On a company machine, list every organisation of each client identity in its `org` lines: a guard only recognises declared owners.
- Replace the old names in your own scripts and aliases: `git-ssh-doctor` → `dotfiles doctor identity`, `age-env` → `dotfiles secrets`. A script that reads the exit status: `dotfiles doctor identity` checks drift first, so drift alone now exits 1.

### Added

- **A primary identity per machine** (ADR 0048, supersedes 0004). `PRIMARY_IDENTITY` in `local.env` names the identity this machine belongs to: every repository outside the other identities' directories commits, signs and pushes as it, and `gh` runs as its account there (yours on your laptop, the company's on a company laptop, from the same profile). `none` keeps the strict behaviour, now without a key for a plain `ssh <forge>` either. Set it with `dotfiles identity primary <id>|none`; the bootstrap asks for it (`--primary`), and so does `dotfiles identity add` while it is unset.
- **Guards:** with a primary identity, a repository whose remote belongs to another identity (an `org` it declares, or its `github` login; any URL form, any case) and lies outside that identity's directories cannot commit, is offered no key, and never records the primary's name or e-mail; `gh` refuses there and the prompt says `blocked: belongs to <id>`.
- `dotfiles identity which [path]`: which identity a repository there commits as, and why. `dotfiles identity list` shows each identity's role (primary, dir).
- The prompt marks the primary identity outside the identity directories: `as personal*`.
- [docs/macos-acceptance.md](docs/macos-acceptance.md): the steps a person runs on a real Mac before macOS leaves "experimental" (the Keychain, launchd, notifications, Homebrew's installer).

## [0.2.12] - 2026-12-20

### Fixed

- Two identity directories that differ only in case are refused: on macOS they are one directory, and a profile is shared between machines (ADR 0045).
- The doctor's JSON report wrote its time with `date -Is`, which macOS lacks; it uses a form both systems have.
- Identity ids derived from a name no longer depend on the system's `iconv`: "Công ty Á Châu" gives `cong-ty-a-chau` on Linux and macOS alike.
- tmux: `WAYLAND_DISPLAY` is added to `update-environment` only when the list lacks it (a newer tmux has it by default; it appeared twice).
- zsh: `~/.local/bin` comes first in `PATH` again after the profile's `env.d` files, so a directory they prepend can no longer shadow the `gh` wrapper (all systems).
- The default ssh route (`Match … !tagged ?*`) also matches on OpenSSH before 10, where `!tagged *` never did (ADR 0046).
- `./install`, `./doctor`, `./restore`, `dotfiles` and `git-ssh-doctor` under bash older than 5 say so and how to fix it, instead of failing on a shell option.

### Added

- On macOS (experimental), identities match their directories the way the disk does, whatever case is typed or written: `includeIf "gitdir/i:…"`, and the `gh` wrapper compares without case. The doctor finds `gh` from Homebrew too.
- macOS (experimental, `DOTFILES_EXPERIMENTAL_MACOS=1`) now installs, not only reads (ADR 0046): ssh keeps passphrases in the Keychain; zsh puts `~/.local/bin` and Homebrew first after `path_helper`; tmux copies with `pbcopy`; the monthly check is a launchd LaunchAgent with notifications through `osascript`. The bootstrap's install step is real. Every test runs on the macOS CI runner.

### Changed

- Release numbers are never reused (ADR 0044): a candidate that fails its acceptance test is abandoned, its number is recorded in `.github/release-skipped` with the reason, and the next release skips it. The published versions may therefore have gaps.

## [0.2.11] - 2026-12-19

### Added

- The bootstrap on macOS (experimental, with `DOTFILES_EXPERIMENTAL_MACOS=1`; ADR 0043). It starts under macOS's bash 3.2, checks for the Xcode command line tools, installs Homebrew and bash 5, and goes on under bash 5. Packages come from Homebrew; `./install --deps` prints Homebrew's names there. While the experiment only reads, its install step is a dry run.

## [0.2.10] - 2026-12-19

### Added

- macOS (15 or later, Apple silicon) is now an experiment, not a refusal (ADR 0043): the engine's system-specific parts have macOS versions, tested on a macOS CI runner. With `DOTFILES_EXPERIMENTAL_MACOS=1`, the engine only READS there for now (dry runs, `--check`, `./doctor`); everything that writes refuses until its modules are ported. Nothing is set up on a Mac yet.

### Fixed

- Some checks (`./doctor tmux`, `./doctor zsh`, the ssh module's agent check, an identity's forge rule) piped a command into `grep -q`; under `pipefail` the command could be killed by the early exit and the check report a failure at random. Found by a newer shellcheck (SC2337) on the macOS CI job.

## [0.2.9] - 2026-12-19

### Fixed

- `./install` and `./restore` went on without their lock when it failed for a reason other than another run (a file system without locks), so two runs could write `$HOME` at once (regression in 0.2.6). Any such failure stops the run; only a system without a locking tool runs unlocked, and says so.
- `./restore --list` printed absolute paths instead of `~/…` (regression in 0.2.6).
- The fix that `local.env` suggests for Windows line endings printed `\&\&`, so the pasted command failed and left copies of the file behind.
- `./doctor` failed git's version check for a version with a suffix (`2.45.0.rc1`) (regression in 0.2.6).

### Added

- `docs/reference.md` lists every key, tmux and zsh, generated from the configuration itself: tmux's binding notes and a `key:` comment on each zsh binding. A test refuses a binding without one.

## [0.2.8] - 2026-12-19

### Security

- **The bootstrap accepted a release tag signed with OpenPGP** by any key in the user's gpg keyring, since 0.2.0. For such a signature `git verify-tag` asks the keyring and never reads the release key list. A release is now accepted only with an SSH signature by a key from the list (OpenPGP and X.509 are switched off), on an annotated tag that names itself and points to a commit. The same rule applies to `dotfiles update` and to CI's release workflow. Download the bootstrap again; a machine set up with an older one is fine if its release verifies now (`git -C <engine> verify-tag <tag>` showing a "Good "git" signature" from an SSH key).

### Added

- `dotfiles update`: the engine to the latest release whose signature verifies, then `./install` and `./doctor` (ADR 0041). `--dry-run` shows the plan; a breaking release needs a confirmation (or `--yes`); a development checkout is refused; `--edge` takes `main`, unverified, and says so. `./doctor --online` points to it.
- Tab completion for `dotfiles` (commands, options, modules, identities, backup runs), `tmux-project` / `tp` and `age-env`.
- `prefix ?` in tmux explains every key the configuration adds.

## [0.2.7] - 2026-12-19

### Added

- Your shell, tmux and git aliases in your profile (ADR 0040): `zsh/env.d/*.zsh`, `zsh/rc.d/*.zsh`, `tmux/*.conf` and `git/*.gitconfig` (aliases only), with `linux/` subdirectories, read after the engine's configuration and before the machine's own. Only your own layer, the last in `PROFILE_PATH`, may add them, with `[shell] enabled = true` in its `profile.conf` (profile schema 2). Git files may hold `[alias]` only and are checked, then copied; anything else stops the install.

### Upgrading

- Nothing to do for a schema 1 profile. To use the new files, set `schema = 2` and `[shell] enabled = true` in your profile's `profile.conf`, add the files, and run `./install`. A schema 2 profile needs this engine version or newer, on every machine that uses it.

## [0.2.6] - 2026-12-19

### Fixed

- `./doctor tmux` failed when `$TMPDIR` was long: its probe server's socket path went past the ~108 bytes a Unix socket allows. The socket is now named (`tmux -L`), in tmux's own short directory.

### Changed

- The Node switch on `cd` no longer forks a subshell: 0.08 ms per `cd` instead of 0.8 ms.

- Preparing for macOS (ADR 0039): everything that differs between Linux and macOS goes through `lib/platform.sh`, or uses a form that is the same on both; `tests/portability.test.sh` rejects the GNU-only forms elsewhere. Behaviour on Linux is unchanged. `./install`, `./doctor` and `./restore` refuse an unsupported system at once, saying why, instead of failing halfway.

## [0.2.5] - 2026-12-18

### Added

- `tools/acceptance` (`make acceptance`; run by `make release` and, before pushing, by `make publish`): the release's own bootstrap, run as the README says (through a pipe, verifying the tag with the keys embedded in it) in a throwaway `$HOME`, then a clean doctor. A release that fails it is not published. It fails on 0.2.4, whose one-command setup did not work.

### Fixed

- **The one-command setup, `bash <(curl …/bootstrap)`, always stopped at the engine step** with "no release signing key embedded in this bootstrap" (since 0.2.0). It read its release keys back from its own file, and run that way the file is a pipe bash has already read. The keys are now part of the code; the file holding them for `git verify-tag` lives with the bootstrap's state, so a failure leaves no temporary file. Every test ran the bootstrap from a file, with test keys; a test now runs it as documented, through a pipe, with the keys embedded in it. Running it from a downloaded file (`bash bootstrap`) worked and still does.

- The bootstrap forgot what it had left for you when a run stopped further on and was resumed: with `--yes`, a key not yet created was no longer listed after a failed install step. What each step leaves is now kept with its marker and listed on every later run, and the keys are checked on every run, so a key is listed until it exists.

## [0.2.4] - 2026-12-18

### Fixed

- `./install --headless --list` was accepted and ignored `--headless`; it is refused like `--headless` without `--deps`.

### Changed

- The bootstrap prints a warning for each test hook set in the environment (`BOOTSTRAP_REPO`, `BOOTSTRAP_ALLOWED_SIGNERS`, …): a replaced source or trust anchor is never silent.
- `docs/acceptance-test.md`: a by-hand test of the steps CI cannot run (`sudo`, GitHub login, passphrases, key registration, login shell), as a new local user on your own machine (or headless, on a virtual machine), with clean-up of the GitHub side by key fingerprint.
- README: a complete guide to setting up a new machine — what to have ready, the one command with `--profile` and `--dir`, what it asks and in which order, what is left afterwards, and how to update a machine that has dotfiles already.

## [0.2.3] - 2026-12-18

### Fixed

- The bootstrap, run on a machine set up already from another directory, cloned a second engine and moved every link to it, so edits to the first engine stopped counting. It now refuses, names the existing engine, and gives the update command (`git pull --ff-only && ./install`) or `--dir` to re-run it there.

## [0.2.2] - 2026-12-18

### Added

- `docs/reference.md`: every command's usage, every module with its packages, every make target, generated from the sources (`make reference`); a test fails when it falls behind. The README groups the docs by kind (tutorial, how-to, reference, explanation).
- Headless machines (servers, containers): `./install --deps --headless` leaves out the packages only a graphical session uses (`wl-clipboard`, `libnotify-bin`); modules declare them in `MODULE_DEPS_DESKTOP`. The bootstrap detects a headless machine (no display manager, no graphical session), says so, and installs accordingly; `--headless`/`--desktop` override it (ADR 0038).

### Changed

- `git-ssh-doctor` is organised as one function per section, run in order by `main`, with the state sections share declared in one place; offline, its output is unchanged. `--online` now treats an identity the way the offline checks do: one without a declared forge (hand-made, outside the profile) is checked on github.com instead of being skipped, and its routing tag is read with the same rule. New tests cover `--online`: each identity's route (tagged or not) and a failing authentication.
- Tests cover `use_sops_env` and `use_op_env` (through fakes of their CLIs: values stay literal, failures named), and the bootstrap with an existing profile repository cloned through `gh` (refused without a login).

### Fixed

- `use_age_env` / `use_sops_env`: a decrypted file that is not valid dotenv (an unquoted space, a stray quote) loaded nothing without saying why; it is now named as invalid, and still nothing loads.

## [0.2.1] - 2026-12-18

### Fixed

- `./install` stopped at the healthcheck module on a machine whose health check timer was not enabled yet — every new machine, including through the bootstrap (since 0.1.0). `systemctl is-enabled`/`is-active` exit non-zero for "disabled"/"inactive", and `$( )` keeps errexit since 0.1.0; every test ran without systemd, so none saw it.

### Changed

- New tests drive the systemd paths through a fake `systemctl`: masking the racing `ssh-agent.socket`, `SSH_AUTH_SOCK` for gcr, enabling the timer, reloading changed units, a stopped timer, a headless machine; the real user manager is never touched.

- CI runs the mutation test, its slowest job, as three shards side by side (`MUTATION_SHARD=k/n`); together they are the whole list, each mutant once.

## [0.2.0] - 2026-12-18

### Added

- `profile.conf` in a profile layer: its format (`[profile] schema`) and where identity directories go (`[workspace] root`); a layer written for a newer engine is refused instead of half-read ([ADR 0035](docs/adr/0035-profile-format-v1.md)).
- An identity file may carry its commit `email`; `EMAIL_<ID>` in `local.env` still wins.
- **`bootstrap`: a new Ubuntu machine in one command** — `bash <(curl -fsSL https://github.com/hoangthaininh/dotfiles/releases/latest/download/bootstrap)`. Packages (the only `sudo`), the latest release after verifying its tag signature, your profile (existing, new with questions, or the example), keys with passphrases, `./install`, key registration on GitHub, zsh as login shell, the doctor; resumable; `--yes` for unattended machines. Releases now carry the `bootstrap` file ([ADR 0037](docs/adr/0037-bootstrap.md)).
- `dotfiles identity register <id>`: add an existing identity's key to its GitHub account (authentication and signing).
- `dotfiles`, one command on your `PATH`: `dotfiles identity add` asks for a name and an e-mail and derives the rest (id, directory learned from your identities, commit name and noreply e-mail from the GitHub account, key with a passphrase), validates every answer and lets the engine check the file before it is kept; `identity list`; `identity remove` keeps old signatures verifiable. Every question has a flag; `--yes` asks nothing ([ADR 0036](docs/adr/0036-dotfiles-cli-identity-wizard.md)).

### Changed

- **Breaking:** an identity without a `passphrase` line now requires a passphrase (only `passphrase = optional` opts out), and identity ids must be 2–32 characters, start with a letter, not end with `-`, and not be a reserved word.

### Upgrading

- `./doctor` fails on an identity key without a passphrase: add one with `ssh-keygen -p -a 100 -f ~/.ssh/<key>`, or write `passphrase = optional` in that identity's file.
- `./install` refuses an id that breaks the new rule: rename the identity file (and its `EMAIL_<ID>`), then run `./install`.

## [0.1.0] - 2026-12-18

First public release.

### Added

- **Identities by directory:** under each identity's directories, Git commits, SSH pushes, commit signatures, `gh` and the prompt use that identity; anywhere else commits are refused. Any number of accounts and forges; SSH keys routed by tag, never by URL; SSH commit signing with allowed signers; forge host keys pinned, never trusted on first use.
- **Profile layers:** the engine is separate from your data. Your identities, hosts and preferences live in your own (private) repository, cloned into `profile/`; an organisation's layer can come first. A fictional example profile (`examples/profile/`) to start from.
- **Modules:** `ssh`, `git` (delta as the pager), `identity`, `zsh` (fast, layered; Node per directory; fzf, zoxide, direnv), `starship`, `tmux` (sessions per project), `secrets` (age-encrypted `.env.age` files loaded by direnv, never plaintext on disk), `agents` (machine-wide rules for Claude Code and Codex, secrets denied), `healthcheck` (a monthly `./doctor --online`).
- **`./install`:** idempotent, `--dry-run` and `--check` (drift), backups, a lock against concurrent runs; fails closed on missing or doubtful input, with file, line and command for an unexpected failure.
- **`./restore`:** puts back what an install run replaced.
- **`./doctor`:** drift plus behaviour checks of every module, `--online` (forge logins, a newer release), `--sign` (a signed commit per identity), `--json` (a versioned machine-readable report).
- **Versions and releases:** `--version` everywhere; `make release` derives the next version from this changelog and makes a signed commit and tag; `make publish` pushes them; CI verifies the tag's signature and publishes the release with a source archive, checksums and build provenance.
- **Quality gates:** shellcheck (with optional checks), shfmt, markdownlint, codespell, actionlint and zizmor; unit, end-to-end (also as a real user with a real `$HOME`), idempotency, multi-account, profile, secrets, restore, release and mutation tests (every mutant must die for its own reason); line coverage with a floor; privacy test and gitleaks. CI jobs run in parallel and locally with `make ci-local`.
- **Documentation:** a machine guide, module guides, architecture, threat model, glossary, contributing and security policies, and an ADR for every decision.

Before 0.1.0 the engine was developed in a private repository, together with its owner's data; that history is not published.

[Unreleased]: https://github.com/hoangthaininh/dotfiles/compare/v0.3.0...HEAD
[0.3.0]: https://github.com/hoangthaininh/dotfiles/compare/v0.2.12...v0.3.0
[0.2.12]: https://github.com/hoangthaininh/dotfiles/compare/v0.2.11...v0.2.12
[0.2.11]: https://github.com/hoangthaininh/dotfiles/compare/v0.2.10...v0.2.11
[0.2.10]: https://github.com/hoangthaininh/dotfiles/compare/v0.2.9...v0.2.10
[0.2.9]: https://github.com/hoangthaininh/dotfiles/compare/v0.2.8...v0.2.9
[0.2.8]: https://github.com/hoangthaininh/dotfiles/compare/v0.2.7...v0.2.8
[0.2.7]: https://github.com/hoangthaininh/dotfiles/compare/v0.2.6...v0.2.7
[0.2.6]: https://github.com/hoangthaininh/dotfiles/compare/v0.2.5...v0.2.6
[0.2.5]: https://github.com/hoangthaininh/dotfiles/compare/v0.2.4...v0.2.5
[0.2.4]: https://github.com/hoangthaininh/dotfiles/compare/v0.2.3...v0.2.4
[0.2.3]: https://github.com/hoangthaininh/dotfiles/compare/v0.2.2...v0.2.3
[0.2.2]: https://github.com/hoangthaininh/dotfiles/compare/v0.2.1...v0.2.2
[0.2.1]: https://github.com/hoangthaininh/dotfiles/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/hoangthaininh/dotfiles/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/hoangthaininh/dotfiles/releases/tag/v0.1.0
