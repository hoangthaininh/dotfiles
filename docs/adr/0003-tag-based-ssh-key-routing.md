# 0003. Choose SSH keys by tag, never by URL

- Status: Accepted; amended by 0023 (no `<forge>-<tag>` aliases; `IdentityFile none`) and 0048 (every identity tagged; the plain route is the machine's primary identity's)
- Date: 2026-12-17

## Context

The previous setup chose the client key by rewriting URLs (`url.<alias>.insteadOf`). That axis was fail-open:

1. `insteadOf` is case-sensitive: `https://github.com/globex-corp/x` was not rewritten.
2. An undeclared org fell back to the personal key.
3. With no `Host *` defaults, an alias that forgot `IdentityFile` let the agent offer **every** key; gcr advertises all `~/.ssh/*.pub`, and GitHub accepts the first valid one.
4. `core.sshCommand = ssh -i <key>` only *prepends* a key; the personal key stayed as a fallback.

## Decision

- Each tagged identity sets `core.sshCommand = ssh -P <tag>` (OpenSSH ≥ 9.4).
- SSH routes match on the tag: `Match host github.com tagged globex`.
- The default identity matches only the real forge name with no tag: `Match host … originalhost … !tagged *`.
- `Host *` (last) sets `IdentitiesOnly yes`; keys never use OpenSSH default names, so a route that matches nothing offers nothing.
- `insteadOf` remains only as an https→ssh convenience.

## Consequences

- Key choice follows the directory, like the email does.
- Inside a client directory every Git SSH operation uses the client key, including public third-party repos (harmless). A repo granted only to the personal account is refused there — the correct, visible failure.
- A repo outside every identity directory still *fetches* with the personal key; it cannot commit (0004).

## Evidence

Measured with `ssh -G`: `-P globex github.com` → globex key only; `github.com` → personal only; `-P typo github.com`, `-P globex gitlab.com` and an alias with only `HostName github.com` → no key. `-i <globex>` + URL `github.com` → globex **and** personal (the old fallback). `insteadOf` with `globex-corp` → not rewritten. Encoded in `bin/git-ssh-doctor` and killed mutants "sshCommand without tag", "default route without originalhost", "drop Host * defaults".
