# 0032. Versioning and releases: a SemVer contract, released often, mostly as patches

- Status: Accepted (amends the release steps in CONTRIBUTING.md); amended by 0033 (0.y.z rules) and 0034 (CI publishes releases)
- Date: 2026-12-18

## Context

The engine went from 0.1.0 to 1.0.0 to 2.0.0 in two days. 1.0.0 was a label put on a reviewed state after the fact; 2.0.0 was a real break (the profile left the engine). With no rule for which number to raise, every large piece of work looked like a major release — and the engine will keep changing continuously.

How Claude Code releases (its changelog, its releases page and its documentation, read on 2026-12-18):

- Versions are `2.1.x`: the first two numbers stay put for long periods while the patch number moves about once a day (13 versions in 10 days, sometimes three in a day). Patch versions carry features as well as fixes.
- Breaking changes do not raise the major number: they are marked in the entry itself (`Changed (breaking) …`), and upcoming ones are announced with a date (`Changed soon (January 5, 2027 or later): …`). A fixed regression names the version that introduced it.
- Two release channels: `latest`, and `stable` — a version about a week old that skips releases with major regressions. Users can pin a minimum version.
- GitHub releases are immutable, and every release ships a signed manifest.

The lesson: a version number tells users about **compatibility**, not about how much work went in. Continuous change is released as small, frequent steps; safety comes from a channel that lags, not from big numbers.

## Decision

- **The contract stays SemVer** — what a machine or a script can depend on: the registry and profile layer format, `local.env` names, command-line options, the `doctor --json` schema.
- **Which number moves is decided by the changelog**, written by a person, and cross-checked against the commits:
  - **PATCH** by default: fixes, hardening, new doctor checks, docs, anything internal.
  - **MINOR** when *Unreleased* has an `### Added` section: a capability users can start to depend on (a module, an option, a `local.env` name, a JSON field).
  - **MAJOR** only for an entry starting `**Breaking:**`, which must come with an `### Upgrading` subsection. Breaks are avoided by deprecating first (`Deprecated (removal in X.0.0, not before <date>)`, a warning from `./install`) and migrating data automatically, so that a major release is rare.
  - A `feat` commit without an Added entry, or a breaking commit (`type!:`, `BREAKING CHANGE`) without a Breaking entry, stops the release.
- **Changelog entries** keep the Keep a Changelog sections and borrow Claude Code's markers: `**Breaking:**`, `Deprecated (removal in …)`, `(regression in X.Y.Z)`. Each entry starts with a verb and is written for users; purely internal changes stay out.
- **Channels:** `main` is the edge; the latest tag is stable. A tag is cut only when CI has passed for that commit and `./doctor --online --sign` is clean on a real machine — the "soak" a stable channel provides. The bootstrap (M4) installs the latest tag.
- **Releases are made by a tested script in the repository** (`tools/release`, `make release` / `make publish`): it checks the preconditions (on `main`, clean, equal to `origin/main`, CI green), computes the version, dates the changelog section, and creates a **signed** release commit and a **signed** annotated tag whose message is the release notes — then stops. Publishing (`--publish`: an atomic push of `main` and the tag, and a GitHub release from the same notes) is a separate, explicit step. No bot: a bot's commits would not carry the owner's signature, which `main` requires.
- **CI checks every pushed tag**: annotated, a dated section in `CHANGELOG.md`, reachable from `main`.
- **The version is visible**: `./install --version`, `./doctor --version` (from `git describe`), a `version` field in `doctor --json`, and `doctor --online` reports a newer release.
- **Releases are immutable**: release tags cannot be moved or deleted (a tag ruleset), GitHub releases are immutable — the bootstrap pins tags, so a tag must mean one thing forever.

## Consequences

- Most releases are `2.0.x`; a minor version marks a new capability; a major version is an exception that comes with a migration.
- A release needs a written changelog first; a commit history alone cannot produce one.
- Releasing stays a deliberate act by the owner, from the owner's machine and key.

## Evidence

`tests/release.test.sh`, in a throwaway repository with a throwaway signing key: Fixed only → patch, Added → minor, Breaking + Upgrading → major; the changelog gets a dated section under an empty *Unreleased* and both links; the release commit and the annotated tag are signed and the tag carries the notes; `--check-tag` accepts it. Refused: Breaking without Upgrading, a breaking commit without a Breaking entry, a `feat` commit without Added, an empty *Unreleased*, uncommitted changes, a branch other than `main`, an unsigned tag (and none is left behind). `--dry-run` changes nothing. Removing the Upgrading rule makes the test fail. `dotfiles_version` reports the tag, the distance past it, `-dirty` and `unknown`; `semver_gt` orders 2.0.10 after 2.0.9.
