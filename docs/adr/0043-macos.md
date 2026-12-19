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
  - On macOS, `install`, `doctor` and `restore` run only with `DOTFILES_EXPERIMENTAL_MACOS=1`, until a person has set up a real Mac with the engine (the acceptance test, by hand).
  - Without it, they refuse and say how to opt in.
  - Every darwin branch is tested on the macOS runner before it is merged (ADR 0039).
- **Milestones:**
  - P4.0: the seams' darwin branches and a macOS CI job.
  - P4.1: a bootstrap that starts under bash 3.2, then Homebrew.
  - P4.2: the modules (the Keychain, launchd, `pbcopy`, `path_helper`, case-insensitive identity directories, which get an ADR of their own).
  - P4.3: doctor and mutation tests on macOS.
  - P4.4: acceptance and documentation, then leave "experimental".
- **Version:** once P4.4 is done, consider 1.0.0 (`tools/release --to 1.0.0`, with an ADR). By then the profile format, the commands and both systems are stable.

## Consequences

- CI gains a macOS job, which `ci-ok` requires: a change that breaks the darwin branches cannot be merged.
- Until a person has used it, macOS stays behind an explicit opt-in, and the documentation says so.
- Coverage is measured on Linux only (kcov), as before.
- Lint runs on Linux only, with the distribution's fixed versions. On macOS, Homebrew's newer shfmt formats differently, so the same code would pass on one and fail on the other at each Homebrew update. The macOS job runs the tests that do not install modules, and more with each milestone.
- The newer shellcheck still contributed: SC2337 (a pipe into `grep -q` under `pipefail` fails at random) found 16 such pipes. `make lint` now refuses the pattern itself, whatever shellcheck version runs it.

## Evidence

The macOS CI job (`make ci-macos` on `macos-15`). `tests/platform.test.sh` runs there too, and it also checks the refusal without the opt-in and the opt-in itself (with a fake `uname`, on Linux).
