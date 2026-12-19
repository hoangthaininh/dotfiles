# shellcheck shell=bash
# shellcheck source=platform.sh
# Needs lib/platform.sh; loaded here when the caller has not (an older
# bootstrap sources this file alone).
[[ $(type -t file_mode) == function ]] || source "${BASH_SOURCE[0]%/*}/platform.sh"
# Profiles: the DATA the engine works on, separate from the engine (ADR 0026).
#
# A profile layer is a directory with any of (format: ADR 0035):
#   identity/<id>.conf            identities (registry, git-config syntax)
#   ssh/hosts/<name>.conf.tmpl    optional SSH host templates (SSH_HOSTS)
#   ssh/keys.conf                 passphrase policy of non-identity keys
#   ssh/known_hosts.pinned        host keys of self-hosted forges
#   local.env.example             the local.env names this layer needs
#   agents/instructions.md        rules for AI agents (agents module)
#   agents/claude-settings.json   Claude Code settings to merge (agents module)
#   profile.conf                  [profile] schema = N; [workspace] root = ~/…;
#                                 [shell] enabled = true (schema 2)
#   zsh/env.d/*.zsh, zsh/rc.d/*.zsh, tmux/*.conf, git/*.gitconfig
#                                 your shell, tmux and git aliases (ADR 0040):
#                                 only from YOUR layer, the last one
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

# The profile format this engine reads (ADR 0035). A layer that declares a newer
# schema is refused: an older engine must not half-understand newer data.
# 2 adds [shell] (ADR 0040); a schema 1 profile is read as before.
PROFILE_SCHEMA=2

# git_config_file <file> <git config args…> — read one config file only: a
# broken global config (~/.gitconfig, a generated include) must not stop the
# install that would repair it.
git_config_file() { GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git config -f "$@"; }

# _profile_conf_check <layer dir> — profile.conf holds only what this engine knows.
_profile_conf_check() {
  local f=$1/profile.conf k v schema
  [[ -f $f ]] || return 0
  git_config_file "$f" --list >/dev/null 2>&1 || die "$f: invalid git-config syntax"
  schema=$(git_config_file "$f" --get profile.schema 2>/dev/null || echo 1)
  while IFS= read -r k; do
    case $k in
      profile.schema)
        v=$(git config -f "$f" --get profile.schema)
        [[ $v =~ ^[1-9][0-9]*$ ]] || die "$f: profile.schema must be a number, not '$v'"
        ((v <= PROFILE_SCHEMA)) || die "$f: profile schema $v needs a newer engine (this one reads schema $PROFILE_SCHEMA): git pull --ff-only in the engine"
        ;;
      workspace.root)
        v=$(git config -f "$f" --get workspace.root)
        valid_home_path "$v" || die "$f: workspace.root must be ~/… or absolute, without . or .., quotes or control characters"
        ;;
      shell.enabled)
        if [[ ! $schema =~ ^[0-9]+$ ]] || ((schema < 2)); then die "$f: [shell] needs [profile] schema = 2"; fi
        git_config_file "$f" --type=bool --get shell.enabled >/dev/null 2>&1 || die "$f: shell.enabled must be true or false"
        ;;
      *) die "$f: unknown setting '$k' (known: profile.schema, workspace.root, shell.enabled)" ;;
    esac
  done < <(git config -f "$f" --name-only --list 2>/dev/null)
  return 0
}

# profile_workspace_root — where identity directories go by default (the wizard):
# the last layer that sets workspace.root (your own layer comes last), else ~/Workspace.
profile_workspace_root() {
  # shellcheck disable=SC2088  # a literal "~/" path, as written in profile.conf
  local d root='~/Workspace' v dirs
  dirs=$(profile_dirs) || exit 1
  while IFS= read -r d; do
    [[ -f $d/profile.conf ]] || continue
    v=$(git config -f "$d/profile.conf" --get workspace.root 2>/dev/null) || continue
    root=$v
  done <<<"$dirs"
  printf '%s\n' "$root"
}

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
    owner=$(file_owner "$d")
    [[ $owner == "$EUID" || $owner == 0 || $EUID == 0 ]] || die "PROFILE_PATH: $d is owned by uid $owner, not by you or root"
    [[ $seen != *$'\n'"$d"$'\n'* ]] || die "PROFILE_PATH: $d is listed twice"
    _profile_conf_check "$d"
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

# profile_shell_files <dir> <extension> — the files a profile adds to shell,
# tmux or git config (ADR 0040): <dir>/*.<ext>, then <dir>/<os>/*.<ext>, from
# YOUR layer only — the last in PROFILE_PATH, owned by you, with [shell]
# enabled = true. They run in every shell: an organisation's layer (earlier
# in PROFILE_PATH) must not add them, so its files are ignored, with a warning.
profile_shell_files() {
  local sub=$1 ext=$2 dirs d last os f
  dirs=$(profile_dirs) || exit 1
  last=${dirs##*$'\n'}
  while IFS= read -r d; do
    [[ $d != "$last" && -d $d/$sub ]] || continue
    log_warn "$(profile_rel "$d")/$sub ignored: only your own layer, the last in PROFILE_PATH, may add shell code (ADR 0040)"
  done <<<"$dirs"
  [[ -d $last/$sub ]] || return 0
  if [[ $(git_config_file "$last/profile.conf" --type=bool --get shell.enabled 2>/dev/null) != true ]]; then
    log_warn "$(profile_rel "$last")/$sub ignored: add [shell] enabled = true (and schema = 2) to its profile.conf to use it"
    return 0
  fi
  _shell_owned "$last"
  _shell_dir "$last/$sub"
  os=$(platform_os)
  [[ ! -e $last/$sub/$os && ! -L $last/$sub/$os ]] || _shell_dir "$last/$sub/$os"
  for f in "$last/$sub"/*."$ext" "$last/$sub/$os"/*."$ext"; do
    [[ -e $f || -L $f ]] || continue
    valid_layer_file_name "${f##*/}" || die "$(profile_rel "$f"): a name of letters, digits, . _ - (starting with a letter or digit)"
    [[ -f $f && ! -L $f ]] || die "$(profile_rel "$f"): must be a regular file, not a link"
    _shell_owned "$f"
    quotable_path "$f" || die "$(profile_rel "$f"): its path may hold only letters, digits, space and / . _ + @ -"
    printf '%s\n' "$f"
  done
}

# _shell_dir <dir> — a directory of your layer itself: no link anywhere on the
# way (a link could bring in another layer's files), yours, not writable by all.
_shell_dir() {
  [[ $(cd -- "$1" 2>/dev/null && pwd -P) == "$1" ]] \
    || die "$(profile_rel "$1"): must be a directory of your layer, not a link to one (ADR 0040)"
  _shell_owned "$1"
}

# _shell_owned <path> — owned by you and not writable by everyone: it runs in
# every shell. (Group write is left to the system's convention: Ubuntu's
# per-user groups.)
_shell_owned() {
  local m
  [[ $(file_owner "$1") == "$EUID" ]] || die "$(profile_rel "$1"): shell code is read only from files you own (ADR 0040)"
  m=$(file_mode "$1")
  if ((8#$m & 8#002)); then die "$(profile_rel "$1"): writable by everyone — chmod o-w $(profile_rel "$1")"; fi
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
