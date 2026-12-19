#!/usr/bin/env bash
# healthcheck module: units render with this repo's path and verify; the
# runner logs, totals the doctors' results, notifies only on problems, falls
# back to offline checks without network, and rotates its logs.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
t_install >/dev/null 2>&1 || fail "install failed"
U=$HOME/.config/systemd/user
P=$HOME/Library/LaunchAgents/dotfiles.healthcheck.plist
if [[ $_PLATFORM_OS == darwin ]]; then # a LaunchAgent, no systemd units
  [[ ! -e $U ]] || fail "systemd units written on macOS"
  plutil -lint "$P" >/dev/null || fail "the LaunchAgent is not a valid property list: $(plutil -lint "$P")"
  assert_eq "$(plutil -extract ProgramArguments.0 raw -o - "$P")" "$REPO/bin/dotfiles-healthcheck" "LaunchAgent runs this repo's runner"
  assert_eq "$(plutil -extract StartCalendarInterval.Day raw -o - "$P")" 1 "monthly, on the 1st"
  assert_eq "$(plutil -extract EnvironmentVariables.PATH raw -o - "$P")" "$HOME/.local/bin:/opt/homebrew/bin:/opt/homebrew/sbin:/usr/bin:/bin:/usr/sbin:/sbin" "Homebrew's bash 5 and tools on the LaunchAgent's PATH"
  out=$("$REPO/doctor" --no-systemd healthcheck 2>&1) || fail "healthcheck doctor failed: $out"
  assert_contains "$out" "LaunchAgent is a valid property list" "the doctor checks the LaunchAgent"
else
  [[ ! -e $P ]] || fail "a LaunchAgent written on Linux"
  assert_eq "$(sed -n 's/^ExecStart=//p' "$U/dotfiles-healthcheck.service")" "$REPO/bin/dotfiles-healthcheck" "service runs this repo's runner"
  [[ $(readlink "$U/dotfiles-healthcheck.timer") == "$REPO/healthcheck/dotfiles-healthcheck.timer" ]] || fail "timer not linked"
fi
if [[ $_PLATFORM_OS != darwin ]] && command -v systemd-analyze >/dev/null; then
  out=$(systemd-analyze verify "$U/dotfiles-healthcheck.timer" "$U/dotfiles-healthcheck.service" 2>&1) \
    || fail "systemd-analyze verify: $out"
  [[ $out != *dotfiles-healthcheck* ]] || fail "systemd-analyze verify: $out"
  # Without a user session (CI, containers) the doctor must still verify.
  out=$(env -u XDG_RUNTIME_DIR -u DBUS_SESSION_BUS_ADDRESS "$REPO/doctor" --no-systemd healthcheck 2>&1) || {
    printf '%s\n' "$out"
    fail "healthcheck doctor fails without a user session"
  }
  assert_contains "$out" "units are valid" "units verified without a user session"
fi

# --- the runner, against a fake doctor and a fake notify-send -----------------------
r=$(t_tmpdir)
cp -a "$REPO"/. "$r"
cat >"$r/doctor" <<'FAKE'
#!/usr/bin/env bash
echo "args:$*" >>"$FAKE_CALLS"
printf '%b' "$FAKE_OUT" >&2
printf '{"fake":%s}\n' "$FAKE_RC"
exit "$FAKE_RC"
FAKE
bin=$(t_tmpdir)
cat >"$bin/notify-send" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE_NOTES"
FAKE
cp "$bin/notify-send" "$bin/osascript" # macOS: the notification goes through osascript
chmod +x "$bin/notify-send" "$bin/osascript"
export PATH="$bin:$PATH" FAKE_CALLS=$T_ROOT/calls FAKE_NOTES=$T_ROOT/notes \
  DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent HEALTHCHECK_PROBE=127.0.0.1/1 HEALTHCHECK_NET_WAIT=0
S=$HOME/.local/state/dotfiles/healthcheck
hc() { "$r/bin/dotfiles-healthcheck" >/dev/null 2>&1; }

FAKE_OUT='── Result: 0 FAIL, 0 WARN\n── Result: 0 FAIL, 0 WARN\n' FAKE_RC=0 hc || fail "clean run exited non-zero"
[[ ! -e $FAKE_NOTES ]] || fail "a clean run notified"
assert_eq "$(cut -d' ' -f2- "$S/last.status")" "0 0 0 offline" "clean status"
assert_eq "$(cat "$FAKE_CALLS")" "args:--json" "offline: doctor runs without --online"
assert_eq "$(cat "$S/last.json")" '{"fake":0}' "the JSON report is kept as last.json"
grep -q 'Result: 0 FAIL' "$S/last.log" || fail "the human report is not in the log"
grep -q 'online checks skipped' "$S/last.log" || fail "offline fallback not logged"

FAKE_OUT='Result: 0 FAIL, 2 WARN\nResult: 0 FAIL, 1 WARN\n' FAKE_RC=0 hc || fail "a warning run must exit 0"
[[ $_PLATFORM_OS == darwin ]] || assert_contains "$(cat "$FAKE_NOTES")" "--urgency=normal" "warnings notify at normal urgency"
assert_contains "$(cat "$FAKE_NOTES")" "0 FAIL, 3 WARN" "warnings are totalled over every doctor"
rm -f "$FAKE_NOTES"

FAKE_OUT='Result: 1 FAIL, 0 WARN\nResult: 0 FAIL, 0 WARN\n' FAKE_RC=1 hc && fail "a failing doctor must fail the run"
[[ $_PLATFORM_OS == darwin ]] || assert_contains "$(cat "$FAKE_NOTES")" "--urgency=critical" "failures notify at critical urgency"
assert_contains "$(cat "$FAKE_NOTES")" "1 FAIL, 0 WARN" "failures notify"
assert_eq "$(cut -d' ' -f2-4 "$S/last.status")" "1 1 0" "failure status"
rm -f "$FAKE_NOTES"

FAKE_OUT='drift: 1 item(s) differ\n' FAKE_RC=1 hc && fail "a crash must fail the run"
assert_eq "$(cut -d' ' -f3 "$S/last.status")" "1" "a failure without a result line still counts as a FAIL"

# Online: with the forge reachable, the doctor runs with --online.
# (A listener needs a tool beyond bash; python3 where available.)
L=$(t_tmpdir)
if command -v python3 >/dev/null; then
  python3 -c 'import socket,sys,time
s=socket.socket(); s.bind(("127.0.0.1",0)); s.listen(); print(s.getsockname()[1]); sys.stdout.flush(); time.sleep(30)' >"$L/port" &
  lpid=$!
  for _ in {1..20}; do
    [[ -s $L/port ]] && break
    sleep 0.1
  done
  : >"$FAKE_CALLS"
  FAKE_OUT='Result: 0 FAIL, 0 WARN\n' FAKE_RC=0 HEALTHCHECK_PROBE=127.0.0.1/$(<"$L/port") hc || fail "online clean run failed"
  kill "$lpid" 2>/dev/null || true
  wait "$lpid" 2>/dev/null || true
  assert_eq "$(cat "$FAKE_CALLS")" "args:--json --online" "reachable forge: doctor runs with --online"
  assert_eq "$(cut -d' ' -f5 "$S/last.status")" "online" "online mode recorded"
fi

# Rotation: at most 12 logs, newest kept.
for i in $(seq -w 1 15); do : >"$S/20200101-0000$i.log"; done
FAKE_OUT='Result: 0 FAIL, 0 WARN\n' FAKE_RC=0 hc
assert_eq "$(($(find "$S" -name '*-*.log' | wc -l)))" "12" "logs are rotated to 12"
[[ -e $S/$(readlink "$S/last.log") ]] || fail "rotation deleted the newest log"

# --- module doctor reads the last result ----------------------------------------------
FAKE_OUT='Result: 1 FAIL, 0 WARN\n' FAKE_RC=1 hc || true # a failing run, on purpose
out=$("$REPO/doctor" --no-systemd healthcheck 2>&1)
assert_contains "$out" "last check" "doctor reports the last run"
assert_contains "$out" "1 FAIL, 0 WARN" "doctor surfaces the last failure"
printf '%s 0 0 0 online\n' "$(($(date +%s) - 60 * 86400))" >"$S/last.status"
assert_contains "$("$REPO/doctor" --no-systemd healthcheck 2>&1)" "the timer is not firing" "a stale last run is reported"
echo "healthcheck: ok"
