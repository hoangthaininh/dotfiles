# Glossary

The words this repository uses with one precise meaning.

| Term | Meaning |
|---|---|
| **Drift** | A difference between what is deployed in `$HOME` and what the repository would deploy now. `./install --check` exits 1 on drift; `./doctor` reports it. |
| **Engine** | The code that is the same for everyone: `install`, `doctor`, `restore`, `lib/`, the modules, `bin/`, the tests. Opposite of *data*. |
| **Fail closed** | On missing or doubtful input, stop with a message instead of guessing a value. |
| **Forge** | A Git hosting service reached over SSH: `github.com`, `gitlab.com`, or a self-hosted one. Its host keys must be *pinned*. |
| **Identity** | One way of committing: a name, an e-mail, a key, the directories it applies to and the forges it pushes to. Declared by one file in a profile layer's `identity/`. |
| **Default identity** | Before ADR 0048: the one identity without a *tag*, whose key a plain `ssh <forge>` used. Now only while the machine has chosen no *primary identity*. |
| **Guard** | A generated include that stops a repository whose remote belongs to another identity, outside that identity's directories, from committing or pushing as the *primary identity* (ADR 0048). |
| **Invariant** | A property the configuration must have (for example "a repository of another identity, outside its directories, cannot commit as the primary"). Checked by a module doctor; proven by a *mutant*. |
| **Layer** | See *profile layer*. |
| **Local layer** | A machine-local file the repository never overwrites (`~/.gitconfig`, the part of `~/.zshrc` below the managed block, `~/.config/tmux/local.conf`, `config.d/50-*`). |
| **`local.env`** | `~/.config/dotfiles/local.env`: machine-local values (e-mails, hostnames, `PROFILE_PATH`, `SSH_HOSTS`). Parsed as `NAME=value`, never executed. |
| **Managed block** | The part of a shared file (`~/.zshrc`, `~/.zshenv`) between dotfiles' begin and end markers; everything outside it belongs to the machine. |
| **Module** | A directory with a `module.sh` that installs and checks one tool's configuration. |
| **Mutant** | A deliberate defect injected into a copy of the repository; the test suite must catch it, for the reason the mutant names. |
| **Pinned host key** | A forge's SSH host key stored in `known_hosts.pinned` from an authenticated source, so that no connection trusts a key on first use. |
| **Primary identity** | The identity this machine chose (`PRIMARY_IDENTITY` in `local.env`): every repository outside the identity directories commits as it, and it owns the plain route (`ssh <forge>` without a tag). `none` chooses none (ADR 0048). |
| **Profile layer** | A directory of data — identities, SSH host templates, key policy, forge pins, `local.env.example` — listed in `PROFILE_PATH`. Layers add to each other and never override. |
| **Registry** | The set of identity files across all profile layers. |
| **Rendered file** | A regular file generated from a template or the registry (as opposed to a link into the repository). |
| **Role** | The kind of machine (`desktop`, `server`) that decides which modules apply. Planned (Phase 2). |
| **Run** | One `./install` (or `./restore`) invocation; its backups are kept under `~/.local/state/dotfiles/backup/<run>/`. |
| **Tag** | The OpenSSH `Tag` that selects an identity's key route (`ssh -P <tag>`); set per directory through `core.sshCommand`. By convention, the identity id. |
