# Completion: compinit exactly once (env.zsh disables Ubuntu's global call),
# with a full $fpath scan and security audit at most once a day; other shells
# trust the cached dump (-C). Insecure directories are skipped (-i); `./doctor`
# reports them via compaudit.
zmodload zsh/complist
autoload -Uz compinit
# The engine's own completions (dotfiles, tmux-project / tp, age-env).
_dotfiles_comps=${${(%):-%x}:A:h:h}/completions
fpath=($_dotfiles_comps $fpath)
() {
  local cache=${XDG_CACHE_HOME:-$HOME/.cache}/zsh
  local dump=$cache/zcompdump-$ZSH_VERSION
  local comps=$1
  local -a fresh newer
  [[ -d $cache ]] || mkdir -p "$cache" 2>/dev/null
  if [[ ! -w $cache ]]; then
    # Unwritable cache (e.g. created by root): no dump, so no errors at every
    # start; slower, and ./doctor zsh reports it.
    compinit -i -D
    return
  fi
  fresh=($dump(Nmh-24))
  # A completion added or updated since the dump: rebuild it now, not tomorrow.
  newer=($comps/*(N-.e:'[[ $REPLY -nt $dump ]]':))
  [[ $comps -nt $dump ]] || ((${#newer})) && fresh=()
  if ((${#fresh})); then
    compinit -C -i -d "$dump"
  else
    compinit -i -d "$dump"
    touch "$dump"
  fi
  [[ -s $dump && (! -s $dump.zwc || $dump -nt $dump.zwc) ]] && zcompile "$dump"
  zstyle ':completion:*' cache-path "$cache/compcache"
} "$_dotfiles_comps"
unset _dotfiles_comps

(($+commands[dircolors])) && eval "$(dircolors -b)"
zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*' 'l:|=* r:|=*'
zstyle ':completion:*' list-colors ${(s.:.)LS_COLORS}
zstyle ':completion:*' group-name ''
zstyle ':completion:*:descriptions' format '%F{yellow}-- %d --%f'
zstyle ':completion:*' squeeze-slashes true
zstyle ':completion:*' use-cache on
zstyle ':completion:*' rehash true   # see binaries installed after the shell started
