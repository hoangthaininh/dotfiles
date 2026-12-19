# 0045. Identity directories on a disk that ignores case

- Status: Accepted
- Date: 2026-12-19

## Context

Identities are chosen by directory: `includeIf "gitdir:<dir>/"` for git, and a prefix match in the `gh` wrapper (ADR 0004, 0018). macOS's disk (APFS) ignores case by default, while `gitdir:` does not. Before allowing the engine to write on macOS (ADR 0043), we measured instead of assuming. `tests/macos-case.test.sh` prints the facts in every macOS CI run, for a directory created as `~/Workspace/Acme`:

| Reached as | `gitdir:~/Workspace/Acme/` | `gitdir/i:~/Workspace/Acme/` | `gitdir:~/workspace/acme/` |
|---|---|---|---|
| `~/Workspace/Acme` | matches | matches | no |
| `~/workspace/acme` | matches | matches | **matches** |
| `~/WORKSPACE/ACME` | matches | matches | no |

Git compares the condition with the repository's path as the disk keeps it (`git rev-parse --show-toplevel` says `Workspace/Acme`), and also with the path as it was reached: `pwd -P` keeps the typed case. A first run, under a `$HOME` reached through a link (`/var` → `/private/var`), saw only the first comparison. Then the third column read "no" in every row.

So typing a directory in another case does not change the identity. A profile that spells the directory in another case than the disk does: `gitdir:` then matches only when the person happens to type that same spelling. Otherwise it does not match, and a parent directory's identity, if there is one, signs instead. The `gh` wrapper compares the shell's path, so it missed the directory whenever it was typed in another case.

## Decision

- **On macOS the identity module writes `includeIf "gitdir/i:…"`**: it matches the way the disk does, whatever case the profile used. Linux keeps `gitdir:`. The doctor reads both, and on macOS it fails a plain `gitdir:`.
- **Two identity directories that differ only in case are refused on every system.** On macOS they are one directory, and a profile is shared between machines.
- **The `gh` wrapper compares directories without case on macOS** (`nocasematch`).

## Consequences

- On a Mac, an identity's directory selects it however the profile or the person spells it in ASCII letters, and such a misspelling can no longer fall through to a parent identity.
- `gitdir/i` folds ASCII letters only, while the disk folds every letter. A directory named with a non-ASCII letter (`~/Études`) must be spelled in the profile exactly as on the disk. The case-only duplicate check folds ASCII letters only too.
- A profile with two directories differing only in case, accepted before on Linux, is now refused there too, with the reason.

## Evidence

On the macOS runner, `tests/macos-case.test.sh` records the facts above. It also checks that the `gh` wrapper finds `~/Workspace/Acme`'s account from `~/workspace/acme`. `tests/multi-account.test.sh` (Linux) checks that directories differing only in case are refused; it fails on the previous module. The macOS runner installs with `gitdir/i:`, and a mutant that writes `gitdir:` there must make the doctor fail. Both spellings of a duplicate are refused: `~/…`, and the expanded, absolute path.
