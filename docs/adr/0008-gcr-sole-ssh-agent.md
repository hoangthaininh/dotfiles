# 0008. gcr is the only SSH agent on the desktop

- Status: Accepted
- Date: 2026-12-17

## Context

Ubuntu 26.04 enables three user-level agents: `gcr-ssh-agent.socket` (`$XDG_RUNTIME_DIR/gcr/ssh`), `ssh-agent.socket` (`$XDG_RUNTIME_DIR/openssh_agent`) and `gpg-agent-ssh.socket` (only active with `enable-ssh-support`, off by default). The first two both run `systemctl --user set-environment SSH_AUTH_SOCK=…`; whichever starts last wins, so the socket can change between logins.

gcr is a proxy in front of a real `ssh-agent` (`$XDG_RUNTIME_DIR/gcr/.ssh`). It asks for passphrases with a GNOME dialog, which also works when Git is run by an IDE without a terminal.

## Decision

- The `ssh` module disables and masks `ssh-agent.socket` when gcr is present, sets `SSH_AUTH_SOCK` to gcr, and prints how to undo it. Skipped with `--no-systemd`, and on machines without gcr.
- The doctor warns if `SSH_AUTH_SOCK` is not gcr, if `ssh-agent.socket` is enabled, or if gpg-agent's SSH support is on.

## Consequences

- One deterministic agent per login.
- Headless machines (no gcr) keep their agents untouched; use `AddKeysToAgent` there.

## Evidence

Measured on Ubuntu 26.04: both units' `ExecStartPost` set the variable; `gpgconf` showed `enable-ssh-support` empty. `ssh-add -t 600` through the gcr socket reached the backend with the lifetime applied.
