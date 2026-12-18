# 0030. AI agents: one source of rules, secrets denied, no attribution

- Status: Accepted
- Date: 2026-12-18

## Context

AI coding agents (Claude Code, Codex) now work in this repository and on this machine. The threat model names code running as the user — agents included — as the most likely adversary to the SSH keys, the age identity and `local.env` ([ADR 0009](0009-passphrase-policy.md)). The repository had no instructions for agents, nothing that kept them away from secrets, and Claude Code's default adds a `Co-Authored-By` trailer that the owner does not want.

Facts that shape the design, from Claude Code's documentation (version 2.1.332 is installed) and Codex 0.174's own binary:

- Claude Code reads `AGENTS.md` only when no `CLAUDE.md` exists; `CLAUDE.md` can import a file with `@path`.
- Codex reads `AGENTS.md` in a project and global instructions from `~/.codex/AGENTS.md`.
- Permission arrays from user and project settings are merged; a deny anywhere beats an allow anywhere; project `deny` and `ask` apply before the folder is trusted.
- A `Read(...)` deny rule blocks Claude Code's file tools and the shell readers it recognises (`cat`, `head`, `sed`…), but not a program that opens the file itself. It reduces exposure; it is not enforcement.
- `attribution: {"commit": "", "pr": ""}` turns off both attribution lines (`includeCoAuthoredBy` is deprecated).

## Decision

- **`AGENTS.md` is the one source of rules** for every agent: commands, hard rules (never change the real `$HOME` without asking, never read secrets, no personal data, `lib/fs.sh` and `lib/validate.sh` only, fail closed, no `sudo`, never weaken a safety default), definition of done, commit rules. It links to the docs instead of repeating them. `CLAUDE.md` imports it and adds only what is specific to Claude Code.
- **Project settings (`.claude/settings.json`, committed):** allow the tests and the read-only commands; always ask before `./install`, `./restore`, `make hooks`, `git push`, `git tag`, `systemctl --user`; deny the file tools access to private keys, the age directory, `local.env`, `gh`'s token file and `.env` files; no attribution.
- **Review and scaffolding for agents:** an `invariant-reviewer` subagent reviews a change against the invariants and the threat model; `/new-module` and `/new-adr` follow the repository's contracts.
- **The `agents` module carries the same protection to every machine**, for the agents present (their command or directory):
  - `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md` get a managed block — the engine's machine-wide rules (`agents/base.md`: secrets, ask first, git identity, safety checks, honest reports) followed by each profile layer's `agents/instructions.md` (this repository's layer: language, no attribution, commit style). The agents write these files too, so everything below the block is kept, as with `~/.zshrc`.
  - `~/.claude/settings.json` is **merged**, never replaced: the user's settings first, then `agents/claude-settings.json` (the secrets deny list) and each layer's fragment (this layer: attribution off). Objects merge, arrays are united without duplicates, other values from the repository win. The file is rewritten only when its meaning differs (Claude Code reformats it), and with mode 600. Invalid JSON stops the install rather than being overwritten.
  - The doctor checks the managed blocks and a deny list written into the module itself — not read from the file being deployed — so a change to that file cannot also change what is checked.
- Human contributors get `CONTRIBUTING.md` (workflow, gates, compatibility, releases) and `SECURITY.md`.

## Consequences

- A deny rule removed from the repository stays in `~/.claude/settings.json` (the merge cannot tell it from a rule the user added); remove it there by hand.
- Codex gets the rules as instructions only: this module does not manage Codex's sandbox or approval settings.

- An agent working here knows the rules without being told each time, and cannot be pre-approved to change the machine.
- The secrets deny list lowers accidental exposure only; the passphrase policy remains the real protection for keys, and the threat model keeps agents with shell access as a residual risk.

## Evidence

`tests/agents.test.sh`, module part, in a throwaway `$HOME`: the user's theme, allow rules and own deny rule survive the merge; the managed deny rules and the attribution setting are added without duplicates; mode 600; the user's notes below the block survive; both agents' files carry the engine's and the layer's rules; a second install, and a reformatted `settings.json`, change nothing; a hand-removed deny rule fails the doctor and is restored by install; invalid JSON is refused and left untouched; without either agent, nothing is created. Mutants *agents: private keys not denied* and *agents: rules not deployed to Claude Code* die for their own reasons.

`tests/agents.test.sh`, repository part: `CLAUDE.md` imports `AGENTS.md`; both stay under 200 lines; the settings are valid JSON with the deny, ask and attribution entries; no command that changes the machine is in `allow`; subagents and skills have their frontmatter on line 1 with the required fields.
