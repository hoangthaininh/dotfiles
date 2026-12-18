# 0033. Restart the public versions at 0.1.0; 0.y.z while the contract settles

- Status: Accepted (amends 0031, 0032)
- Date: 2026-12-18

## Context

The engine was published as 2.0.0 — a number inherited from two private releases in two days (0.1.0, 1.0.0) and one real break (the profile leaving the engine). The contract is still moving: a bootstrap, an identity wizard and a profile schema are next. Semantic Versioning has a range for exactly this — 0.y.z, initial development, where the public API should not be considered stable — and the engine was not in it.

The public repository was a few hours old when this was decided: no stars, forks, watchers, clones, views or releases; its only user was the owner's machine. The release tag was not yet immutable.

## Decision

- **The public history restarts at 0.1.0**, from a new root commit: the `v2.0.0` tag and the two commits after it were removed from the public repository before anyone depended on them. The private predecessor keeps its own history and tags (renamed `legacy-*` there, so that no name is shared).
- **While in 0.y.z** (amending ADR 0032): a `**Breaking:**` entry (with `### Upgrading`) raises the **minor** number (0.1.4 → 0.2.0); everything else — fixes, hardening and new capabilities — raises the **patch** number. A release tool never leaves 0.y.z by itself.
- **1.0.0 is a decision**, recorded in its own ADR and made with `tools/release --to 1.0.0`, once the contract has stopped breaking for a while (at the earliest after the bootstrap and the identity wizard). From 1.0.0 the rules of ADR 0032 apply unchanged.
- The first release (no tag yet) is 0.1.0 by definition.

## Consequences

- Version numbers stay small and steady while the engine changes fast, and say honestly that the contract is not frozen.
- Removing a published tag and rewriting a public branch is acceptable only because nobody had used either; once release tags are immutable (ADR 0034) this cannot be done again, and must not be.

## Evidence

Repository statistics on the day (GitHub API): 0 stars, 0 forks, 0 watchers, 0 clones, 0 views, 0 releases. `tests/release.test.sh`: no tag → 0.1.0 (with a link to its tag); from 0.1.4, Added → 0.1.5, Fixed → 0.1.5, Breaking + Upgrading → 0.2.0; `--to 1.0.0` from 0.3.2 → 1.0.0; `--to` an older version is refused; from 1.2.3 the 1.x rules still hold.
