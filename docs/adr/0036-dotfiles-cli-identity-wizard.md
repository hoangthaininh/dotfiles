# 0036. The `dotfiles` command and the identity wizard

- Status: Accepted; amended by 0048 (asks for the machine's primary identity instead of a default one; always writes the tag)
- Date: 2026-12-18

## Context

Adding an identity meant writing a git-config file by hand: choosing an id, a directory, a key name, the tag rules, the forge and organisation lines, then creating the key, running `./install` and registering the key twice on GitHub. Every one of those is a place for a typo, and a new machine (the bootstrap, next) needs the same steps without a person reading the documentation. The owner asked for questions that presume nothing — no "personal" or "client" categories, no preset organisation — and a directory layout that is suggested, not imposed.

## Decision

- **One command on the `PATH`:** `dotfiles` (linked into `~/.local/bin` by the identity module) runs the engine's commands (`install`, `doctor`, `restore`, `version`) and the identity commands; the scripts themselves stay where they are.
- **`dotfiles identity add`** asks, in order: what the identity is (free text), its id (derived from the text, transliterated to ASCII), its directory, its GitHub account, the name in commits, the e-mail, organisations to rewrite, whether it is the default identity (only when there is none), and the key file. Only the name and the e-mail need typing:
  - the **directory** is suggested next to the most recently added identity's (`~/Workspace/clients/x` teaches `~/Workspace/clients/<id>`), else under the profile's `workspace.root` — the layout is learned, never preset;
  - the **commit name** and a **noreply e-mail** come from the GitHub account when `gh` is logged in to it; nothing is guessed otherwise;
  - an answer that fails the rule is asked again; every rule is the one in `lib/validate.sh`.
- **Nothing half-written:** the file is shown, written to the user's own layer (the last in `PROFILE_PATH`, or `--layer`), then checked by the engine (`./install --dry-run identity`); if the engine refuses it, it is deleted. Only then are the key created (with a passphrase, in the terminal), `./install` run, and — on request — the key added to the GitHub account for authentication and signing with that account's own token.
- **Every question is a flag;** `--yes` asks nothing and fails (exit 2) on a missing required answer; `--dry-run` prints the file. The e-mail goes to the profile by default (it is private) or to `local.env` (`--email-in local`).
- **`dotfiles identity remove`** keeps the identity's key as a retired signer (`namespaces="git",valid-before="<now>"` in `allowed_signers.history`), so commits it signed stay Verified, then removes the file and runs `./install`. Keys, directories and repositories are left alone; removing the key from GitHub is left to the user.

## Consequences

- An identity is added the same way by a person, a script and the bootstrap.
- Self-hosted forges still need pinning first (an out-of-band fingerprint check is not something a wizard can do for you); the wizard refuses an unpinned forge and points to the procedure.

## Evidence

`tests/identity-cli.test.sh`, on a copy of the example profile with a fake `gh`: an id derived from `Công ty Á Châu`; a directory learned from the most recent identity; commit name and noreply e-mail from the account; the directory then commits as the new identity; the key registered twice with the account's own token; answers on stdin, with invalid ones asked again; refusals (missing name under `--yes`, a one-letter id, a used id or directory, a bad e-mail, an unpinned forge, a second default) and a file the engine refused not kept; `--email-in local`; `list` with key status; a commit signed before `remove` still verifies after it. Found while writing it: retired-signer lines need comma-separated options (`namespaces="git",valid-before=…`); with a space, `ssh-keygen` reads the second option as the key type and no principal matches.
