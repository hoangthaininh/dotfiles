# 0029. Quality foundation: parallel tests, attributable leaks, mutants with reasons, one validator, docs lint, coverage floor

- Status: Accepted (amends 0011)
- Date: 2026-12-18

## Context

Phase 2 starts by making the test suite fast and trustworthy enough to carry larger changes. `make check` took about 150 s, running one test file at a time although each already had its own `$HOME` and `TMPDIR`. The leak probe counted `ssh-agent` and tmux processes machine-wide, so it could not run tests side by side, and it missed any other kind of process a test left behind. The runner captured output with `$(…)`, which waits until every process holding the pipe exits: a test that leaked a process hung the whole run.

The mutation test counted a mutant as killed when anything failed, and reported only the first failure. Several mutants were in fact first caught by an unrelated check (for example "managed block dropped" by the `gh` PATH check, which runs earlier): a mutant like that proves nothing about the check it was written for.

Input rules were written out separately at each use: the same slug regex five times, the e-mail regex once, and `PROFILE_PATH` checked only for `..` while identity directories also refused `.`, quotes and control characters. Every `[a-z]` among them ran in the user's locale, where bash follows the locale's collation: `ácme` was a valid identity id in `en_US.UTF-8`.

## Decision

- `tests/run` runs test files in parallel (`TEST_JOBS`, `-j`; default: the number of CPUs) and prints results in file order.
- A leak is **any process still carrying the test's own `TMPDIR`** once the test exits (read from `/proc/<pid>/environ`), plus any file left in that `TMPDIR`. Leaked processes are reported, killed, and fail the test.
- Test output goes to a file, never through a pipe the test's children could hold open.
- `tests/run --fast` and `make check-fast` skip the slow tests (`SLOW` in `tests/run`: the mutation test) for the pre-push loop; `make check` stays the merge gate.

- Every mutant declares the **expected reason**: a substring that must appear among all the failure lines (install's error, the drift line, every doctor FAIL). Killed for another reason only, it is reported `WRONG` with every failure line, and the test fails.

- **`lib/validate.sh`** holds the one definition of each input rule (slug, GitHub login, hostname, e-mail, variable name, control characters, path components, path characters, home path). Regex predicates run in the C locale. Registry, host templates, `local.env`, `PROFILE_PATH`, rendered values and the module list all use it; `PROFILE_PATH` is now held to the same path rules as identity directories.

- **Unexpected failures say where they happened.** `install` (per module) and `restore` enable an `ERR` trap (`err_trap_enable` in `lib/log.sh`) that prints file:line, the call chain and the failed command, once — a failure inside `$( )` is reported by the line that ran it. `die` is a deliberate exit with its own message and is not reported again.

- **Every registry field that reaches a path, a git config key or a commit header is validated:** `key` must be a file name (it was accepted as `../../tmp/evil`, putting `IdentityFile` and the signing key outside `~/.ssh` — an organisation layer could have used that); `org` must be an organisation or group name (a space went straight into a `url.*` key); `name` must have no control characters. Values are counted with `git config -z`, so a value containing a newline is reported for what it is, not as a duplicate.
- **`local.env` with Windows line endings is refused** with the command that converts it, instead of every value silently ending in `\r`.

- **Docs are linted** (`make lint-docs`): markdownlint with a repository style (`.mdl-style.rb`; line length off, because of one sentence per line) and codespell. Required in CI and in the pre-commit hook; skipped with a note on a machine without the tools.
- **Line coverage is measured and has a floor** (`make coverage`, kcov over the whole suite, tests excluded). The floor only goes up: 78% total, 82% for `lib/` — 2 points under the lowest of seven measurements, because the measurement itself varies.

- **Stricter static checks.** `.shellcheckrc` enables the optional checks that hold for the whole repository, among them `add-default-case`: a `case` without a default silently ignored an unexpected value; every one now says what happens to it (`install` stops on an unknown mode). Executables under `set -e` are also checked for functions called in conditions.
- **`inherit_errexit` in `install` and `restore`.** Bash turns `set -e` off inside `$( )`; shellcheck counted 30 such calls in the engine. A helper failing half-way inside a substitution now stops the run instead of returning the rest of its output as if nothing happened.

## Consequences

- A test must not depend on another test's side effects (none did: each builds its own `$HOME`).
- The mutation test runs its own jobs inside one slot; a full run briefly oversubscribes the CPUs, which only costs time.

## Evidence

`tests/idempotency.test.sh`: a helper that runs `false` then `echo value` inside `$( )` stops the install; without `inherit_errexit` the same test fails (the install carries on with "value"). Optional shellcheck checks with too many false positives for this code base were measured and left off: `require-variable-braces` (2,263 findings), `check-extra-masked-returns` (360), `check-unassigned-uppercase` (25, globals across files); `check-set-e-suppressed` on sourced files (18, all predicate functions, which are safe in conditions).

Docs lint: 815 line-length findings were excluded by policy; the remaining findings (blank lines around lists and code blocks, numbering, two code blocks without a language, a skipped heading level) were fixed; codespell found nothing. Coverage, measured seven times in an `ubuntu:26.04` container: 80–81% of about 1,500 lines, `lib/` 84–86%. The spread is kcov's: it reads bash's trace through a file descriptor, and some trace lines are lost when tests redirect stderr (they appeared in test output instead). A first floor at the single measured value (80/85) failed at random and was corrected to sit under the observed range. The weakest files: `secrets/direnv-lib.sh` 31% (the `sops` and `op` paths, whose tools are not installed in tests), `ssh/module.sh` 61% (the systemd agent path, skipped under `NO_SYSTEMD`), `lib/env.sh` 66% (the interactive prompt). Tests that run on a copy of the repository are not counted, so real coverage is higher.

`tests/idempotency.test.sh`: a failing `cp` in a module helper is reported as `boom/module.sh:3 in _step ← module_install` with the command; a failing `$(false)` is reported once; `die` is not reported; a clean install reports nothing. Before, only `cp`'s own message appeared.

Hostile inputs (`tests/lib.test.sh`, `tests/multi-account.test.sh`): `$(…)` and backticks in `local.env` stay literal and nothing runs; CRLF, a byte-order mark and a name with a space are refused; `render` splices `{{ B }} $(id) \1 &` once, literally; `json_str` round-trips newlines, quotes, escapes, `\x01`–`\x7f` and Unicode through `jq`; registry `key = ../../tmp/evil`, a name with a newline and an org with a space are refused (the first was accepted before).

`tests/validate.test.sh`: 109 accepted and hostile values (newline, tab, CR, ESC, quotes, backslash, `.`/`..`, look-alikes such as `ácme`, over-long logins) against every predicate. The previous inline slug regex accepted `ácme` in `en_US.UTF-8`. The new leak detection immediately found a real leak in `tests/restore.test.sh`: killing `flock` left its `sleep` child running; the holder now `exec`s into the sleeping process.

All 39 mutants are killed by their own check. Changing one expected reason to text that never appears makes the test fail with `WRONG` and the actual failures listed.

Measured on 8 cores: the full suite 150 s → 65 s; `--fast` 29.5 s. A probe test that left `sleep 300` running and a file in its `TMPDIR` failed with both reported, the process was killed, and the run returned at once instead of hanging for 300 s (the previous runner would have).
