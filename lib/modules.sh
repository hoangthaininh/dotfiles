# shellcheck shell=bash
# The modules ./install and ./doctor run when none are named.
# Order matters: identity writes into directories that ssh and git own.
# shellcheck disable=SC2034  # used by install and doctor
DEFAULT_MODULES=(ssh git identity zsh starship tmux secrets agents healthcheck)

# check_modules <module...> — die on an unknown name BEFORE anything runs: a
# typo after valid names must not leave those applied and the rest not.
check_modules() {
  local m
  for m; do
    valid_slug "$m" && [[ -f $DOTFILES/$m/module.sh ]] || die "unknown module: $m (see ./install --list)"
  done
}
