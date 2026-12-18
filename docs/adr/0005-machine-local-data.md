# 0005. Keep machine-local data outside the repo

- Status: Accepted
- Date: 2026-12-17

## Context

Some values are personal or describe private infrastructure: emails, the company Mac's tailnet hostname and login. Commit metadata already carries the personal email, so hiding it is not the point. The point is that the repo stays shareable (or publishable) without exposing client relationships or the tailnet, and that per-machine values do not need a commit.

## Decision

- Such values live in `~/.config/dotfiles/local.env` (mode 600), documented in `local.env.example`.
- The file is **parsed** (`NAME=value`), never sourced. The environment overrides it.
- Templates reference values as `{{ NAME }}`; an undefined or empty value is an error.
- `./install` prompts for a missing value when interactive and saves it; otherwise it stops.
- `tests/privacy.test.sh` (also the pre-commit hook) rejects real e-mail addresses, tailnet hostnames and private keys in any file the repo would commit.

## Consequences

- A new machine needs three or four values typed once.
- Client organisation names remain in the registry; the repo is private (decision of 2026-12-17). Making it public would need a review of `identity/registry/`.

## Evidence

`tests/lib.test.sh` (a code line in `local.env` is rejected and not executed; undefined template variables fail). Privacy test verified against a planted e-mail address and tailnet hostname.
