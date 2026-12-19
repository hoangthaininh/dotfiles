# Secrets

The `secrets` module keeps per-directory secrets (API tokens, database passwords) **encrypted in the repository that needs them** and loads them into that directory's shell with direnv.
The plaintext never touches the disk.
Design: [ADR 0027](adr/0027-secrets-age-direnv.md).

## What runs

```text
~/.config/direnv/lib/dotfiles-secrets.sh  → symlink to secrets/direnv-lib.sh: use_age_env, use_sops_env, use_op_env
dotfiles secrets                          → secrets/age-env: init, edit, recipients
~/.config/age/keys.txt                      your age identity (600; create with dotfiles secrets init)
```

## Use it

```bash
sudo apt install -y age direnv   # once
dotfiles secrets init            # once per machine; back up ~/.config/age/keys.txt offline
cd ~/Workspace/clients/acme/api
dotfiles secrets edit            # opens .env.age's plaintext in $EDITOR (dotenv: NAME=value)
echo use_age_env >>.envrc && direnv allow
```

Commit `.env.age` (and `.envrc`); never a plaintext `.env` (the global git ignore and the pre-commit secret scan both stop it).
`cd` into the directory and the variables are set; leave it and they are gone.

| `.envrc` line | Loads |
|---|---|
| `use_age_env [file]` | an age-encrypted dotenv file (default `.env.age`) |
| `use_sops_env [file]` | a sops-encrypted dotenv file (default `.env.sops`), if `sops` is installed |
| `use_op_env NAME op://vault/item/field` | one value from 1Password, if `op` is installed |

## Share with a team

List every member's public key (`dotfiles secrets init` prints it; `age-keygen -y ~/.config/age/keys.txt` shows it again) in a `.age-recipients` file next to `.env.age`, one per line, and commit it.
`dotfiles secrets edit` encrypts to everyone listed; `dotfiles secrets recipients` shows who that is.
Removing someone: delete their line, run `dotfiles secrets edit` (it re-encrypts), **and rotate the secrets** — they may have kept a copy.

## Guarantees and limits

- Decryption output goes straight to direnv's dotenv parser: values are data, never executed. A file that does not decrypt loads nothing.
- `dotfiles secrets edit` keeps the plaintext only in `$XDG_RUNTIME_DIR` (memory, mode 700) while the editor runs, and refuses to run without it. macOS has no `XDG_RUNTIME_DIR`, so on a Mac (experimental) `edit` refuses: `init` and `recipients` work, and `use_age_env` loads files edited elsewhere.
- The variables are visible to every process started in that directory, as any environment variable is. Secrets that must not reach child processes need a different tool.
- Losing `keys.txt` loses access to every file encrypted only to you: back it up, or add a second recipient.

`./doctor secrets` checks that the helpers are deployed, that `keys.txt` is 600, and runs a round trip through the real `use_age_env` (values literal, no plaintext file).
