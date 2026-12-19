# 0041. `dotfiles update`: only to a verified release

- Status: Accepted
- Date: 2026-12-19

## Context

A machine set up by the bootstrap runs a release whose tag was verified against the release keys (ADR 0037). Updating it meant `git pull --ff-only && ./install`. That moves the engine to whatever `main` is, which is not a release and has no verified signature.
For a person who develops the engine itself, the same commands could also move a development checkout in ways they did not intend.

## Decision

- **`dotfiles update`** fetches the tags, takes the newest `vX.Y.Z`, and verifies its signature against `.github/allowed_signers` of the engine that runs now, which is the same trust anchor the bootstrap embeds. It then fast-forwards `main` to that tag and runs the new engine's `./install` and `./doctor`.
- **It never rewrites history and never guesses.** It refuses, and says why, when the engine:
  - is not a git clone;
  - is on another branch;
  - has uncommitted changes;
  - has commits that the release does not, i.e. a development checkout. git is the tool for that.
- **Breaking changes** (a `**Breaking:**` entry in the CHANGELOG between the two versions) need a confirmation. Without a terminal they need `--yes`, after the Upgrading notes are read.
- **Options:** `--dry-run` prints the plan and changes nothing (the fetch updates only the remote-tracking refs). `--edge` takes `main` instead of a release, and says that it is neither a release nor verified.
- `./doctor --online` points to `dotfiles update` when a newer release exists.

## Consequences

- Updating a machine is one command with the same guarantee as setting it up: only a release signed by a known key runs.
- A development checkout is never moved by it. Its owner keeps using git.
- A new release signer must be added to `.github/allowed_signers` (and the bootstrap) in a release signed by an existing key, before it signs a release. Otherwise engines that trust only the old key refuse the update.

## Evidence

`tests/update.test.sh`, with an origin re-signed by a test key that its own `.github/allowed_signers` lists (no test hook), checks that:

- nothing new is reported;
- a dry run plans and changes nothing;
- a new release is verified, fast-forwarded, installed and checked;
- a release signed by an unknown key is refused and nothing changes;
- a breaking release needs `--yes`;
- uncommitted changes, another branch and local commits are each refused, and the local commit is untouched;
- `--edge` moves to `main` and says so.
