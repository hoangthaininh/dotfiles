# 0027. Secrets: age-encrypted dotenv files, loaded by direnv

- Status: Accepted
- Date: 2026-12-18

## Context

Projects need secrets (API tokens, database passwords) in their environment. The common answer — a plaintext `.env` per project — leaves secrets on disk, readable by any code running as the user, and one `git add -A` away from a commit. The repository already ignored `.env` globally and blocked private keys in its own commits, but offered nothing for using a secret.

`sops` is not packaged for Ubuntu 26.04; `age` and `gitleaks` are. direnv was already installed and hooked into zsh.

## Decision

- **Encrypted at rest, in the project:** a dotenv file encrypted with `age` (`.env.age`, ASCII-armored so diffs and reviews stay text), committed with the project. Recipients come from a committed `.age-recipients` (team) or the user's own identity.
- **Decrypted only into the environment:** direnv helpers (`use_age_env`, and `use_sops_env`/`use_op_env` when those tools exist) pipe the decrypted text into direnv's own dotenv parser. No plaintext file; values never executed; a decryption failure loads nothing.
- **Editing:** `age-env edit` decrypts into `$XDG_RUNTIME_DIR` (tmpfs, 700) for the editor's lifetime only, and refuses to run without it.
- **Leaks are caught twice:** `gitleaks` in the pre-commit hook (staged changes, when installed) and in CI over every commit.

## Consequences

- One identity file per machine (`~/.config/age/keys.txt`) must be backed up; losing it loses access to secrets encrypted only to it.
- Removing a team member requires re-encrypting and rotating the secrets: encryption cannot take back a copy.
- Environment variables reach every child process of the directory's shell; that is the accepted scope.

## Evidence

`tests/secrets.test.sh` (with age and direnv installed, as in CI): `age-env edit` writes an armored file and leaves no plaintext; it refuses without `XDG_RUNTIME_DIR`; an allowed `.envrc` with `use_age_env` exports the values through real direnv; a corrupt file exports nothing. The doctor's round trip checks that a value `$(touch …)` stays literal. Mutants: helpers not deployed; dotenv output `eval`ed raw.
