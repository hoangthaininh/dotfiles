# 0041. `dotfiles update`: only to a verified release

- Status: Accepted
- Date: 2026-12-19

## Context

A machine set up by the bootstrap runs a release whose tag was verified against the release keys (ADR 0037). Updating it meant `git pull --ff-only && ./install`. That moves the engine to whatever `main` is, which is not a release and has no verified signature.
For a person who develops the engine itself, the same commands could also move a development checkout in ways they did not intend.

## Decision

- **`dotfiles update`** takes the newest release origin offers, by exact name (`vX.Y.Z`; a name like `v0.0.9x` is never a candidate), and verifies it. It then fast-forwards `main` to that tag and runs the new engine's `./install` and `./doctor`.
- **What "verified" means, everywhere a release is run** (the bootstrap, `dotfiles update`, CI's release workflow, through one rule in `lib/version.sh`):
  - The tag is annotated and names itself: a signed tag object renamed to a higher version is not that version.
  - It points to a commit.
  - It is signed with an **SSH** key from the release list. OpenPGP and X.509 are switched off: for them `git verify-tag` would ask the user's gpg keyring and never read the list, so any key the keyring holds would pass. That was the case in 0.2.0–0.2.7.
- **The list** is the one embedded in the bootstrap, and for `dotfiles update` the `.github/allowed_signers` of the last release the engine runs. It is not taken from the working tree, so commits taken with `--edge` cannot add a key.
- **A verified release newer than the engine whose commit is older** (a misplaced or renamed tag) is refused, not reported as "up to date".
- **It never rewrites history and never guesses.** It refuses, and says why, when the engine:
  - is not a git clone;
  - is on another branch;
  - has uncommitted changes;
  - has commits that the release does not, i.e. a development checkout. git is the tool for that.
- **Breaking changes** need a confirmation, and without a terminal `--yes`, after the Upgrading notes are read. They are counted as `**Breaking:**` entries in the CHANGELOG files themselves, the target's against the engine's. No diff is involved, so colour or an external diff tool in the user's git config cannot hide one, and a missing CHANGELOG stops the update.
- **Options:** `--dry-run` prints the plan and changes nothing (the fetch updates only the remote-tracking refs). `--edge` takes `main` instead of a release, and says that it is neither a release nor verified, and that later updates keep trusting the last release's keys.
- If the new engine's install fails, the update says which version the engine is now and how to finish (`./install`, `./doctor`).
- `./doctor --online` points to `dotfiles update` when a newer release exists.

## Consequences

- Updating a machine is one command with the same guarantee as setting it up: only a release signed by a known key runs.
- A development checkout is never moved by it. Its owner keeps using git.
- A new release signer must be added to `.github/allowed_signers` (and the bootstrap) in a release signed by an existing key, before it signs a release. Otherwise engines that trust only the old key refuse the update.

## Evidence

`tests/update.test.sh`, with an origin re-signed by a test key that its own `.github/allowed_signers` lists (no test hook), checks that:

- an OpenPGP-signed tag whose key the keyring holds (which 0.2.7's check accepts) is refused;
- a signed tag object renamed higher is refused, and a malformed name is ignored;
- a release signed by a key that only an `--edge` commit added is refused;
- a breaking release still needs `--yes` with `color.ui = always`;

- nothing new is reported;
- a dry run plans and changes nothing;
- a new release is verified, fast-forwarded, installed and checked;
- a release signed by an unknown key is refused and nothing changes;
- a breaking release needs `--yes`;
- uncommitted changes, another branch and local commits are each refused, and the local commit is untouched;
- `--edge` moves to `main` and says so.
