# AGENTS.md

Instructions for AI coding agents working in this repository (Claude Code, Codex and others).
Humans: start with [README.md](README.md) and [CONTRIBUTING.md](CONTRIBUTING.md).
This file states the rules; the linked documents hold the details — read them instead of guessing.

## What this repository is

A Linux workstation configuration (Ubuntu 26.04) built to be verifiable: modules install idempotently into `$HOME`, and doctors prove the result behaves as designed.
The engine (`install`, `doctor`, `restore`, `lib/`, the modules, `bin/`, `tests/`) is separate from the data it works on (profile layers, `local.env`).
Architecture: [docs/architecture.md](docs/architecture.md). Threat model: [docs/threat-model.md](docs/threat-model.md). Terms: [docs/glossary.md](docs/glossary.md).

## Commands

```bash
make check-fast     # lint + every test but the slow ones (about 30 s): run while working
make check          # lint (code, docs) + all tests (about 65 s): must pass before every commit
make coverage       # line coverage with a floor (needs kcov)
tests/run <name>    # one test file, e.g. tests/run identity validate
./install --dry-run # what ./install would change on THIS machine (read-only)
./doctor            # drift + invariants on THIS machine (read-only)
bin/dotfiles identity list   # identities and key status (read-only); add/remove change the user's profile: ask first
tools/release --dry-run  # the next version and its notes (read-only)
make ci-local       # every CI job in an ubuntu:26.04 container (docker; changes nothing here)
```

Tests are safe to run: each builds its own throwaway `$HOME` and fails if it leaves anything behind.

## Hard rules

These protect the user's machine, keys and identity. Do not break them, and do not work around them.

1. **Never change the user's real `$HOME` without asking.** `./install`, `./restore`, `make hooks` and anything under `systemctl --user` change the real machine: propose them, do not run them. `./install --dry-run`, `./doctor` and the tests are read-only or isolated and fine to run.
2. **Never read, print, copy or move secrets:** `~/.ssh/id_*` (private keys), `~/.config/age/keys.txt`, `~/.config/dotfiles/local.env`, any `.env`, `gh` tokens. Public keys (`*.pub`) are fine.
3. **No personal data in tracked files.** E-mails, hostnames and other machine values belong in `local.env`; identities and hosts belong in profile layers. Tests use `*.test.invalid`, `acme`, `alice`. `tests/privacy.test.sh` and gitleaks enforce this.
4. **Write to `$HOME` only through `lib/fs.sh`** in module code (`ensure_dir`, `link`, `put_file`, `put_block`, `remove_file`); never `cp`/`ln`/`rm` directly. Validate input only through `lib/validate.sh`.
5. **Fail closed.** On missing or doubtful input, `die` with an actionable message; never guess a value.
6. **No `sudo`** in any script. System packages go in `MODULE_DEPS` and the docs.
7. **Never weaken a safety default** (SSH `Host *` defaults, pinned host keys, fail-closed git identity, passphrase policy, reserved registry keys) to make something pass. If a rule is in the way, stop and ask.

## How to change things

- A module: follow [docs/modules.md](docs/modules.md) — contract, rules, and the tests every module must add.
- Shell style, docs style and commits: [docs/conventions.md](docs/conventions.md).
- Every invariant a doctor checks needs a mutant in `tests/mutation.test.sh` with the failure text that must kill it.
- Any non-obvious decision gets an ADR ([docs/adr/](docs/adr/README.md)); accepted ADRs are not rewritten — a new ADR supersedes.
- User-visible changes go under *Unreleased* in [CHANGELOG.md](CHANGELOG.md), with the markers in [CONTRIBUTING.md](CONTRIBUTING.md#writing-the-changelog): the release version is derived from them.

## Definition of done

- `make check` passes; `make coverage` stays above its floor.
- A bug fix comes with a test that fails without it (reproduce first).
- Docs, `local.env.example`, ADRs and the changelog are updated in the same commit as the code.
- Nothing left behind: no temp files, no stray processes, no generated artifacts in the tree.

## Commits

- Conventional Commits (`feat(ssh): …`, `fix(identity): …`, `test: …`, `docs: …`), one logical change per commit.
- Commits are signed automatically (this repository lives in an identity directory).
- **No AI attribution:** no `Co-Authored-By` trailer for an agent, no "Generated with …" line, in commits or pull requests.
- Do not commit, push, tag, release (`make release`, `make publish`) or open pull requests unless the user asked; never force-push `main`; never move or delete a release tag.

## Language

Code, comments, docs and commit messages are in English. Reply to the user in the language they write in.
