#!/usr/bin/env bash
# The systemd --user paths that every other test skips with NO_SYSTEMD=1: the
# ssh module masks the racing ssh-agent.socket and points SSH_AUTH_SOCK at gcr;
# the healthcheck module enables its timer and reloads changed units; the
# doctor checks them. Runs against a stateful FAKE systemctl first on PATH:
# the real user manager is never touched.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
unset NO_SYSTEMD
if [[ $_PLATFORM_OS == darwin ]]; then
  # macOS has no systemd: the healthcheck's LaunchAgent is loaded through
  # launchctl instead — a fake that logs, the real launchd is never touched.
  fake=$(t_tmpdir)
  cat >"$fake/launchctl" <<EOF
#!/bin/sh
echo "\$*" >>"$T_ROOT/launchctl"
case "\$1" in print) [ -e "$T_ROOT/loaded" ] ;; bootstrap) touch "$T_ROOT/loaded" ;; esac
EOF
  chmod +x "$fake/launchctl"
  export PATH="$fake:$PATH"
  out=$("$REPO/install" --dry-run 2>&1) || fail "dry run failed: $out"
  assert_contains "$out" "launchd: load dotfiles.healthcheck" "dry run: the LaunchAgent would be loaded"
  [[ ! -e $T_ROOT/loaded ]] || fail "the dry run loaded the LaunchAgent"
  "$REPO/install" >/dev/null 2>&1 || fail "install failed"
  assert_contains "$(cat "$T_ROOT/launchctl")" "bootstrap gui/$(id -u) $HOME/Library/LaunchAgents/dotfiles.healthcheck.plist" "install loads the LaunchAgent"
  out=$("$REPO/install" --dry-run 2>&1)
  [[ $out != *"launchd: load"* ]] || fail "a second run would load the LaunchAgent again: $out"
  out=$("$REPO/doctor" healthcheck 2>&1) || fail "doctor failed: $out"
  assert_contains "$out" "LaunchAgent loaded" "the doctor sees it loaded"
  echo "systemd: ok (macOS: launchd)"
  exit 0
fi
S=$(t_tmpdir) # the fake manager's state
fake=$(t_tmpdir)
cat >"$fake/systemctl" <<'EOF'
#!/usr/bin/env bash
# A fake `systemctl --user` with state in $FAKE_SD: enabled/<unit>, active/<unit>,
# reload/<unit>, env, gcr (gcr-ssh-agent.socket installed). Every call is logged.
S=$FAKE_SD
[[ $1 == --user ]] && shift
echo "$*" >>"$S/log"
mkdir -p "$S/enabled" "$S/active" "$S/reload"
case $1 in
  cat) [[ $2 == gcr-ssh-agent.socket && -e $S/gcr ]] ;;
  is-enabled) cat "$S/enabled/$2" 2>/dev/null || { echo disabled; exit 1; } ;;
  is-active) if [[ -e $S/active/$2 ]]; then echo active; else echo inactive; exit 3; fi ;;
  disable) shift; [[ $1 == --now ]] && shift; for u; do echo disabled >"$S/enabled/$u"; rm -f "$S/active/$u"; done ;;
  enable) shift; [[ $1 == --now ]] && shift; for u; do echo enabled >"$S/enabled/$u"; : >"$S/active/$u"; done ;;
  mask) echo masked >"$S/enabled/$2"; rm -f "$S/active/$2" ;;
  show-environment) cat "$S/env" 2>/dev/null; true ;;
  set-environment) shift; for kv; do grep -v "^${kv%%=*}=" "$S/env" 2>/dev/null >"$S/env.new"; echo "$kv" >>"$S/env.new"; mv "$S/env.new" "$S/env"; done ;;
  show)
    case "$4 $5" in # show <unit> -p <property> --value
      "NeedDaemonReload --value") cat "$S/reload/$2" 2>/dev/null || echo no ;;
      "NextElapseUSecRealtime --value") echo "Mon 2027-01-04 10:00:00" ;;
    esac ;;
  daemon-reload) rm -f "$S"/reload/* ;;
esac
EOF
chmod +x "$fake/systemctl"
export PATH="$fake:$PATH" FAKE_SD=$S XDG_RUNTIME_DIR=$S/run
mkdir -p "$S/enabled" "$S/run"
# A fresh Ubuntu desktop: gcr installed, the racing ssh-agent.socket enabled.
: >"$S/gcr"
echo enabled >"$S/enabled/ssh-agent.socket"
inst() { "$REPO/install" "$@" 2>&1; }
changes() { grep -vE '^(show|is-|cat)' "$S/log" 2>/dev/null || true; } # state-changing calls

# --- dry run: looks, changes nothing --------------------------------------------------
out=$(inst --dry-run) || fail "dry run failed: $out"
assert_contains "$out" "would systemd  systemd --user: mask ssh-agent.socket" "dry run reports the mask"
assert_eq "$(changes)" "" "dry run made a state-changing systemctl call"

# --- install: mask the racing agent, gcr's socket for everyone, the timer on ----------
out=$(inst) || fail "install failed: $out"
assert_eq "$(cat "$S/enabled/ssh-agent.socket")" masked "ssh-agent.socket masked"
grep -qx "SSH_AUTH_SOCK=$S/run/gcr/ssh" "$S/env" || fail "SSH_AUTH_SOCK not set to gcr's socket in the user manager"
[[ -e $S/active/dotfiles-healthcheck.timer ]] || fail "the health check timer was not enabled and started"
assert_contains "$out" "undo: systemctl --user unmask ssh-agent.socket" "the change says how to undo it"

# --- idempotent; drift-free; the doctor sees the state --------------------------------
: >"$S/log"
assert_contains "$(inst)" "done: 0 changed" "a second install changes nothing"
assert_eq "$(changes)" "" "a second install made a state-changing systemctl call"
"$REPO/install" --check >/dev/null 2>&1 || fail "--check reports drift after install"
out=$("$REPO/doctor" healthcheck 2>&1) || fail "doctor failed: $out"
assert_contains "$out" "timer active; next run: Mon 2027-01-04" "doctor sees the active timer"

# --- a unit file changed on disk (git pull): drift, then a reload -----------------------
echo yes >"$S/reload/dotfiles-healthcheck.timer"
"$REPO/install" --check >/dev/null 2>&1 && fail "--check missed a unit that needs daemon-reload"
inst >/dev/null || fail "install failed"
grep -qx daemon-reload "$S/log" || fail "install did not daemon-reload a changed unit"

# --- someone stops the timer; another manager takes SSH_AUTH_SOCK -----------------------
rm -f "$S/active/dotfiles-healthcheck.timer"
out=$("$REPO/doctor" healthcheck 2>&1) && fail "doctor passed a stopped timer"
assert_contains "$out" "timer not active" "doctor reports the stopped timer"
"$REPO/install" --check >/dev/null 2>&1 && fail "--check missed a stopped timer"
echo "SSH_AUTH_SOCK=/tmp/other-agent" >"$S/env"
"$REPO/install" --check >/dev/null 2>&1 && fail "--check missed a lost SSH_AUTH_SOCK"
inst >/dev/null || fail "install did not repair"
"$REPO/install" --check >/dev/null 2>&1 || fail "install did not restore the timer and SSH_AUTH_SOCK"

# --- a machine without gcr (headless): agents are left alone ---------------------------
rm -f "$S/gcr"
echo enabled >"$S/enabled/ssh-agent.socket"
: >"$S/log"
out=$(inst) || fail "install failed without gcr: $out"
assert_contains "$out" "gcr-ssh-agent not present" "headless: says why it does nothing"
assert_eq "$(cat "$S/enabled/ssh-agent.socket")" enabled "headless: ssh-agent.socket untouched"
echo "systemd: ok"
