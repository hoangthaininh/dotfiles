# shellcheck shell=bash
# Module: starship — prompt configuration (docs/adr/0016). The zsh module
# initialises the prompt; this module owns its config, at starship's default
# path so that every shell finds it without STARSHIP_CONFIG.

# shellcheck disable=SC2034  # read by ./install --list
MODULE_DESC="Starship prompt: any-font, theme-following, shows the repo's git identity"
# shellcheck disable=SC2034  # read by ./install --list
MODULE_DEPS=(starship)
# shellcheck disable=SC2034  # read by ./install --deps on macOS
MODULE_DEPS_BREW=(starship)

module_install() {
  link "$DOTFILES/starship/starship.toml" "$HOME/.config/starship.toml"
}

module_doctor() {
  # shellcheck source=../lib/check.sh
  source "$DOTFILES/lib/check.sh"
  local err cfg
  sec "starship"
  if ! command -v starship >/dev/null; then
    if [[ -z ${DOCTOR_SKIP_DEPS:-} ]]; then warn "starship not installed — $(pkg_hint starship)"; else info "starship not installed — skipped"; fi
    check_result
    return
  fi
  # A bad config does not fail: starship falls back to defaults and logs.
  err=$(cd "$HOME" && env -u STARSHIP_CONFIG STARSHIP_LOG=warn starship prompt 2>&1 >/dev/null)
  if [[ -z $err ]]; then pass "config parses without warnings"; else fail "starship: ${err//$'\n'/ | }"; fi
  # STARSHIP_CONFIG set by a shell file would silently replace this config.
  if command -v zsh >/dev/null; then
    # shellcheck disable=SC2016  # expanded by zsh
    cfg=$(env -i HOME="$HOME" TERM=xterm-256color PATH=/usr/bin:/bin zsh -i -c 'print -r -- ${STARSHIP_CONFIG-}' 2>/dev/null </dev/null)
    if [[ -z $cfg ]]; then pass "no STARSHIP_CONFIG override in zsh"; else fail "zsh sets STARSHIP_CONFIG=$cfg — remove it (from ~/.zshrc) so ~/.config/starship.toml applies"; fi
  fi
  check_result
}
