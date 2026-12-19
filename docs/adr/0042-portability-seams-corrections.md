# 0042. Portability seams: what the first audit missed

- Status: Accepted (amends 0039)
- Date: 2026-12-19

## Context

An independent review of the portability seams (ADR 0039, released in 0.2.6) found that three of its claims did not hold:

- **"The lock is unchanged on Linux."** Before, any `flock` failure stopped the run. After the seam, only a timeout did. A failure such as a file system without locks, or a bad descriptor, let the run go on without the lock, silently, so two installs could write `$HOME` at once.
- **The audit missed GNU-only forms on the main write path.** `cp -T` and `mv -T` keep `lib/fs.sh` from writing through a link into a directory; they are GNU-only, and so is `timeout` (in the health check). The lint did not know these forms, nor `stat --format`, `date --date`, `sort --version-sort`, `readlink -e` or `xargs -r`. A `#` inside quotes could also hide code from it.
- **"Behaviour unchanged"** did not hold for `./restore --list`: it printed absolute paths, because a rewrite of `find -printf` matched a doubled `/`. It did not hold for the git version check either: `2.45.0.rc1` became a false failure.

## Decision

- **The lock:**
  - a timeout says another run is going;
  - **any other failure stops the run** ("cannot lock …");
  - only "no locking tool at all" (rc 2) runs unlocked, and it now says so.
- **Two more seams in `lib/platform.sh`:** `copy_exact` (a file or link, exactly, never into a directory) and `move_into_place` (an atomic rename that never follows a link at the destination). `lib/fs.sh` uses them. The health check's network probe is a bounded wait written in bash, so it no longer needs `timeout`.
- **The lint also refuses:**
  - `cp`/`mv`/`ln -T`;
  - `stat --format` and `--printf`, `date --date`, `sort --version-sort` and `-…V`, `readlink -e`, `sed --in-place`;
  - `timeout`, `xargs -r`.

  A `#` inside quotes no longer ends the code it scans, and `paste -s … file` (with a file operand) is accepted.
- **Versions:** release fields are capped at 18 digits, which bash's 64-bit arithmetic can compare. Git's version is reduced to its release part (`2.45.0.rc1` → `2.45.0`) before it is compared.

## Consequences

- No run proceeds without the lock unless the system has no lock at all, and then it says so.
- The macOS port also needs `copy_exact` and `move_into_place` branches. They are in the write path, which is where they matter most.
- The audit itself now has a test for each form, and the fixture proves the scanner catches it.

## Evidence

`tests/platform.test.sh` checks that a stubbed `flock` failing with 65 stops the install, and that a 19-digit field is not a version. `tests/portability.test.sh` has fixtures for each new form, the quoted `#`, and the `paste` file operand. `tests/restore.test.sh` expects `    ~/.ssh/config` exactly. Each of these fails on the code it covers.
