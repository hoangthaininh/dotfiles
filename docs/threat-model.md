# Threat model

What this repository protects, from whom, and how each protection is proven.
Every control below names the test or mutant that fails if the control breaks; a control without evidence is listed as a residual risk instead.
Decisions behind the controls are in the [ADRs](adr/README.md).

## Scope

In scope: one Linux workstation configured by this repository — its SSH client, Git identities and signing, `gh`, shell, secrets helpers and the monthly health check — plus the repository itself as something that is cloned, pulled and run.

Out of scope: the forges' own security, the operating system and its packages, full-disk encryption and screen locking (prerequisites, not provided here), and servers this machine connects to.

## Assets

| Asset | Why it matters |
|---|---|
| SSH private keys (`~/.ssh/id_*`) | Each one both pushes to repositories and signs commits as an identity |
| Signing identity (email ↔ key) | A *Verified* commit in someone's name is trusted by reviewers |
| The identity of each commit | A client commit made with a personal identity (or the reverse) leaks a relationship and breaks client policy |
| `gh` tokens | API access to every repository of an account |
| Project secrets (`.env.age`) and the age identity (`~/.config/age/keys.txt`) | Credentials to production systems |
| Machine-local data (`local.env`) | E-mail addresses and hostnames; the source of signing e-mails and SSH destinations |
| The engine (this repository) | It writes `~/.ssh/config`, git config and shell startup files: whoever controls it controls the machine |

## Adversaries

| Adversary | Capability |
|---|---|
| **Code running as the user** | Package install scripts, editor extensions, AI agents, `curl \| sh`: reads files, runs commands, sees the environment. The most likely adversary |
| **A network attacker** | Intercepts or redirects connections (hostile Wi-Fi, DNS) |
| **Hostile repository content** | A cloned repository's `.envrc`, `.nvmrc`, file names or URLs |
| **A hostile or compromised profile layer** | An organisation's layer that tries to weaken the defaults or redirect keys |
| **A mistake** | A typo in a directory, a copied example value, an edit on another OS — the most frequent cause of real incidents |
| **A lost or stolen machine** | Physical access to the disk |

## Trust boundaries

1. **Repository → `$HOME`.** Everything the engine writes goes through `lib/fs.sh`, confined to `$HOME`, backed up and undoable.
2. **Machine data → generated files.** `local.env` values and profile fields are parsed as data and validated (`lib/validate.sh`) before they reach any config file.
3. **Profile layer → engine.** A layer adds identities, hosts and forge pins; it cannot override the engine's safe defaults or reserved keys.
4. **Network → SSH.** Forge host keys come only from the pinned file; a first connection never trusts a key.
5. **Directory → identity.** The directory alone decides who commits and with which key; URLs, aliases and environment variables cannot.

## Threats and controls

### Keys and signing

| Threat | Control | Evidence |
|---|---|---|
| A process copies a key file | Every identity key requires a passphrase; keys are used through the agent | `dotfiles doctor identity` passphrase check; ADR 0009, 0025 |
| A key is offered to the wrong host | `IdentitiesOnly yes` and `IdentityFile none` in `Host *`; routes only by tag and real forge name | Mutants *drop Host \* defaults*, *default keys offered when unrouted*, *default route without originalhost* |
| A URL or alias chooses the key | No `<forge>-<tag>` aliases; the key follows `core.sshCommand -P <tag>` from the directory | Off-route checks in `dotfiles doctor identity`; mutant *sshCommand without tag*; ADR 0023 |
| A signature cannot be verified later, or a retired key keeps verifying | `allowed_signers` maps e-mail ↔ key; retired keys go to `allowed_signers.history` with `valid-before` | Mutant *signer with wrong email*; `--sign` makes and verifies a commit per identity |
| Agent forwarding exposes keys to a server | `ForwardAgent no`, enforced by the host template lint | Mutant *ForwardAgent yes*; `tests/ssh-hosts.test.sh` |

### Identity of commits

| Threat | Control | Evidence |
|---|---|---|
| A commit outside every identity directory uses a guessed identity | Who-commits keys come only from generated identity files (the doctor checks where each comes from); `user.useConfigOnly = true`; outside the directories only the primary identity the machine chose, or none (ADR 0048) | Mutants *global user.email*, *primary included after the directories*; `tests/primary.test.sh` |
| A client's repository outside its directory commits or pushes as the primary identity | A guard per declared owner (`org`, `github`), in any URL form and case: no signing key, no route, a blocked name; `gh` refuses. Residual: an undeclared owner, a repository without a remote yet, a `pushurl`, a git implementation without `hasconfig:` | Mutants *guard not generated*, *guard in one case only*, *guard lends the primary's name*, *gh: guard ignored* |
| A tool reads the primary identity in a client's directory before `git init` | The primary applies in repositories only (`includeIf "gitdir:/"`) | Mutant *primary in every directory, not only repositories* |
| A nested or sibling directory takes the wrong identity | `includeIf` ordered by directory depth; every identity sets its own tag, account and scope; the primary's rewrites and extra settings stay in its directories | Mutants *includeIf in file-name order*, *includeIf without slash*, *identity sshCommand not set*, *identity: empty gh account not declared*, *primary's rewrites everywhere*; `tests/multi-account.test.sh` |
| A global credential helper authenticates HTTPS as another account | Each tagged identity resets `credential.helper` | Mutant *credential helper kept* |
| `gh` acts as whichever account was last active | The `gh` wrapper takes the directory's account token per process; it fails closed if that account is not logged in | Mutants *gh: wrapper ignores the directory*, *gh: no identity outside a repo*; `tests/gh.test.sh` |

### Network

| Threat | Control | Evidence |
|---|---|---|
| A forged forge host key on first connection (TOFU) | Forges use only `known_hosts.pinned`, `StrictHostKeyChecking yes`; pins come from authenticated sources | Mutants *forges not pinned-only*, *GitLab ED25519 pin missing*; `dotfiles doctor identity` fingerprint checks |
| HTTPS pushes bypass SSH identity routing | `pushInsteadOf` rewrites every HTTPS push of a forge to SSH | Mutant *no HTTPS push rewrite* |

### Input: profile layers, `local.env`, repository content

| Threat | Control | Evidence |
|---|---|---|
| A value injects lines into a generated config (newline in an e-mail, quote in a name) | Git writes every generated git value; values with control characters are refused | `tests/multi-account.test.sh` (escaping, newline injection); `tests/validate.test.sh` |
| A registry field points outside `~/.ssh` or into a config key (`key = ../../x`, `org = "a b"`) | `valid_key_name`, `valid_org`, path rules in `lib/validate.sh` | `tests/multi-account.test.sh` refusals; `tests/validate.test.sh` |
| A layer overrides another layer's identity or host | Layers add, never override: a duplicate stops the install | `tests/profile.test.sh` |
| An organisation's layer adds code to your shell, tmux or git (ADR 0040) | Only the last layer in `PROFILE_PATH` may, with `[shell] enabled`. Its files and directories must be yours, not writable by everyone, and contain no link that could bring in another layer. Git files may set `[alias]` only, checked again as one combined copy. Residual: a profile you use ALONE, or put last, is yours, and is trusted like the rest of it; an alias is a command and can carry `-c` | `tests/shell-layers.test.sh` |
| A layer weakens SSH defaults through a host template | Host templates may only contain literal `Host` blocks; unsafe options are refused | `tests/ssh-hosts.test.sh` |
| `local.env` is executed, or edited by someone else | Parsed, never sourced; unknown names ignored and reported; must be the user's and not group/world-writable; CRLF refused | `tests/lib.test.sh` |
| A copied example value becomes a signing e-mail | Placeholders from `local.env.example` are rejected | `tests/lib.test.sh` |
| Look-alike input passes validation (`ácme`) | Validation regexes run in the C locale | `tests/validate.test.sh` |
| A cloned repository runs code on `cd` | direnv requires `direnv allow` per `.envrc`; `.nvmrc` is read as data and matched against installed versions only | direnv's own model; `zsh/config/rc.d/60-node.zsh` |

### Secrets

| Threat | Control | Evidence |
|---|---|---|
| Plaintext secrets on disk | `.env.age` is decrypted straight into direnv's parser; `dotfiles secrets edit` keeps plaintext in `$XDG_RUNTIME_DIR` only, and refuses without it | `tests/secrets.test.sh`; doctor round trip |
| A secret value is executed | Decrypted text goes through direnv's dotenv parser, never `eval`ed raw | Mutant *secrets: .env values executed* |
| A secret is committed | Plaintext `.env*` ignored globally (encrypted files allowed); gitleaks in pre-commit and over every commit in CI | `tests/secrets.test.sh` (ignore rules); CI gitleaks step |

### AI agents

| Threat | Control | Evidence |
|---|---|---|
| An agent reads a private key, the age identity or `local.env` | Machine-wide deny rules in `~/.claude/settings.json`; the rule stated in the managed block of `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`; the same in this repository's `.claude/settings.json` | Mutant *agents: private keys not denied*; `tests/agents.test.sh` |
| An agent commits as the wrong identity or overrides it | The machine-wide rules forbid setting or overriding git identity; the directory still decides (fail closed) | Managed block checked by the doctor; mutant *agents: rules not deployed to Claude Code* |
| An agent changes the machine unasked | `./install`, `./restore`, `git push`, `systemctl --user` always ask in this repository; nothing that changes the machine is pre-approved | `tests/agents.test.sh` |

### The engine itself

| Threat | Control | Evidence |
|---|---|---|
| The installer writes outside `$HOME` | Every write goes through `lib/fs.sh`: confined to `$HOME`, no `.`/`..`, never through a symlink, `-T` on every `cp`/`mv`/`ln` | `tests/lib.test.sh`; ADR 0024 |
| A failed or partial run leaves a broken machine | Atomic replacement, backups, `./restore`, a lock against concurrent writers, unknown modules rejected before any runs | `tests/restore.test.sh`, `tests/idempotency.test.sh` |
| Personal data leaks into the repository | Privacy test (e-mails, tailnet names, keys), gitleaks, data kept in profile layers and `local.env` | `tests/privacy.test.sh`; CI |
| A CI action is replaced upstream | Actions pinned by commit SHA, lint images by digest; read-only tokens except the release job; workflows linted by actionlint and zizmor | `.github/workflows/`; ADR 0034 |
| A tampered or foreign release is installed | Releases are SSH-signed annotated tags. The bootstrap, `dotfiles update` and CI accept only a tag that names itself, points to a commit, and is signed with an SSH key from the release list. OpenPGP and X.509 are switched off, because for them git would ask the user's gpg keyring instead. The bootstrap embeds the list. `dotfiles update` uses the list of the release it runs, so an `--edge` commit cannot add a key. Tags cannot be moved or deleted (ruleset). Residual: the first download of the bootstrap is trusted (TLS) | `tests/bootstrap.test.sh`, `tests/update.test.sh` (OpenPGP-signed tag, renamed tag, unknown key); `release.yml` |
| A silent change in behaviour | Doctor invariants checked monthly; every invariant has a mutant that must die for its own reason | `tests/mutation.test.sh`; ADR 0029 |

## Residual risks

Known, accepted, or planned — not covered by a control above.

| Risk | Status |
|---|---|
| An AI agent running as the user can read key files and the age identity | Reduced, not closed: the agents module denies Claude Code's file tools (and the shell readers it recognises) access to private keys, the age directory and `local.env`, and states the rule for every agent; a program that opens files itself is not blocked, and Codex has no equivalent setting here. Passphrases still make a copied key useless on its own |
| Code running as the user while the agent holds unlocked keys can *use* them | Accepted: inherent to agents; mitigated by unlocking per session and Vigilant mode on GitHub |
| On macOS (experimental), passphrases are kept in the login Keychain (`UseKeychain yes`, `AddKeysToAgent yes`, ADR 0046): after a login, keys unlock without asking again | Accepted for macOS, as its users expect: the Keychain is locked with the login password and encrypted at rest, so a copied key file still needs its passphrase. It weakens "unlocking per session" above: whoever runs code as the logged-in user can use the keys without a prompt. A user who wants a prompt per session sets `UseKeychain no` in a `~/.ssh/config.d/` file sorted before `00-macos.conf` |
| The bootstrap's test hooks (`BOOTSTRAP_REPO`, `BOOTSTRAP_ALLOWED_SIGNERS`) replace where the engine comes from and which keys may sign it | Accepted: whoever sets your environment already runs code as you. Never silent: every hook that is set is printed as a warning (`tests/bootstrap.test.sh`) |
| On macOS, the bootstrap installs Homebrew with Homebrew's own installer, fetched over TLS from its repository; that installer uses `sudo` | Accepted, like the distribution's packages on Linux: Homebrew is the package source. Its installer runs only when `brew` is missing, only with the macOS experiment opted in, only after the options were checked, never with `--no-sudo`; an empty or failed download stops the bootstrap (ADR 0043) |
| The bootstrap script itself is fetched over TLS from GitHub, unverified | Accepted: verifying a download needs something already trusted. The bootstrap then verifies the release tag against the keys it carries, and the release's checksums and provenance can be checked independently ([ADR 0037](adr/0037-bootstrap.md)) |
| A compromised dependency (apt package, `gh`, `starship`…) | Accepted: the distribution is trusted; versions are not pinned |
| Environment variables, including decrypted secrets, reach every child process of a directory's shell | Accepted: the scope of direnv ([secrets.md](secrets.md)) |
| A lost machine with an unlocked session | Out of scope: screen lock and full-disk encryption are prerequisites |
