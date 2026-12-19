# 0043. macOS: experimental until a person has used it

- Status: Accepted (amends 0010)
- Date: 2026-12-19

## Context

Phase 4 brings the engine to macOS on top of the seams of ADR 0039 and 0042. The engine is developed on a Linux machine, with no Mac at hand.
macOS can be tested automatically on GitHub's macOS runners, for free because the repository is public, but not the steps only a person can do: the Keychain dialog, the GitHub login in a browser, choosing passphrases.

Beyond the seams, macOS brings:

- bash 3.2;
- launchd instead of systemd;
- the Keychain instead of gcr;
- Homebrew instead of apt;
- `path_helper`, which reorders `PATH` in login shells;
- a file system that ignores case by default, while `includeIf "gitdir:"` does not.

## Decision

- **Which macOS:** macOS 15 or later on Apple silicon. That is what the CI runner (`macos-15`) is, so everything claimed is tested. Intel Macs and older releases are not supported.
- **Which ssh:** Apple's, for its Keychain integration. The doctor checks that its version understands `Tag` / `Match tagged`. It does not switch to another ssh by itself.
- **Experimental:**
  - On macOS, the engine runs only with `DOTFILES_EXPERIMENTAL_MACOS=1`, until a person has set up a real Mac with it (the acceptance test, by hand). Without it, it refuses and says how to opt in.
  - **Until the modules are ported (P4.2), the experiment only reads:** dry runs, `--check`, `./doctor`, `./restore --list`. Every command that writes refuses with the reason: `./install`, `./restore`, and `dotfiles update` / `identity add|register|remove`. An identity directory on a disk that ignores case could otherwise commit as the wrong identity.
  - The darwin branches run on the macOS runner before they are merged (ADR 0039). Some paths are reasoned, not yet run, and are listed under Evidence.
- **Milestones:**
  - P4.0: the seams' darwin branches and a macOS CI job.
  - P4.1: a bootstrap that starts under bash 3.2, then Homebrew. Done as follows:
    - The first statement of `main` hands over to `_bash5`, written for bash 3.2. It checks the options first (`--help` prints, a typo stops; nothing is installed before), then the Mac (`_macos_gate`, which `main` runs too when bash 5 is there from the start: the opt-in, macOS 15+ on Apple silicon, the Xcode command line tools). Then it installs Homebrew, unless `--no-sudo` was given or the download failed, and bash, and runs `main` again under bash 5. Homebrew's bash path is fixed and checked to be bash 5, so a broken install cannot restart under bash 3.2 forever, and a restarted copy never restarts again.
    - It does not download the script again: the copy is `declare -f`, bash's reconstruction of the functions it already parsed. A piped script cannot be read twice.
    - Packages come from Homebrew (`MODULE_DEPS_BREW` per module); `--help` is text kept in the script.
    - While the experiment only reads, the install step is a dry run, outside the resumable steps, so that no marker claims an install that did not happen.
  - P4.2: the modules (the Keychain, launchd, `pbcopy`, `path_helper`, case-insensitive identity directories, which get an ADR of their own).
  - P4.3: doctor and mutation tests on macOS.
  - P4.4: acceptance and documentation, then leave "experimental".
- **Version:** once P4.4 is done, consider 1.0.0 (`tools/release --to 1.0.0`, with an ADR). By then the profile format, the commands and both systems are stable.

## Consequences

- CI gains a macOS job, which `ci-ok` requires: a change that breaks the darwin branches cannot be merged.
- Until a person has used it, macOS stays behind an explicit opt-in, and the documentation says so.
- Coverage is measured on Linux only (kcov), as before. Code that runs on macOS only is marked `# darwin-only` (a line) or `# darwin-only {` … `# darwin-only }` (a region), and is left out of that figure: it runs on the macOS runner instead. Without this, every darwin branch would lower the Linux figure, and floors are never lowered.
- Lint runs on Linux only, with the distribution's fixed versions. On macOS, Homebrew's newer shfmt formats differently, so the same code would pass on one and fail on the other at each Homebrew update. The macOS job runs the tests that do not install modules, and more with each milestone.
- The newer shellcheck still contributed: SC2337 (a pipe into `grep -q` under `pipefail` fails at random) found 16 such pipes. `make lint` now refuses the pattern itself, whatever shellcheck version runs it.

## Evidence

The macOS CI job (`make ci-macos` on `macos-15`). `tests/platform.test.sh` runs there and checks the following on the real system:

- the file modes, the special bits included;
- the owner;
- the login shell, against the account database (`getent` / `dscacheutil`);
- the hash and the date;
- a lock held by another process that times out;
- that a failing lock tool stops the run.

With a fake `uname`, it also checks the refusal without the opt-in, reading with it, and that a write is refused.

`tests/lib.test.sh` runs there too. It covers `copy_exact` (a link copied as a link) and `move_into_place` (a link to a directory replaced, not followed).

Not yet run on a Mac, only reasoned:

- the lock's error path (a file system without locks, exit 4);
- the two refusals of `copy_exact` / `move_into_place`;
- `dscacheutil` for a network account;
- `ps -E` missing a process started with an empty environment.
