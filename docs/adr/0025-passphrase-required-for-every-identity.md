# 0025. Every git identity key requires a passphrase

- Status: Accepted (supersedes the `id_ed25519_personal` row of 0009)
- Date: 2026-12-18

## Context

ADR 0009 made the personal key's passphrase optional. That key pushes to personal repositories **and** signs commits (ADR 0004: the key that pushes is the key that signs), so a copy of the unencrypted file is enough to publish *Verified* commits in the owner's name. The threat 0009 names — code running as the user — does not depend on which identity a key belongs to. The cost 0009 accepted for the client key (one unlock per login, through gcr) is the same for every key.

## Decision

- `passphrase = required` for every identity in the registry, the default identity included. `git-ssh-doctor` enforces it as before.
- The test fixtures use an encrypted personal key, loaded into the test agent like the client key.

## Consequences

- One more key to unlock per login (gcr unlocks both with the keyring, or `ssh-add -t 10h` once).
- An existing unencrypted personal key now fails `./doctor`: `ssh-keygen -p -a 100 -f ~/.ssh/id_ed25519_personal` adds a passphrase in place (the public key, and so every registration and signature, is unchanged).

## Evidence

`tests/e2e.test.sh` and `tests/multi-account.test.sh` sign commits with both encrypted keys through the agent; the doctor's passphrase checks pass.
