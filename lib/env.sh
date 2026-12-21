# shellcheck shell=bash
# shellcheck source=platform.sh
# Needs lib/platform.sh; loaded here when the caller has not.
[[ $(type -t file_mode) == function ]] || source "${BASH_SOURCE[0]%/*}/platform.sh"
# Machine-local data (emails, hostnames) lives OUTSIDE the repo, in a
# NAME=value file that is parsed — never sourced — so it cannot run code.
#
#   DOTFILES_LOCAL_ENV  default: ~/.config/dotfiles/local.env  (mode 600)
#
# Precedence: a variable already set in the environment wins over the file.
# Only names the repo knows are loaded; others are skipped, and reported once
# per run by local_env_report_unknown (a typo, or a value an identity that left
# the registry no longer needs). The file must not be writable by anyone else (its values become signing
# e-mails and ssh hostnames).

: "${DOTFILES_LOCAL_ENV:=$HOME/.config/dotfiles/local.env}"

# local_env_examples — the engine's local.env.example and every profile layer's.
local_env_examples() {
  local -a ex
  profile_list ex 'local.env.example'
  printf '%s\n' "$DOTFILES/local.env.example" "${ex[@]}"
}

# local_env_known_names — every NAME local.env may set, one per line: those in
# the local.env.example files, EMAIL_<ID> per identity, and {{ VARS }} of host
# templates (lib/profile.sh: all of these come from the profile layers).
local_env_known_names() {
  local f examples
  local -a ids hosts
  examples=$(local_env_examples) || exit 1
  profile_list ids 'identity/*.conf'
  profile_list hosts 'ssh/hosts/*.conf.tmpl'
  while IFS= read -r f; do
    sed -n 's/^\([A-Z][A-Z0-9_]*\)=.*/\1/p' "$f"
  done <<<"$examples"
  for f in "${ids[@]}"; do
    printf 'EMAIL_%s\n' "$(basename "$f" .conf | tr 'a-z-' 'A-Z_')"
  done
  for f in "${hosts[@]}"; do template_vars "$f"; done
  return 0
}

# shellcheck disable=SC2094  # tildify only formats the path; nothing writes the file
load_local_env() {
  [[ -f $DOTFILES_LOCAL_ENV ]] || return 0
  local line k v n=0 owner mode known
  read -r owner mode < <(file_owner_mode "$DOTFILES_LOCAL_ENV") || true # missing → empty → refused below
  [[ $owner == "$EUID" ]] || die "$(tildify "$DOTFILES_LOCAL_ENV") is not owned by you (uid $owner)"
  ((8#$mode & 8#022)) && die "$(tildify "$DOTFILES_LOCAL_ENV") is writable by others (mode $mode) — chmod 600 $(tildify "$DOTFILES_LOCAL_ENV")"
  known=$(local_env_known_names) || exit 1
  known=$'\n'$known$'\n'
  while IFS= read -r line || [[ -n $line ]]; do
    n=$((n + 1))
    [[ $line != *$'\r' ]] \
      || die "$(tildify "$DOTFILES_LOCAL_ENV"):$n: Windows (CRLF) line endings — convert: sed -i.bak 's/\r\$//' $(tildify "$DOTFILES_LOCAL_ENV") && rm $(tildify "$DOTFILES_LOCAL_ENV").bak"
    [[ $line =~ ^[[:space:]]*(#|$) ]] && continue
    [[ $line =~ ^([^=]*)=(.*)$ ]] || die "$(tildify "$DOTFILES_LOCAL_ENV"):$n: expected NAME=value"
    k=${BASH_REMATCH[1]}
    v=${BASH_REMATCH[2]}
    valid_env_name "$k" || die "$(tildify "$DOTFILES_LOCAL_ENV"):$n: expected NAME=value"
    # Values only: names that change how the shell, git or ssh behave are not data.
    case $k in
      PATH | HOME | IFS | ENV | BASH_ENV | SHELLOPTS | BASHOPTS | PS4 | CDPATH | GLOBIGNORE | \
        LD_* | GIT_* | SSH_AUTH_SOCK | SSH_ASKPASS* | DOTFILES_* | NO_SYSTEMD | TMPDIR | XDG_*)
        die "$(tildify "$DOTFILES_LOCAL_ENV"):$n: $k cannot be set from local.env"
        ;;
      *) ;;
    esac
    [[ $known == *$'\n'"$k"$'\n'* ]] || continue
    if [[ $v =~ ^\"(.*)\"$ || $v =~ ^\'(.*)\'$ ]]; then v=${BASH_REMATCH[1]}; fi
    [[ -n ${!k+x} ]] || export "$k=$v"
  done <"$DOTFILES_LOCAL_ENV"
}

# local_env_report_unknown — warn about names in local.env that nothing uses.
local_env_report_unknown() {
  [[ -f $DOTFILES_LOCAL_ENV ]] || return 0
  local known k unknown=()
  known=$(local_env_known_names) || exit 1
  known=$'\n'$known$'\n'
  while IFS= read -r k; do
    [[ $known == *$'\n'"$k"$'\n'* ]] || unknown+=("$k")
  done < <(sed -n 's/^[[:space:]]*\([A-Z][A-Z0-9_]*\)=.*/\1/p' "$DOTFILES_LOCAL_ENV")
  ((${#unknown[@]} == 0)) \
    || log_warn "$(tildify "$DOTFILES_LOCAL_ENV"): ignored, not used by this repo (a typo? an identity that left?): ${unknown[*]}"
}

# The comment line directly above NAME= in a local.env.example, used as a prompt hint.
_example_hint() {
  local -a ex
  mapfile -t ex < <(local_env_examples)
  awk -v n="$1" '
    FNR == 1 { c = "" }
    /^#/ { c = $0; next }
    index($0, n "=") == 1 { sub(/^# ?/, "", c); print c; exit }
    { c = "" }' "${ex[@]}" 2>/dev/null
}

# The placeholder value of NAME in a local.env.example (empty if none).
_example_value() {
  local -a ex
  mapfile -t ex < <(local_env_examples)
  awk -v n="$1" 'index($0, n "=") == 1 { print substr($0, length(n) + 2); exit }' \
    "${ex[@]}" 2>/dev/null
}

# _local_env_append NAME VALUE — add NAME=VALUE to local.env (created 600).
_local_env_append() {
  mkdir -p "$(dirname "$DOTFILES_LOCAL_ENV")"
  (
    umask 077
    # The parser accepts a last line without a newline; appending to it would
    # glue two settings together (SSH_HOSTS=EMAIL_X=…).
    if [[ -s $DOTFILES_LOCAL_ENV && $(tail -c1 "$DOTFILES_LOCAL_ENV" | od -An -tx1 | tr -d ' ') != 0a ]]; then
      printf '\n' >>"$DOTFILES_LOCAL_ENV"
    fi
    printf '%s=%s\n' "$1" "$2" >>"$DOTFILES_LOCAL_ENV"
  )
}

# local_env_set NAME VALUE — set NAME=VALUE in local.env, replacing any line
# for NAME. The new file is written beside it (mode 600) and moved over it: an
# interruption leaves the old file whole, never half a file of e-mails.
local_env_set() {
  local tmp
  if [[ ! -f $DOTFILES_LOCAL_ENV ]]; then
    _local_env_append "$1" "$2"
    return 0
  fi
  tmp=$(mktemp "$DOTFILES_LOCAL_ENV.XXXXXX")
  {
    grep -v "^[[:space:]]*$1=" "$DOTFILES_LOCAL_ENV" || true
    printf '%s=%s\n' "$1" "$2"
  } >"$tmp"
  mv -f -- "$tmp" "$DOTFILES_LOCAL_ENV"
}

# require_var NAME — ensure NAME is set to a real value. Interactive apply:
# prompt and persist. Anything else (dry-run, check, no TTY): fail closed.
# A value still equal to the placeholder in local.env.example is rejected —
# a copied-but-unedited example must not become a signing email or a hostname.
require_var() {
  local name=$1 val hint placeholder
  placeholder=$(_example_value "$name")
  if [[ -n ${!name:-} ]]; then
    # Values end up inside generated config files: one with a newline (possible
    # from the environment, which wins over local.env) would inject lines.
    no_control_chars "${!name}" || die "$name contains a control character (newline, tab, …)"
    [[ -z $placeholder || ${!name} != "$placeholder" ]] \
      || die "$name is still the placeholder from local.env.example ('$placeholder') — set the real value in $(tildify "$DOTFILES_LOCAL_ENV")"
    return 0
  fi
  if [[ $DOTFILES_MODE != apply || ! -t 0 ]]; then
    die "$name is not set — add it to $(tildify "$DOTFILES_LOCAL_ENV") (see local.env.example)"
  fi
  hint=$(_example_hint "$name")
  read -r -p "    $name${hint:+ ($hint)}: " val
  [[ -n $val ]] || die "empty value for $name"
  [[ $val != "$placeholder" ]] || die "that is the placeholder from local.env.example, not a real value"
  [[ $val != *'{{'* ]] || die "value for $name must not contain '{{'"
  no_control_chars "$val" || die "value for $name must not contain control characters"
  _local_env_append "$name" "$val"
  export "$name=$val"
  log_info "saved $name to $(tildify "$DOTFILES_LOCAL_ENV")"
}
