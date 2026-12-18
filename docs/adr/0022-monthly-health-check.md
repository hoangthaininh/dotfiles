# 0022. A monthly health check: systemd user timer, notify only on problems

- Status: Accepted; amended by 0023 (reload and drift from systemd's NeedDaemonReload, enabled and active; session bus fallback)
- Date: 2026-12-17

## Context

`./doctor` proves the machine matches the repo and its invariants, but only when someone runs it.
The failures that matter happen silently between runs:

- a key deleted on GitHub;
- an expired `gh` token;
- an uninstalled package;
- a repo pulled without `./install`;
- a hand edit.

A check that nags when everything is fine gets ignored; one that reports a network outage as a failure gets ignored too.

## Decision

- A systemd **user** timer (no root, follows the user's session): first Monday of each month at 10:00, `RandomizedDelaySec=30min`, `Persistent=true` so a missed run happens at the next login.
- The service (`Type=oneshot`, `Nice=10`, idle I/O) runs `bin/dotfiles-healthcheck`, which:
  - waits up to 2 min for github.com, then runs `./doctor --online`, or `./doctor` without network;
  - totals every `Result:` line; a non-zero exit without a result line (drift, crash) counts as a FAIL;
  - writes a timestamped log (12 kept), `last.log` and `last.status`;
  - notifies only on WARN (normal) or FAIL (critical), with the log path and the command to run; exits with the doctor's status, so a failure is visible to `systemctl --user --failed`.
- The service unit is rendered (it holds the repo's absolute path); the timer is linked. `./install` reloads systemd when a unit changed and enables the timer, both skipped with `--no-systemd`.
- The module's doctor checks:
  - the runner exists;
  - `systemd-analyze verify` passes, in system mode, because `--user` needs a running user manager and in CI it failed without naming a unit, a false PASS caught by mutation testing. Only errors about these units count, and a verify that cannot run is a FAIL;
  - the timer is active, with its next run;
  - the last result;
  - a last run older than 45 days, meaning the timer is not firing.
- `./doctor --no-systemd` now also tells module doctors to skip `systemd --user` state.
- Rejected:
  - cron — no catch-up after a powered-off day, no journal, outside the session environment (agent, notifications);
  - weekly runs — more notifications than the rate of change on one workstation warrants;
  - a root/system timer — the checks are per user and need the user's agent and keyring.

## Consequences

- Problems surface within a month without any habit.
- A notification can coincide with a passphrase prompt if a key is not unlocked yet (documented).

## Evidence

`tests/healthcheck.test.sh`:

- units render with this repo's path and verify;
- with a fake doctor and fake notify-send: a clean run is silent, warnings are totalled across doctors at normal urgency, failures are critical and fail the run, a crash without a result counts as a FAIL;
- without network the doctor runs without `--online`;
- logs rotate to 12 and keep the newest;
- the module doctor reports the last failure and a stale timer.

Mutants killed:

- "service runs a missing program";
- "[systemd-analyze] invalid timer", which runs where systemd-analyze is installed.
