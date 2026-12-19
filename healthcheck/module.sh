# shellcheck shell=bash
# Module: healthcheck — run ./doctor monthly, notify only on problems.
# See docs/healthcheck.md and docs/adr/0022.
#
#   ~/.config/systemd/user/dotfiles-healthcheck.service   rendered (repo path)
#   ~/.config/systemd/user/dotfiles-healthcheck.timer   → symlink
#   ~/.local/state/dotfiles/healthcheck/                  logs, last.status

# shellcheck disable=SC2034  # read by ./install --list
MODULE_DESC="Monthly ./doctor --online via a systemd user timer; desktop notification on problems"
# shellcheck disable=SC2034  # read by ./install --list
MODULE_DEPS=(systemd)
# shellcheck disable=SC2034  # read by ./install --deps on macOS
MODULE_DEPS_BREW=() # launchd and osascript: part of macOS
# shellcheck disable=SC2034  # read by ./install --deps
MODULE_DEPS_DESKTOP=(libnotify-bin) # notify-send; without a session, the journal only

HC_UNIT=dotfiles-healthcheck
HC_DIR=$HOME/.config/systemd/user
HC_STALE_DAYS=45 # a monthly timer that has not run for this long is not firing

module_install() {
  local u state
  # The service holds the repo's absolute path: rendered, not linked.
  render_to "$DOTFILES/healthcheck/$HC_UNIT.service.tmpl" "$HC_DIR/$HC_UNIT.service" 644
  link "$DOTFILES/healthcheck/$HC_UNIT.timer" "$HC_DIR/$HC_UNIT.timer"

  if ((NO_SYSTEMD)) || ! command -v systemctl >/dev/null; then
    log_info "timer: not enabled (--no-systemd)"
    return 0
  fi
  # Ask systemd whether its loaded copy is stale: the timer is a link into the
  # repo, so a `git pull` changes it without any file here changing.
  for u in "$HC_UNIT.service" "$HC_UNIT.timer"; do
    if [[ $(systemctl --user show "$u" -p NeedDaemonReload --value 2>/dev/null) == yes ]]; then
      _record changed systemd "systemd --user: daemon-reload ($u changed on disk)"
      _applying && systemctl --user daemon-reload
      break
    fi
  done
  # is-enabled / is-active exit non-zero for "disabled" / "inactive" — the very
  # state of a new machine. Under inherit_errexit that would end the install.
  state="$(systemctl --user is-enabled "$HC_UNIT.timer" 2>/dev/null || true)/$(systemctl --user is-active "$HC_UNIT.timer" 2>/dev/null || true)"
  if [[ $state == enabled/active ]]; then
    _record unchanged systemd "systemd --user: $HC_UNIT.timer enabled, active"
    return 0
  fi
  _record changed systemd "systemd --user: enable --now $HC_UNIT.timer ($state) (undo: systemctl --user disable --now $HC_UNIT.timer)"
  _applying || return 0
  systemctl --user enable --now "$HC_UNIT.timer" >/dev/null 2>&1 \
    || die "could not enable $HC_UNIT.timer — systemctl --user status $HC_UNIT.timer"
}

module_doctor() {
  # shellcheck source=../lib/check.sh
  source "$DOTFILES/lib/check.sh"
  local exec err out vrc next status when rc fails warns mode age
  local state=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/healthcheck
  sec "healthcheck"
  exec=$(sed -n 's/^ExecStart=//p' "$HC_DIR/$HC_UNIT.service" 2>/dev/null)
  if [[ -x $exec ]]; then pass "service runs $(tildify "$exec")"; else fail "service ExecStart '${exec:-missing}' is not an executable — ./install healthcheck"; fi
  if command -v systemd-analyze >/dev/null; then
    # System mode: `--user` needs a running user manager (absent in CI and
    # containers) and then fails without naming any unit. verify also loads,
    # and may complain about, unrelated units: keep lines about ours, and fail
    # closed when it could not verify at all.
    if out=$(systemd-analyze verify "$HC_DIR/$HC_UNIT.timer" "$HC_DIR/$HC_UNIT.service" 2>&1); then vrc=0; else vrc=$?; fi
    err=$(grep -F "$HC_UNIT" <<<"$out")
    if [[ -n $err ]]; then
      fail "systemd-analyze: ${err//$'\n'/ | }"
    elif ((vrc != 0)); then
      fail "systemd-analyze could not verify the units: $(head -n1 <<<"$out")"
    else
      pass "units are valid (systemd-analyze verify)"
    fi
  fi

  if [[ -r $state/last.status ]]; then
    read -r when rc fails warns mode <"$state/last.status"
    age=$((($(date +%s) - when) / 86400))
    status="$(epoch_format "$when" '%Y-%m-%d %H:%M') ($age days ago, $mode)"
    if ((rc == 0 && fails == 0 && warns == 0)); then
      pass "last check $status: clean"
    else
      warn "last check $status: $fails FAIL, $warns WARN — see $(tildify "$state/last.log")"
    fi
    ((age <= HC_STALE_DAYS)) || warn "no check for $age days: the timer is not firing — systemctl --user status $HC_UNIT.timer"
  else
    info "no check has run yet — run one now: systemctl --user start $HC_UNIT.service"
  fi
  if ((NO_SYSTEMD)) || ! command -v systemctl >/dev/null; then
    info "timer state: skipped (--no-systemd)"
  else
    if systemctl --user is-active "$HC_UNIT.timer" >/dev/null 2>&1; then
      next=$(systemctl --user show "$HC_UNIT.timer" -p NextElapseUSecRealtime --value 2>/dev/null)
      pass "timer active; next run: ${next:-unknown}"
    else
      fail "timer not active — ./install healthcheck (or systemctl --user enable --now $HC_UNIT.timer)"
    fi
  fi
  check_result
}
