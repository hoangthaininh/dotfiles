# shellcheck shell=bash
# Profiles: the DATA the engine works on, separate from the engine (ADR 0026).
#
# A profile layer is a directory with any of:
#   identity/<id>.conf            identities (registry, git-config syntax)
#   ssh/hosts/<name>.conf.tmpl    optional SSH host templates (SSH_HOSTS)
#   ssh/keys.conf                 passphrase policy of non-identity keys
#   ssh/known_hosts.pinned        host keys of self-hosted forges
#   local.env.example             the local.env names this layer needs
#   agents/instructions.md        rules for AI agents (agents module)
#   agents/claude-settings.json   Claude Code settings to merge (agents module)
#
# PROFILE_PATH (environment, else local.env) lists the layers, base first,
# separated by ':' — e.g. an organisation's profile, then your own:
#   PROFILE_PATH=~/src/acme-dotfiles-profile:profile
# Entries are absolute, ~/…, or relative to the repo. Default: profile — your
# own profile repository, cloned into the engine's profile/ (ignored by the
# engine's git). examples/profile is a fictional one, used by the tests.
# Layers ADD to each other: the same identity or host in two layers is an
# error, never a silent override.

: "${DOTFILES_LOCAL_ENV:=$HOME/.config/dotfiles/local.env}"

# profile_dirs — the layer directories, base first, one per line.
profile_dirs() {
  local raw=${PROFILE_PATH:-} d p owner seen=$'\n'
  local -a parts
  if [[ -z $raw && -f $DOTFILES_LOCAL_ENV ]]; then
    raw=$(sed -n 's/^[[:space:]]*PROFILE_PATH=//p' "$DOTFILES_LOCAL_ENV" | tail -n1)
    if [[ $raw =~ ^\"(.*)\"$ || $raw =~ ^\'(.*)\'$ ]]; then raw=${BASH_REMATCH[1]}; fi
  fi
  if [[ -z $raw ]]; then
    # The default: your own profile, cloned into the engine's profile/ (which
    # the engine ignores). Without one there is no identity to configure.
    [[ -d $DOTFILES/profile ]] || die "no profile: clone your profile repository into $(tildify "$DOTFILES/profile"), or set PROFILE_PATH in $(tildify "$DOTFILES_LOCAL_ENV"). To try the engine with a fictional user: PROFILE_PATH=examples/profile (docs/guide.md)"
    raw=profile
  fi
  IFS=: read -ra parts <<<"$raw"
  for p in "${parts[@]}"; do
    [[ -n $p ]] || continue
    # shellcheck disable=SC2088  # matching a literal "~/" prefix on purpose
    if [[ $p == '~/'* ]]; then
      d=$HOME/${p#'~/'}
    elif [[ $p == /* ]]; then
      d=$p
    else
      d=$DOTFILES/$p
    fi
    no_dot_components "$p" || die "PROFILE_PATH: '$p' must not contain . or .. components"
    safe_path_chars "$p" || die "PROFILE_PATH: '$p' must not contain quotes, backslashes or control characters"
    [[ -d $d ]] || die "PROFILE_PATH: '$p' is not a directory ($d)"
    d=$(cd -- "$d" && pwd -P)
    # Its files become ssh config and signing identities: it must be yours, or
    # root's (an organisation's layer installed system-wide, e.g. in /opt).
    owner=$(stat -c %u "$d")
    [[ $owner == "$EUID" || $owner == 0 || $EUID == 0 ]] || die "PROFILE_PATH: $d is owned by uid $owner, not by you or root"
    [[ $seen != *$'\n'"$d"$'\n'* ]] || die "PROFILE_PATH: $d is listed twice"
    seen+="$d"$'\n'
    printf '%s\n' "$d"
  done
}

# profile_files <relative glob> — matching files of every layer, base first.
# A glob names a collection (identity/*.conf, ssh/hosts/*.conf.tmpl): the same
# member in two layers (the same identity, the same host) is an error. A plain
# path (local.env.example, ssh/keys.conf) is one file per layer: all are used.
profile_files() {
  local d f names=$'\n' n dirs
  dirs=$(profile_dirs) || exit 1 # die inside $( ) only ends the subshell
  while IFS= read -r d; do
    # shellcheck disable=SC2231  # $1 is a glob on purpose
    for f in "$d"/$1; do
      [[ -e $f ]] || continue
      n=${f#"$d"/}
      [[ $1 != *'*'* || $names != *$'\n'"$n"$'\n'* ]] \
        || die "$n is defined in two profile layers (the second: $d) — layers add, they never override"
      names+="$n"$'\n'
      printf '%s\n' "$f"
    done
  done <<<"$dirs"
}

# profile_list <array-name> <relative glob> — profile_files into an array;
# a profile error stops the caller (process substitution would swallow it).
profile_list() {
  local -n _pl_out=$1
  local _pl_s
  _pl_s=$(profile_files "$2") || exit 1
  _pl_out=()
  [[ -z $_pl_s ]] || mapfile -t _pl_out <<<"$_pl_s"
}

# profile_pinned — the engine's pinned forge keys followed by every layer's.
profile_pinned() {
  local f
  local -a pins
  profile_list pins 'ssh/known_hosts.pinned'
  cat "$DOTFILES/ssh/known_hosts.pinned"
  for f in "${pins[@]}"; do
    printf '# from %s\n' "$(profile_rel "$f")"
    cat "$f"
  done
}

# profile_rel <file> — a layer file as shown in messages and headers.
profile_rel() {
  local f=$1
  if [[ $f == "$DOTFILES"/* ]]; then printf '%s' "${f#"$DOTFILES"/}"; else tildify "$f"; fi
}
