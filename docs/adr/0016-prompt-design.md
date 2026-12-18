# 0016. Prompt: any font, theme colours, the repository's identity

- Status: Accepted
- Date: 2026-12-17

## Context

The prompt is read thousands of times a day, on the laptop's terminal, in IDE terminals, over SSH and in screenshots shared with others. With several identities per machine, the most costly mistake it can prevent is a commit made as the wrong identity. Prompts built on Nerd Font icons render as boxes wherever that font is missing, and hex colours tuned for one background are unreadable on another.

## Decision

- Starship, with an explicit module list (no `$all`): it only does what is listed, and upgrades do not change it. `command_timeout` 500 ms and `scan_timeout` 30 ms bound the worst case.
- **Any font**: only standard Unicode (`❯ ↑ ↓ » · …`) and words (`on`, `as`, `took`, `node`); `tests/starship.test.sh` rejects private-use code points.
- **Theme colours**: a semantic palette (`path`, `vcs`, `identity`, `runtime`, `ok`, `warn`, `error`, `muted`) mapped to the 16 ANSI colours, which the terminal theme defines.
- **Identity**: the identity module writes `dotfiles.identity = <id>` into each identity's git config; the prompt prints `as <id>`. A repository where no `user.email` resolves prints a red `no identity`. The id is shown instead of the e-mail domain: it is what the registry calls the identity, and screenshots do not leak client domains.
- Runtimes appear only in projects that declare them (`package.json`, `.nvmrc`, …), not for any stray source file; a production Kubernetes context is red.
- One line of context plus a line for input; no right prompt, so copied commands and IDE terminals stay clean.
- The config lives at starship's default path; `STARSHIP_CONFIG` is not used, and the doctor fails if zsh sets it.
- Rejected:
  - a Nerd Font requirement — the font would become a dependency of every terminal on every machine;
  - hex colours — they tie the prompt to one background;
  - showing the e-mail address — too long, and it leaks client domains in screenshots.

## Consequences

- The prompt looks the same everywhere and needs nothing beyond `starship`.
- It is plainer than an icon theme: text labels instead of logos.
- `dotfiles.*` is reserved in registry extras.

## Evidence

`tests/starship.test.sh` (install, then render): `as personal` under `~/Workspace/personal`, `as globex` under `~/Workspace/clients/globex`, `no identity` elsewhere, no identity segment outside repositories, no config warnings. `git-ssh-doctor` checks `dotfiles.identity` per directory; mutants killed: "identity not recorded for the prompt", "STARSHIP_CONFIG override", "starship: invalid config".
