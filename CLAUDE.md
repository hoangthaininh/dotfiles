# CLAUDE.md

@AGENTS.md

## Claude Code specifics

- Project permissions are in `.claude/settings.json` (committed): the test and read-only commands are allowed, `./install` and `git push` always ask, secrets are denied to the file tools. Machine-wide rules come from the `agents` module (`~/.claude/settings.json`).
- A `Read` deny rule blocks the file tools and common shell readers (`cat`, `head`, `sed`…), not every program: rule 2 of AGENTS.md still applies to every command you run.
- `/agents`: `invariant-reviewer` reviews a diff against the invariants and ADRs before a commit.
- Skills: `/new-module`, `/new-adr` scaffold a module or an ADR the way this repository expects.
