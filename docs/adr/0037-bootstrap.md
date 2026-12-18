# 0037. A new machine in one command: a verifying, resumable bootstrap

- Status: Accepted (amends 0010)
- Date: 2026-12-18

## Context

Setting up a machine took eight manual steps and about 30 minutes: install git, clone (with a token while the repository was private), install packages, create keys, write `local.env`, run `./install`, register each key twice on GitHub, log `gh` in, verify. With the engine public, a signed and attested release on GitHub, profile layers and an identity wizard, every step can be automated except what only a person can do: choose a passphrase, log in to GitHub, decide which profile to use.

`curl … | bash` has known failure modes: a download cut short runs a partial script, and nothing checks what is run.

## Decision

- **One command:** `bash <(curl -fsSL https://github.com/hoangthaininh/dotfiles/releases/latest/download/bootstrap)` — the `bootstrap` file attached to the latest release (with checksums and provenance).
- **Safe to download:** the script is one function called on its last line, so a partial download runs nothing.
- **Runs only a verified release:** it clones the engine, selects the latest `vX.Y.Z` tag, and verifies the tag's SSH signature against the release keys **embedded in the bootstrap** (a copy of `.github/allowed_signers`; a test fails if the two differ). A tag no embedded key signed is refused before anything else runs. `--version main` takes the edge, unverified, and says so.
- **Steps, in order, each resumable** (a marker per finished step under `~/.local/state/dotfiles/bootstrap`; running the command again continues): packages (`git`, `gh`, then the modules' — the only `sudo`), engine, profile (`owner/repo` cloned with `gh`; `new` made with `dotfiles identity add`; `example` to try), keys (created with a passphrase on the terminal), `./install`, key registration (`dotfiles identity register`), login shell, doctor.
- **Unattended** (`--yes`, for company provisioning): nothing is asked, nothing outward happens unless requested (`--register`), and everything that needs a person is listed at the end instead.
- The engine is cloned on `main`, at the release, so `git pull --ff-only` updates it later.

## Consequences

- A new machine needs one command and the answers only its owner has.
- The trust anchor is the bootstrap file served by GitHub over TLS; from there, every step is verified. Adding a release signer means a new bootstrap (the embedded keys) and a new line in `.github/allowed_signers`, in the same commit.
- The bootstrap targets Ubuntu (apt); elsewhere it warns. Roles (desktop, server) come with the module contract v2.

## Evidence

`tests/bootstrap.test.sh`, in a throwaway `$HOME` with a local engine whose release tag a test key signed: the last line is `main "$@"`; the embedded keys equal `.github/allowed_signers`; `--dry-run` changes nothing; `--yes --profile example` verifies the release, leaves the engine on `main` at the tag, selects the profile, installs, and lists what is left; a second run skips finished steps; a tag signed by an unknown key is refused and nothing is installed. `.github/ci/bootstrap-real.sh` (CI job e2e): a new user with real `sudo` and apt runs the bootstrap end to end, with keys protected by passphrases in an agent, and the doctor reports no failure.
