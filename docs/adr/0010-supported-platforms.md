# 0010. Linux only; Ubuntu 26.04 is the tested target

- Status: Accepted; amended by 0020 (OpenSSH ≥ 9.4 suffices since `Match sessiontype` left with the Mac) and by 0043 (macOS, experimental)
- Date: 2026-12-17

## Context

The configuration relies on OpenSSH ≥ 10.0 (`Match sessiontype`), Git ≥ 2.36 and GNU-compatible tools (`stat -c`, `sort -V`, `mapfile`). macOS ships bash 3.2 and BSD tools. The company Mac is administered by someone else and sits on the other side of the trust boundary.

Ubuntu 26.04 replaces GNU coreutils with uutils and sudo with sudo-rs; everything here was run against those.

## Decision

- Supported: Linux with bash ≥ 5, OpenSSH ≥ 10.0 (≥ 9.4 since ADR 0020), Git ≥ 2.36. Tested in CI: Ubuntu 26.04 (`ubuntu:26.04` container).
- `./install` refuses older OpenSSH, because one unknown keyword invalidates the whole `~/.ssh/config`.
- macOS is out of scope. Individual files (e.g. a future `tmux.conf`) may be copied there by hand.

## Consequences

- No portability shims. Ubuntu 24.04 (OpenSSH 9.6) needed manual changes until ADR 0020; since then it is expected to work, untested.
