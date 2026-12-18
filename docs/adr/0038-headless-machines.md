# 0038. Headless machines: detect, do not configure

- Status: Accepted (amends 0037)
- Date: 2026-12-18

## Context

The engine was written on a desktop, and a server or a container (no display, reached over SSH) was planned as a "role" that would turn modules on and off. Tracing every module showed that the run time already adapts:

- `ssh` leaves agents alone when gcr is not installed;
- `tmux` copies through `wl-copy` when it exists and through OSC 52 otherwise;
- the health check notifies the desktop only when a session bus exists, and writes to the journal in every case;
- the doctor reports the clipboard as information, not as a failure, without a Wayland session.

What did not adapt was the package list: `./install --deps`, and so the bootstrap, installed `wl-clipboard` and `libnotify-bin` on machines that can use neither.

A role switch would add a second code path to every module and double the tests, for a difference the modules already handle.

## Decision

- **No role.** Modules keep detecting what the machine has at run time. A machine-wide switch is added only when a module must behave differently in a way it cannot detect.
- **Packages:** a module lists the packages that only serve a graphical session in `MODULE_DEPS_DESKTOP` (optional). `./install --deps --headless` leaves them out; `./install --list` shows them as "desktop only". `--headless` is refused without `--deps`, because nothing else depends on it.
- **The bootstrap detects the machine:** it is a desktop when a display manager is installed (`/etc/systemd/system/display-manager.service`) or it runs in a graphical session (`WAYLAND_DISPLAY`, `DISPLAY`), and headless otherwise. It prints the result and why. `--headless` and `--desktop` override it; a server reached with `ssh -X` has a `DISPLAY` and is taken for a desktop (the harmless direction: more packages). With a release that has no `--headless` (before 0.3.0), it installs every package, and says so.

## Consequences

- A server gets only the packages it uses. The same engine, profile and doctor serve both kinds of machine.
- On a headless machine the monthly health check runs only while its owner's user manager runs: at a login, or always with lingering (`loginctl enable-linger`, which is left to the person). `Persistent=true` catches a missed run up at the next login.
- A new module with a desktop-only package declares it in `MODULE_DEPS_DESKTOP` ([modules.md](../modules.md)).

## Evidence

`tests/lib.test.sh`: `--deps` is the union of the `--list` lines, `--deps --headless` leaves out the desktop-only packages (also for named modules), and `--headless` alone is refused. `tests/bootstrap.test.sh`, with fake `sudo` and `apt-get`: `--headless` installs no `wl-clipboard` and `--desktop` does; without a flag, no display manager and no graphical session is detected as headless, and a display manager as a desktop. `tests/systemd.test.sh`: without gcr, `ssh-agent.socket` is left alone.
