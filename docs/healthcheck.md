# Health check

The `healthcheck` module runs `./doctor --online` on the first Monday of every month and stays silent unless something is wrong.
It catches what drifts while nobody looks:

- a key removed from GitHub;
- a `gh` login that expired;
- a package uninstalled;
- a hand edit;
- a repo updated without `./install`.

## What runs

```text
~/.config/systemd/user/dotfiles-healthcheck.timer     → symlink to healthcheck/dotfiles-healthcheck.timer
~/.config/systemd/user/dotfiles-healthcheck.service     rendered (holds this repo's path)
bin/dotfiles-healthcheck                                the runner
~/.local/state/dotfiles/healthcheck/                    <date>-<time>.log (12 kept), last.log, last.status, last.json
```

| Step | Behaviour |
|---|---|
| When | First Monday of the month, 10:00 (up to 30 min later). If the machine was off, at the next login (`Persistent=true`). On a headless machine, only while you are logged in, unless lingering is on (`loginctl enable-linger`) |
| Network | Waits up to 2 min for github.com. Without network it runs the offline checks only and says so in the log, instead of reporting an outage |
| Result | Every module doctor's `Result:` line is totalled |
| Clean | Nothing is shown. The log is kept |
| WARN | Desktop notification, normal urgency |
| FAIL (or a crash) | Desktop notification, **critical** urgency. The service ends as *failed* (`systemctl --user --failed`) |

## Use

```bash
systemctl --user list-timers dotfiles-healthcheck.timer    # next run
systemctl --user start dotfiles-healthcheck.service        # run now
less ~/.local/state/dotfiles/healthcheck/last.log          # last report
journalctl --user -u dotfiles-healthcheck -n 20            # last runs, one line each
./doctor healthcheck                                        # timer active, last result, still firing?
```

To act on a notification, run `./doctor` in the repo and follow its messages.

On macOS (experimental, ADR 0046) a LaunchAgent replaces the timer: `~/Library/LaunchAgents/dotfiles.healthcheck.plist`, the 1st of every month at 10:00 (a time missed while the Mac slept runs at wake), with Homebrew on its `PATH`. Run it now: `launchctl kickstart gui/$(id -u)/dotfiles.healthcheck`; its state: `launchctl print gui/$(id -u)/dotfiles.healthcheck`. Notifications go through `osascript`.

Turn it off on one machine: `systemctl --user disable --now dotfiles-healthcheck.timer`. Note that `./install` enables it again and `./doctor` reports it; run `./install` with explicit modules on such a machine.

## Machine-readable report (fleets)

`./doctor --json` prints one JSON document on stdout (the human report goes to stderr); every health check keeps the last one as `~/.local/state/dotfiles/healthcheck/last.json`.
A fleet tool (Ansible, osquery, an MDM script) collects that file; nothing is sent anywhere by dotfiles itself.
Exit status: `0` nothing failed (warnings allowed), `1` a check failed or something drifted. Design: [ADR 0028](adr/0028-doctor-json-report.md).

```json
{
  "schema": 1, "tool": "dotfiles-doctor", "time": "2026-12-18T10:00:00+07:00", "host": "laptop",
  "repo": {"path": "/home/me/dotfiles", "commit": "093c1a9…", "dirty": false},
  "ok": false, "exit": 1,
  "summary": {"fail": 1, "warn": 0, "pass": 87, "drift": 1},
  "drift": [{"kind": "file", "item": "/home/me/.ssh/config"}],
  "checks": [{"module": "identity", "section": "Files & permissions", "status": "fail", "message": "~/.ssh/config is a regular file, 600"}]
}
```

`status` is `pass`, `fail`, `warn` or `info`. New fields may be added within schema 1; a field is never removed or changes meaning without a new `schema`.

```bash
./doctor --json 2>/dev/null | jq -r '.checks[] | select(.status != "pass") | "\(.status) \(.module): \(.message)"'
```

## Notes

- `--online` uses the SSH agent. A key that is not unlocked yet may make gcr ask for its passphrase during the check. Ticking *"Automatically unlock … whenever I'm logged in"* the first time avoids it.
- The service runs at idle I/O priority and `Nice=10`; a full check takes a few seconds.
- Design: [ADR 0022](adr/0022-monthly-health-check.md).
