# Node via nvm, WITHOUT sourcing nvm.sh at startup (it costs ~140 ms).
#
# The Node version is a function of the current directory: the nearest
# .nvmrc / .node-version above it, otherwise nvm's `default` alias. Its bin
# directory is put on PATH directly — no nvm code runs — at startup and on
# every cd. A manual `nvm use` therefore lasts until the next cd.
# The `nvm` command itself loads on first use.

export NVM_DIR=${NVM_DIR:-$HOME/.nvm}
[[ -s $NVM_DIR/nvm.sh ]] || return 0

# The helpers below return in $REPLY, not on stdout: $(…) would fork a
# subshell, and the hook runs on every cd.

# _dotfiles_node_resolve <spec> — REPLY = the installed bin dir for a version
# or alias (22, 22.12, v22.12.0, node, lts/*, lts/jod, default, …); fail if none.
_dotfiles_node_resolve() {
  emulate -L zsh
  local spec=${1#v} hops=0
  local -a found
  REPLY=
  # Aliases are files under $NVM_DIR/alias: default → lts/* → lts/jod → v22.x.y
  while [[ $spec != *..* && -f $NVM_DIR/alias/$spec ]] && ((hops++ < 5)); do
    spec=${$(<"$NVM_DIR/alias/$spec")#v}
  done
  case $spec in
    node | stable) found=("$NVM_DIR"/versions/node/v<->.<->.<->(N/nOn)) ;;
    <->.<->.<->) found=("$NVM_DIR"/versions/node/v$spec(N/)) ;;
    <-> | <->.<->) found=("$NVM_DIR"/versions/node/v$spec.<->*(N/nOn)) ;;
  esac
  ((${#found})) && [[ -x $found[1]/bin/node ]] || return 1
  REPLY=$found[1]/bin
}

# _dotfiles_node_spec_file — REPLY = the nearest .nvmrc / .node-version above $PWD.
_dotfiles_node_spec_file() {
  emulate -L zsh
  local d=$PWD f
  REPLY=
  while :; do
    for f in "$d/.nvmrc" "$d/.node-version"; do
      [[ -r $f ]] && { REPLY=$f; return 0; }
    done
    [[ $d == / ]] && return 1
    d=${d:h}
  done
}

_dotfiles_node_auto() {
  emulate -L zsh
  local REPLY # the helpers' result; the caller's $REPLY stays untouched
  local f spec bin
  local -a lines
  if _dotfiles_node_spec_file; then
    f=$REPLY
    # First line that is not empty or a comment; trailing comments and
    # whitespace removed. An empty file means "no pin": the default applies.
    lines=(${(f)"$(<"$f")"})
    lines=(${lines%%\#*})
    lines=(${lines//[[:space:]]/})
    lines=(${lines:#})
    spec=$lines[1]
    if [[ -n $spec ]]; then
      if _dotfiles_node_resolve "$spec"; then
        bin=$REPLY
      elif [[ $f != "${_dotfiles_node_warned:-}" ]]; then
        print -u2 "node: '$spec' from ${f/#$HOME/~} is not installed — run: nvm install"
        typeset -g _dotfiles_node_warned=$f
      fi
    fi
  fi
  [[ -n $bin ]] || { _dotfiles_node_resolve default && bin=$REPLY; }
  # Replace whatever nvm Node is on PATH (or none) with the resolved one.
  path=(${path:#$NVM_DIR/versions/node/*/bin})
  [[ -n $bin ]] && path=("$bin" $path)
  return 0
}

nvm() {
  unfunction nvm
  source "$NVM_DIR/nvm.sh" --no-use
  nvm "$@"
}

add-zsh-hook chpwd _dotfiles_node_auto
_dotfiles_node_auto
