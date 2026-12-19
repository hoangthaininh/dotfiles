# Contributing

How to work on this repository: set up, change, test, document and release.
The rules for AI agents are in [AGENTS.md](AGENTS.md); they apply to people too.

## Set up

```bash
sudo apt install -y shellcheck shfmt make gitleaks ruby-mdl codespell kcov jq
make hooks          # pre-commit: privacy, secrets, doc links, lint
make check          # must pass before you start, too
```

The tests never touch your real `$HOME`: each one builds a throwaway home, and fails if it leaves a file or a process behind. A run also fails if the repository is not as it found it (a stray file, a socket, a changed tracked file).

## Workflow

1. Branch from `main`.
2. Reproduce first: for a bug, write the test that fails; for a new invariant, write the doctor check **and** a mutant that the check kills.
3. Change the code, following [docs/conventions.md](docs/conventions.md) and, for a module, [docs/modules.md](docs/modules.md).
4. `make check-fast` while you work; `make check` and `make coverage` before you commit.
5. Update, in the same commit: the docs, `local.env.example` (engine) or a profile's `local.env.example`, an ADR for any non-obvious decision, and *Unreleased* in [CHANGELOG.md](CHANGELOG.md).
6. Commit with a [Conventional Commits](https://www.conventionalcommits.org/) message; one logical change per commit; no AI attribution lines.

## Quality gates

`make check` and CI enforce all of these; none is optional.

| Gate | Tool |
|---|---|
| Shell lint and format | shellcheck (with the optional checks in `.shellcheckrc`), shfmt; `zsh -n` for zsh |
| Docs | markdownlint (`.mdl-style.rb`), codespell, link and anchor check |
| Behaviour | unit, end-to-end, idempotency, multi-account, profile, secrets, restore and report tests |
| Interactive use | keys typed into a real zsh on a pseudo-terminal (`tests/interactive.test.sh`): history search, word deletion, Tab completion, the history filter |
| Doctor checks | mutation tests: every invariant has a mutant that must die for its own reason |
| Coverage | kcov, with a floor that only goes up |
| Privacy and secrets | privacy test, gitleaks (staged changes and every commit) |
| Real conditions | CI runs end to end as a real user with a real `$HOME`, umask 002 |

## Compatibility and versions

Versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for the **contract** — what machines and scripts depend on: the identity registry and profile layer format, `local.env` names, command-line options, and the `doctor --json` schema (which also has its own `schema` number).
The number that moves is decided by *Unreleased* in [CHANGELOG.md](CHANGELOG.md) ([ADR 0032](docs/adr/0032-versioning-and-releases.md)):

| Changelog has | While 0.y.z (now, [ADR 0033](docs/adr/0033-restart-at-0.1.0.md)) | From 1.0.0 |
|---|---|---|
| a `**Breaking:**` entry (needs `### Upgrading`) | **minor**: 0.1.4 → 0.2.0 | **major**: 1.4.2 → 2.0.0 |
| an `### Added` section | patch: 0.1.4 → 0.1.5 | **minor**: 1.4.2 → 1.5.0 |
| anything else (Fixed, Changed, Security…) | patch | patch |

1.0.0 is a decision recorded in an ADR, made with `tools/release --to 1.0.0`; the tool never leaves 0.y.z by itself.

Avoid breaking changes: deprecate first (`Deprecated (removal in <version>, not before <date>)` and a warning from `./install`), and ship what migrates existing data.

### Writing the changelog

- Add entries under *Unreleased* in the same commit as the change, in the sections Added, Changed, Deprecated, Removed, Fixed, Security.
- Write for users and start with a verb; leave purely internal changes out.
- Markers: `**Breaking:**` at the start of an entry; `Deprecated (removal in X.0.0, not before <date>)`; `(regression in X.Y.Z)` on a fix for something a release broke.
- Commit types must agree: a `feat` commit needs an Added entry; `type!:` or a `BREAKING CHANGE` footer needs a Breaking entry. The release script stops otherwise.

## Releases

Release from `main` when it has user-visible changes, CI has passed, and `./doctor --online --sign` is clean on a real machine — the latest release is what every new machine installs.

```bash
make acceptance           # this commit, set up as the README says — before releasing it
tools/release --dry-run   # the next version and its notes; changes nothing
make release              # signed release commit + signed annotated tag, locally, then the acceptance test on it
make publish              # the acceptance test again, then push main and the tag together; CI does the rest
```

`make release` refuses unless you are on `main`, with nothing uncommitted, `main` equal to `origin/main`, and CI green for it.
**Nothing is published that was not set up locally first, the way a person would:** `tools/acceptance` runs the tag's own bootstrap through a pipe, as `bash <(curl …)` does, verifying the tag with the release keys embedded in it (no test hook for keys), in a throwaway `$HOME`, and requires a clean doctor; `make publish` pushes only after it passes. `make acceptance` does the same for the current commit before any release, in a clone tagged with your key.
**A number is never reused** ([ADR 0044](docs/adr/0044-release-numbers-never-reused.md)): a candidate that fails acceptance is abandoned (`tools/release --abandon "<reason>"`, which `make release` and `make publish` run themselves). Its number goes into `.github/release-skipped`, and the next release skips it, so the published tags may have gaps.
On the tag, the release workflow verifies the signature against [.github/allowed_signers](.github/allowed_signers), runs CI again, and publishes the GitHub release with a source archive, `SHA256SUMS` and build provenance ([ADR 0034](docs/adr/0034-ci-cd.md)).
Release tags and releases are immutable: a bad release is fixed by the next one.

## CI

Every job runs a `make ci-*` target in `ubuntu:26.04`; `make ci-local` runs them all the same way on your machine (needs docker). `ci-ok` is the required check.

| Job | Runs |
|---|---|
| workflows | actionlint and zizmor over `.github/workflows` |
| lint | shellcheck, shfmt, `zsh -n`, markdownlint, codespell |
| test | every test but mutation, under kcov (coverage floor) |
| mutation | every mutant must die for its own reason; three shards side by side (`MUTATION_SHARD=k/3`) |
| e2e | end to end as a real user, real `$HOME`, umask 002; the bootstrap as a new user with real `sudo` and apt |
| secrets | gitleaks over every commit |
| macOS (experimental) | on `macos-15`: the tests that do not install modules, with macOS's own BSD tools ([ADR 0043](docs/adr/0043-macos.md)) |

## Reporting a security problem

See [SECURITY.md](SECURITY.md) once the repository is public; until then, contact the owner directly.
