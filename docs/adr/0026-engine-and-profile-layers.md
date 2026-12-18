# 0026. Engine and profile layers

- Status: Accepted (amends 0002, 0005, 0021)
- Date: 2026-12-18

## Context

The repository mixed two kinds of content. The **engine** — `lib/`, the modules, the doctors, the tests — is the same for anyone. The **data** — who the identities are (logins, organisations, directory layout), which SSH hosts exist, which self-hosted forges are pinned — belongs to one person. Mixed, nobody else could use the engine without forking it and editing the data in place, and an organisation could not hand its members a baseline (its forge, its identity, its servers) that their own data then adds to.

## Decision

- The data lives in **profile layers**. A layer is a directory with any of `identity/<id>.conf`, `ssh/hosts/<name>.conf.tmpl`, `ssh/keys.conf`, `ssh/known_hosts.pinned`, `local.env.example` (`lib/profile.sh`).
- `PROFILE_PATH` in `local.env` (or the environment) lists the layers, base first, `:`-separated: absolute, `~/…`, or relative to the repo. Default: `profile`, the layer inside this repository, which holds this repository's own data.
- **Layers add, never override.** The same identity or host file in two layers stops the install; all the existing cross-identity rules (one default, unique tags and directories) apply across layers. A layer must be owned by the user or by root (an organisation layer installed system-wide).
- The engine keeps the GitHub and GitLab host keys (`ssh/known_hosts.pinned`, `make refresh-hostkeys`); a layer pins its own forges. The deployed `~/.ssh/known_hosts.pinned` is the engine's keys followed by every layer's.
- `local.env` names come from the engine's `local.env.example` and every layer's; a missing value is prompted with the hint from whichever example declares it.

## Consequences

- Someone else uses the engine by replacing `profile/` in a fork, or by keeping their data in a private repository and pointing `PROFILE_PATH` at it.
- An organisation publishes a profile (its identity, forge pins, servers); members set `PROFILE_PATH=~/src/<org>-profile:profile`.
- Layers outside the repository are not covered by the repository's privacy test or CI: their owners test them (`./install --dry-run`, `./doctor`).
- A layer can add identities and hosts but cannot change the engine's safe defaults: the registry's reserved keys and the host template lint apply to every layer.

## Evidence

`tests/profile.test.sh`: an external organisation layer adds an identity (with its own forge pin and `local.env` name) and a host; both are deployed and pass the doctor. The same identity in two layers, a layer that is not a directory and a duplicated layer are refused. The other tests run unchanged against `profile/`.
