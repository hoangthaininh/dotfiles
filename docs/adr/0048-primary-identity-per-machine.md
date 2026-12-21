# 0048. A primary identity per machine, with a guard for other identities' repositories

- Status: Accepted (supersedes 0004; amends 0003, 0013, 0018, 0036)
- Date: 2026-12-21

## Context

ADR 0004 gave no repository outside the identity directories an identity: a commit there fails. In daily use that rule fails the owner more than it protects them:

1. **Tools keep repositories where they choose.** An agent runner's profile (`~/.config/<tool>/profile`), a version manager's clone, a scratch repository in `/tmp`: none of them can commit, and the fix (`git config --local include.path …`) is needed again for every new one.
2. **Transport was global already.** The identity without a tag owned the plain route (`Match host <forge> … !tagged ?*`), so outside every directory git fetched and pushed with *its* key, yet could not commit with its e-mail. Outside the directories, invariant I1 (one identity for e-mail *and* key) did not hold.
3. **"Default" was written in the profile, but it describes a machine.** A profile is shared between machines. On the owner's laptop the personal identity is the natural default; on a company laptop the company's is. The profile could say only one of the two, and two layers that each have an identity without a tag were refused ("more than one identity without a tag").

What ADR 0004 guards against is real. If a fallback identity applies everywhere, a client's repository cloned to `~/Downloads` commits with the personal e-mail and signature. On a company machine a personal repository commits with the company's. Pushed history cannot be taken back.

Measured with Git 2.53 while designing this:

- `[includeIf "gitdir:/"]` applies in every repository (`/tmp` included) and **not** outside a repository, unlike a plain `[include]`; each later `gitdir:<dir>/` entry overrides it.
- Any key the fallback sets and a directory's identity does not set is **inherited** (this is how `dotfiles.github` leaked; fixed separately). Multi-valued keys (`url.*.insteadOf`) accumulate and cannot be reset.
- `user.email = ""` does **not** stop a commit (`useConfigOnly` accepts the empty value), and neither does an e-mail git cannot deliver to. A missing signing key does stop it, with git's own message naming the path.
- `includeIf "hasconfig:remote.*.url:<glob>"` matches the remote URL as written (before `insteadOf`), case-sensitively, but bracket expressions work: `*://*[gG][iI][tT][hH][uU][bB].[cC][oO][mM]*/[aA][cC][mM][eE]/**` matches `ssh://git@GitHub.com:2222/ACME/x`, `https://` with a user name, `git+ssh://…`, `http://…`. It does not apply before a remote exists, and only `remote.*.url` is matched (not `pushurl`).
- OpenSSH accepts a tag with a dot (`ssh -P dotfiles.blocked`), which no identity can have (a tag is `[a-z0-9-]`).

## Decision

**The machine chooses its primary identity.** `PRIMARY_IDENTITY` in `local.env` (machine-local, ADR 0005; the environment wins, as for every value there) is an identity id or `none`. It is asked once, by the bootstrap (`--primary` to answer it) and by `dotfiles identity add` while unset, and set with `dotfiles identity primary <id>|none`.

| `PRIMARY_IDENTITY` | In a repository outside every identity directory |
|---|---|
| `<id>` | That identity: name, e-mail, signing key, SSH key, GitHub account. Anywhere: `$HOME`, `/tmp`, other disks |
| `none` | Nothing: no commit, no key (strict) |
| unset | As before this ADR: no commit, and the profile's one identity without a tag owns the plain route. `./install` warns until a value is chosen |

Outside any repository git gives no identity, whatever the choice: a tool that reads `user.email` in a client's directory before `git init` (`npm init`, `cargo new`) gets nothing.

**Generated git config, in this order** (`~/.config/git/identities.gitconfig`; later entries win):

1. `[includeIf "gitdir:/"]` (`gitdir/i:/` on macOS) → `~/.config/git/primary.gitconfig`: the primary's name, e-mail, signing key, `core.sshCommand`, `dotfiles.identity`/`github`/`blocked`, `dotfiles.scope = primary`, and its HTTPS push rewrites. **Not** its organisations' `insteadOf` rewrites nor its extra settings: those cannot be reset by another directory's identity, and stay in the primary's own directories.
2. One **guard** per other identity: `[includeIf "hasconfig:remote.*.url:<pattern>"]` → `~/.config/git/guard/<id>.gitconfig`, four patterns per forge and owner it declares (`org`, its `github` login on github.com), in any case: `*://*<forge>*/<owner>/**` (every scheme, user and port) and `*<forge>:<owner>/**` (the scp form, with or without a user), each also with the path's leading slash (`git@host:/owner/`, `https://host//owner/`), which the forges accept. An owner the primary declares too is not guarded: the repository may be the primary's as much as the other's. The guard stops the commit and the transport, and lends nothing of the primary (see below).
3. `[includeIf "gitdir:<dir>/"]` per directory, shallowest first (ADR 0013): the most specific directory still wins, over the primary and over a guard. A client's repository inside the **primary's own directory** therefore commits as the primary, as it did before this ADR: the directory is the rule.

What a guard file sets:

- `user.signingkey` names a file that cannot exist and says which identity the repository belongs to and where to move it: signing fails with that text;
- `user.name`/`user.email` name the blocked identity (`<id>.repository-outside-its-directory@blocked.invalid`), so even `--no-gpg-sign` records neither the primary's name nor its e-mail;
- `core.sshCommand = ssh -P dotfiles.blocked`: no route matches, no key is offered;
- `dotfiles.blocked = <id>` (the prompt says so and `gh` refuses to run), `dotfiles.identity`/`dotfiles.github` empty, `dotfiles.scope = blocked`, `credential.helper` empty.

Guards are generated only when a primary is set: in strict mode a guard would *give* a repository an e-mail.

**Every identity file sets the same keys**, so nothing is inherited from the fallback, a guard or a parent directory: `user.name`, `user.email`, `user.signingkey`, `core.sshCommand`, `dotfiles.identity`, `dotfiles.github` (empty when none), `dotfiles.scope = directory`, `dotfiles.blocked` (empty). Extra settings may no longer set `user.*`, `author.*` or `committer.*` (`author.email` wins over `user.email` in a commit).

**SSH: every identity is tagged in git.** An identity's tag is its `tag` field, else its id; tags must be unique. Its git config sets `core.sshCommand = ssh -P <tag>` and its route is `Match host <forges> tagged <tag>`. The plain route (`Match host <forges> originalhost <forges> !tagged ?*`, ADR 0046) belongs to the **route owner**: the primary; with `PRIMARY_IDENTITY` unset, the profile's one identity without a tag (several: none); with `none`, nobody. Every identity except the route owner resets `credential.helper`, as tagged identities did. Several identities without a tag are no longer refused.

**gh** (amends 0018): outside every identity directory `gh` runs as the primary's account — from the repository's config, or before a clone from a `/` row in `identities.tsv`; in a guarded repository it refuses to run.

**The wizard** (amends 0036) writes `tag = <id>` explicitly and no longer asks for a "default" identity; while `PRIMARY_IDENTITY` is unset it asks whether the new identity is this machine's primary. `--primary` / `--no-primary` answer it; `--default` / `--tagged` remain as their aliases. `dotfiles identity which [path]` says which identity a repository there commits as, and why; `dotfiles identity list` shows each identity's role. `dotfiles identity remove` refuses the primary identity: choose another first.

**The doctor** checks, instead of "a repository outside cannot commit": that who-commits keys (`user.*`, `author.*`, `committer.*`, `core.sshCommand`, `commit.gpgsign`, credential helpers) come only from the generated identity files — not from `~/.gitconfig`, which git reads after them and which would override every identity and guard (`gh auth setup-git` writes a helper there), nor `author.*`, `committer.*` or `user.*` from the system file, which git reads before them (a helper there, macOS's `osxkeychain`, is a warning); that no `GIT_AUTHOR_*`/`GIT_COMMITTER_*` variable is set; with a primary, that a repository outside the directories gets the whole primary identity and that git gives no e-mail outside a repository; for each guarded owner and forge, that repositories with six remote forms (scp, `ssh://` with a port in upper case, `https://` with a user, scp without a user in lower case, both leading-slash forms) cannot commit, offer no key, get neither the primary's name nor its e-mail, nor any credential helper, and that `gh` refuses there; that the same remote inside the identity's own directory is not blocked; that a repository under `$HOME` gets the primary too; without a primary, that a repository outside cannot commit; that every identity's `core.sshCommand` carries its tag; and that the plain route offers the route owner's key.

## Consequences

- A personal machine commits as the owner everywhere, a company machine as the company everywhere, from the same profile; the other identities stay confined to their directories, as before.
- The leak ADR 0004 prevented is now prevented for **declared** owners only, and only once the repository has a remote: a client repository of an organisation its identity does not list, or committed to before `git remote add`, commits as the primary outside the client directory. The directory remains the rule; the guard is a second line. Declaring every organisation of a client in its identity is now part of adding it.
- Git implementations other than git itself (libgit2, JGit, go-git: some editors and GUI clients) may not know `hasconfig:` or `includeIf` at all. Such a client sees no guard, or no identity; before this ADR it saw no identity outside the directories. Commit with git where it matters.
- A `pushurl` that differs from `url` is not matched by a guard.
- `none` is stricter than before: outside the directories no key is offered for a plain `ssh <forge>`.
- With `PRIMARY_IDENTITY` unset nothing changes in behaviour, only in the generated files (the default identity now pushes through its own tag), and `./install` warns. A later release may make the value required.

## Evidence

`tests/primary.test.sh`, in isolated `$HOME`s: repositories in a scratch directory outside `$HOME`, under `$HOME` and in each identity directory resolve as the table above for `<id>`, `none` and unset; a company machine (`PRIMARY_IDENTITY=globex`) with the same profile; no e-mail outside a repository; the guard blocks a commit with each URL form and case, even with `--no-gpg-sign` the primary's name and e-mail are not recorded, and a guarded repository inside its own directory commits normally; `gh` as the primary outside, refused in a guarded repository; `dotfiles identity primary` and `which`; refusals (an unknown id, a tag equal to another identity's id, `author.email` in extra settings). Mutants: "primary included after the directories", "primary in every directory, not only repositories", "primary in one place only", "primary's rewrites everywhere", "guard not generated", "guard in one case only", "guard misses a leading slash", "guard lends the primary's name", "guard keeps the credential helper", "guard scope not set", "guards after the directories", "plain route on every identity", "identity sshCommand not set", "gh: no primary outside the directories", "gh: guard ignored", and "global user.email" now killed by the origin check. Found by the design review: the primary's unconditional include reached tools outside repositories; its `insteadOf` rewrites and extras leaked into other directories; a guard tag an identity could claim; URL forms and cases the first patterns missed. Found by the review of the code: the system git config of every Mac sets a helper; removing the primary left it in force; `GIT_AUTHOR_*` went unchecked once a primary existed; the leading-slash URL forms.
