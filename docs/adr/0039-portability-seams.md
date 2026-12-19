# 0039. Portability seams for macOS

- Status: Accepted; amended by 0042 (what the first audit missed) and 0043 (macOS runs, experimentally)
- Date: 2026-12-19

## Context

macOS support is planned after Phase 3. ADR 0010 (Ubuntu only) still holds, but every new line written for Linux alone makes the later port larger.
An audit of the engine found three kinds of dependency on Linux:

- **Tools whose flags differ between GNU and BSD**, called directly in a dozen files: `stat -c`, `date -d`, `getent`, `flock`, `sha256sum`, `sort -V`, `find -printf`, `readlink -m`, `sed -i`, and `paste -s` without a file operand.
- **Components that exist only on Linux**, each inside one module: systemd user units (healthcheck, ssh), gcr (ssh), `wl-copy` (tmux), `notify-send` (healthcheck), apt package names.
- **The start of the bootstrap:** macOS ships bash 3.2, and the bootstrap needs bash 5 before the engine exists.

macOS also brings a security question with no Linux counterpart: its file system is case-insensitive by default, while `includeIf "gitdir:…"` is not.

## Decision

- **One seam, `lib/platform.sh`:** the only place that knows the operating system. It offers `platform_os`, `platform_require`, `file_mode`, `file_owner`, `login_shell`, `sha256_stdin`, `epoch_format`, `lock_fd` and `pkg_hint`. Engine code calls these instead of the tools above.
- **Portable forms where one exists, instead of a seam:** version comparison in pure bash (`version_gt`, `version_ge`, `version_max` in `lib/version.sh`), `find … | sed` for `find -printf`, `paste -sd X -`, `sed -i.bak`, and `git hash-object` for change detection.
- **Enforced:** `tests/portability.test.sh` rejects the GNU-only forms in every engine file except `lib/platform.sh`, with no exception list. It does not scan the bootstrap (its start is part of the port), `tools/`, `.github/` or the tests.
- **Only Linux is implemented.** A macOS branch is written with a macOS CI runner to test it, never before. Until then `install`, `doctor` and `restore` refuse another system at once, with the reason (`platform_require`): a half-working install on an untested system is worse than none.
- **Libraries load their own seam:** `lib/fs.sh` and `lib/profile.sh` source `lib/platform.sh` when the caller has not, because released bootstraps source `lib/profile.sh` alone.
- Linux-only components stay in their modules for now. The port replaces each one with its macOS counterpart: launchd for systemd, the Keychain for gcr, `pbcopy` for `wl-copy`, and Homebrew names in `pkg_hint` and the dependency lists.

## Consequences

- The port to macOS becomes: a bash-3.2-safe start for the bootstrap, a `darwin` branch in each function of `lib/platform.sh`, the Linux-only components above, Homebrew package names, an ADR on case-insensitive identity directories, and a macOS job in CI. No module needs rewriting.
- New engine code cannot reintroduce a GNU-only form without failing `make check`.
- `install`, `doctor` and `restore` fail at once on macOS instead of halfway.
- The lock is unchanged on Linux. Where `flock` is missing, `lock_fd` says so (2) and the run goes on unlocked, as before.

## Evidence

`tests/portability.test.sh` proves that its scanner catches each forbidden form and passes the portable ones, then scans the engine.
`tests/platform.test.sh` checks each primitive on Linux. It also checks that a held lock times out, that version comparison is numeric (2.0.10 > 2.0.9, 3.6 = 3.6.0) and rejects non-versions, and that with a fake `uname`, `install` and `doctor` refuse Darwin and FreeBSD before changing anything.
On this machine, `./doctor` and `git-ssh-doctor --sign` give the same results as before.
