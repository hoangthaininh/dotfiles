# 0007. Pin forge host keys in the repo

- Status: Accepted
- Date: 2026-12-17

## Context

On a fresh machine, the first connection to GitHub/GitLab would trust whatever host key is presented (TOFU) — exactly when nothing else is known. Fetching keys at install time would make installs depend on the network and leave no record when a forge rotates a key.

## Decision

- `ssh/known_hosts.pinned` is tracked. `ssh/refresh-hostkeys` (`make refresh-hostkeys`) rebuilds it: GitHub keys from `api.github.com/meta` over TLS; GitLab keys from `ssh-keyscan`, kept only if their fingerprint is in the list GitLab publishes (copied into the script by hand). Output is sorted and undated.
- For `github.com` and `gitlab.com`, the SSH config uses **only** the pinned file (`UserKnownHostsFile`), with `StrictHostKeyChecking yes` and `UpdateHostKeys no`.

## Consequences

- Installs are offline and deterministic.
- A key rotation becomes a reviewed, signed commit instead of a `yes` typed at a prompt.
- When a forge rotates keys, connections fail until `make refresh-hostkeys` + `./install`.

## Evidence

Measured: with the pinned file as a separate `UserKnownHostsFile`, a connection to github.com passes host verification (fails later at authentication, as intended) and writes nothing to `~/.ssh/known_hosts`; a corrupted pin gives `Host key verification failed`. All three published GitLab fingerprints matched the scanned keys. Killed mutants: "forges not pinned", "GitLab pin missing".
