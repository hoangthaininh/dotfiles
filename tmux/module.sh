# shellcheck shell=bash
# shellcheck disable=SC2088  # messages print literal "~/…" paths on purpose
# Module: tmux — see docs/tmux.md and docs/adr/0017.
#
#   ~/.config/tmux/tmux.conf     → symlink to tmux/tmux.conf (shared)
#   ~/.config/tmux/local.conf      created once, never touched: this machine's overrides
#   ~/.local/bin/tmux-project    → symlink to tmux/bin/tmux-project

# shellcheck disable=SC2034  # read by ./install --list
MODULE_DESC="tmux: Ctrl-Space prefix, splits keep the directory, clipboard, F12 nesting, tmux-project"
# shellcheck disable=SC2034  # read by ./install --list
MODULE_DEPS=(tmux)
# shellcheck disable=SC2034  # read by ./install --deps
MODULE_DEPS_DESKTOP=(wl-clipboard) # the desktop clipboard; without it, OSC 52

TMUX_MIN_VERSION=3.3

module_install() {
  local tmp
  link "$DOTFILES/tmux/tmux.conf" "$HOME/.config/tmux/tmux.conf"
  link "$DOTFILES/tmux/bin/tmux-project" "$HOME/.local/bin/tmux-project"
  tmp=$(mktemp)
  printf '%s\n' '# Machine-local tmux settings (not tracked by dotfiles), sourced last by' \
    '# ~/.config/tmux/tmux.conf. Shared settings belong in the dotfiles repo.' >"$tmp"
  put_file_if_missing "$tmp" "$HOME/.config/tmux/local.conf" 644
  rm -f "$tmp"
  if [[ -e $HOME/.tmux.conf ]]; then
    log_warn "~/.tmux.conf exists: tmux loads it too, BEFORE ~/.config/tmux/tmux.conf — move what it needs into local.conf, then delete it"
  fi
}

# The probe server's socket is NAMED (-L), so it lives in tmux's own short
# directory ($TMUX_TMPDIR or /tmp/tmux-<uid>): a path under a long $TMPDIR
# would exceed a Unix socket's ~108 bytes and the probe would fail.
_tmux_sock=dotfiles-doctor-$$
_tm() { tmux -L "$_tmux_sock" "$@" </dev/null; }

# _tmux_probe <dir> — start an isolated tmux server that has sourced the
# deployed config; errors go to <dir>/errors. stdin is not the terminal (see
# _zsh in zsh/module.sh).
_tmux_probe() {
  local d=$1
  _tm -f /dev/null new-session -d -s probe -c "$HOME" 'sleep 300' || return 1
  _tm source-file "$HOME/.config/tmux/tmux.conf" >"$d/errors" 2>&1 || return 1
}

module_doctor() {
  # shellcheck source=../lib/check.sh
  source "$DOTFILES/lib/check.sh"
  local d v k opt want got conf=$HOME/.config/tmux/tmux.conf
  sec "tmux"
  if ! command -v tmux >/dev/null; then
    if [[ -z ${DOCTOR_SKIP_DEPS:-} ]]; then warn "tmux not installed — $(pkg_hint tmux)"; else info "tmux not installed — skipped"; fi
    check_result
    return
  fi
  v=$(tmux -V | awk '{print $2}' | tr -cd '0-9.')
  if version_ge "$v" "$TMUX_MIN_VERSION"; then
    pass "tmux $v (>= $TMUX_MIN_VERSION)"
  else
    fail "tmux $v is older than $TMUX_MIN_VERSION"
  fi
  ok "tmux-256color terminfo is installed" infocmp tmux-256color
  if [[ -e $HOME/.tmux.conf ]]; then
    warn "~/.tmux.conf is loaded before ~/.config/tmux/tmux.conf — move what it needs into local.conf, then delete it"
  else
    pass "no ~/.tmux.conf shadowing the managed config"
  fi

  d=$(mktemp -d)
  if ! _tmux_probe "$d"; then
    fail "config (and local.conf) do not load cleanly: $(tr '\n' ' ' <"$d/errors")"
  else
    pass "config (and local.conf) load without errors"
    # option|expected — the design decisions the doctor holds the config to
    for k in "prefix|C-Space" "prefix2|C-b" "default-terminal|tmux-256color" \
      "mouse|on" "base-index|1" "mode-keys|vi" "status-position|bottom" "detach-on-destroy|off"; do
      opt=${k%%|*} want=${k#*|}
      got=$(_tm show-options -gv "$opt" 2>/dev/null || _tm show-options -gwv "$opt" 2>/dev/null)
      if [[ $got == "$want" ]]; then pass "$opt = $want"; else fail "$opt is '$got', expected '$want'"; fi
    done
    got=$(_tm show-options -sv escape-time)
    if ((got <= 20)); then pass "escape-time ${got} ms (editors get Esc at once)"; else fail "escape-time ${got} ms delays Esc in editors"; fi
    if _tm show-options -s terminal-features | grep -q 'RGB'; then pass "truecolor (RGB) passes through"; else fail "no RGB terminal feature: colours degrade to 256"; fi
    for k in c '|' - % '"'; do
      if _tm list-keys -T prefix "$k" 2>/dev/null | grep -q 'pane_current_path'; then :; else
        fail "prefix $k does not open in the current directory"
        k=bad
        break
      fi
    done
    [[ $k == bad ]] || pass "new windows and splits keep the current directory"
    if _tm list-keys -T off F12 >/dev/null 2>&1; then pass "F12 suspends/resumes this tmux (nested sessions)"; else fail "no F12 nesting toggle"; fi
    got=$(_tm show-options -sv copy-command)
    if command -v wl-copy >/dev/null; then
      if [[ $got == wl-copy ]]; then pass "copies go to the clipboard (wl-copy)"; else fail "wl-copy installed but copy-command is '$got'"; fi
    elif [[ -n ${WAYLAND_DISPLAY:-} && -z ${DOCTOR_SKIP_DEPS:-} ]]; then
      warn "wl-copy missing: copies reach the clipboard only via OSC 52 — $(pkg_hint wl-clipboard)"
    else
      info "no wl-copy and no Wayland session: copies use OSC 52 only"
    fi
  fi
  _tm kill-server 2>/dev/null
  rm -rf "$d"

  if [[ -L $HOME/.local/bin/tmux-project && -x $HOME/.local/bin/tmux-project ]]; then pass "tmux-project is on PATH (~/.local/bin)"; else fail "~/.local/bin/tmux-project missing — ./install tmux"; fi
  if tmux list-sessions >/dev/null 2>&1; then
    info "a tmux server is running: prefix r (or tmux source ~/.config/tmux/tmux.conf) applies config changes"
  fi
  check_result
}
