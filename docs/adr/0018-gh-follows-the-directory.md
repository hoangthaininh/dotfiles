# 0018. gh uses the directory's GitHub account, through a token per process

- Status: Accepted (extends 0013); amended by 0023 (absolute PATH entries only, account-free commands, symlinked directories) and 0048 (the primary's account outside the identity directories; refused in a guarded repository)
- Date: 2026-12-17

## Context

Git follows the directory's identity (ADR 0002, 0013), but `gh` authenticates with API tokens and uses one *active* account. In a client directory, `gh pr create` or `gh repo clone` of a private client repository therefore ran as whichever account was last switched to. Mistakes are silent: issues and pull requests opened as the wrong user, or "repository not found" on clone.

gh 2.40+ stores several accounts per host and can print any one's token without switching (`gh auth token --user`). It honours `GH_TOKEN` over its stored accounts.

## Decision

- A registry field, `github = <login>`, names the identity's GitHub account. It is optional, single, must be a valid login, and requires `forge = github.com`. The identity module writes it as `dotfiles.github` into the identity's git config.
- Because `includeIf` needs a repository, the module also writes `~/.config/dotfiles/identities.tsv` (directory → identity → login). Tools use it outside repositories, such as `gh repo clone` in a client directory, with the same rule: the most specific directory wins.
- `~/.local/bin/gh` is a wrapper (`bin/gh-identity`) ahead of the real gh on `PATH`, installed only while a real gh exists and never over a real binary. It resolves the login from git config inside a repository, else from the map, and runs the real gh with `GH_TOKEN` set **for that process only**.
- Passed through unchanged:
  - directories without an identity or without a login;
  - `gh auth …`;
  - an explicit `GH_TOKEN`/`GITHUB_TOKEN`;
  - `GH_HOST` other than github.com.
- Fail closed: if gh is not logged in to the directory's account, gh does not run, and the message says how to log in.
- Rejected:
  - `gh auth switch` on `cd` — global state, races between terminals, and scripts and IDEs are not covered;
  - a `GH_CONFIG_DIR` per identity via direnv — every account must log in again per config directory, `.envrc` files in every identity directory must be allowed, and shells without direnv are not covered;
  - inferring the login from `user.name` — a display name is not an account.

## Consequences

- `gh` behaves like git: the directory decides, in shells, scripts, git hooks and IDE terminals alike.
- One extra `gh auth token` call per command (about 20 ms, from the keyring).
- `gh -R other-owner/repo` still runs as the directory's account. To act as another account, run it from that account's directory or set `GH_TOKEN`.
- Editor GitHub extensions keep their own logins (documented limitation).

## Evidence

`tests/gh.test.sh`, with a fake gh that records the token it receives:

- each identity directory gets its account's token, inside a repository and outside one;
- nested directories, a default nested in a catch-all and an identity without a login resolve as specified;
- `gh auth`, an explicit `GH_TOKEN` and another `GH_HOST` pass through;
- arguments are preserved;
- a missing login fails closed without running gh;
- a real `~/.local/bin/gh` is never replaced.

`tests/multi-account.test.sh` refuses an invalid login and a login without github.com.
Mutants killed:

- gh account not recorded;
- wrapper ignores the directory;
- no identity outside a repository;
- wrapper redirects `gh auth`.
