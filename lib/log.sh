# shellcheck shell=bash
# Logging helpers. All output goes to stderr; colour only when stderr is a TTY.

# shellcheck disable=SC2034  # colours are also used by lib/fs.sh
if [[ -t 2 ]]; then
  C_RED=$'\e[31m' C_GRN=$'\e[32m' C_YLW=$'\e[33m' C_DIM=$'\e[2m' C_BLD=$'\e[1m' C_OFF=$'\e[0m'
else
  C_RED='' C_GRN='' C_YLW='' C_DIM='' C_BLD='' C_OFF=''
fi

log_step() { printf '%s==> %s%s\n' "$C_BLD" "$*" "$C_OFF" >&2; }
log_info() { printf '    %s\n' "$*" >&2; }
log_ok() { printf '    %sok%s   %s\n' "$C_GRN" "$C_OFF" "$*" >&2; }
log_warn() { printf '    %swarn%s %s\n' "$C_YLW" "$C_OFF" "$*" >&2; }
die() {
  printf '%serror:%s %s\n' "$C_RED" "$C_OFF" "$*" >&2
  exit 1
}

# Pretty-print a path relative to $HOME.
tildify() { printf '%s' "${1/#"$HOME"/\~}"; }

# err_trap_enable — on an unexpected failure (errexit), say where it happened:
# file:line, the failed command and the call chain. `die` is not reported
# (it exits on purpose, with its own message). The report is printed once, at
# the level that enabled it: a failure inside $( ) is reported by the line
# that ran the substitution, not twice.
err_trap_enable() {
  _DOTFILES_ERR_LEVEL=$BASH_SUBSHELL
  set -o errtrace
  trap '_err_report $? "$BASH_COMMAND"' ERR
}
_err_report() {
  local rc=$1 cmd=$2 i where='' chain=''
  ((BASH_SUBSHELL == _DOTFILES_ERR_LEVEL)) || return 0
  where="${BASH_SOURCE[1]#"${DOTFILES:-}"/}:${BASH_LINENO[0]}"
  for ((i = 1; i < ${#FUNCNAME[@]} - 1; i++)); do chain+="${chain:+ ← }${FUNCNAME[i]}"; done
  printf '%serror:%s unexpected failure (exit %d) at %s%s\n       command: %s\n' \
    "$C_RED" "$C_OFF" "$rc" "$where" "${chain:+ in $chain}" "$cmd" >&2
}
