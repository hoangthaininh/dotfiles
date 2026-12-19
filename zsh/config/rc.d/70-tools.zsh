# CLI tools, each only if installed (the shell works before `apt install`).
# Their init scripts are cached: a fork per tool per shell adds up, and the
# output only changes when the binary does.

# _dotfiles_source_cached <command> <args...> — source `<command> <args>`'s output,
# regenerated when the binary is newer than the cache.
_dotfiles_source_cached() {
  local bin=$commands[$1]
  local cache=${XDG_CACHE_HOME:-$HOME/.cache}/zsh/init/${(j:_:)${@//[^A-Za-z0-9_-]/_}}.zsh
  [[ -n $bin ]] || return 0
  [[ -d ${cache:h} ]] || mkdir -p "${cache:h}" 2>/dev/null
  if [[ ! -w ${cache:h} ]]; then
    source <("$@" 2>/dev/null) # unwritable cache: uncached, silent (./doctor reports it)
    return
  fi
  if [[ ! -s $cache || $bin -nt $cache ]]; then
    if ! "$@" >|"$cache.$$" 2>/dev/null; then
      rm -f "$cache.$$"
      return 1
    fi
    mv -f "$cache.$$" "$cache"
  fi
  source "$cache"
}

# fzf: Ctrl-R history, Ctrl-T files, Alt-C directories, `**<Tab>` completion.
# key: Ctrl-R — search the history (fzf)
# key: Ctrl-T — insert a file path (fzf, with a preview)
# key: Alt-C — go to a directory below this one (fzf)
# key: **Tab — complete a path with fzf, e.g. `vim **` then Tab
# Key bindings need a terminal; without one (zsh -i from scripts, editors'
# environment probes) fzf's script fails to restore the zle option.
if (($+commands[fzf])) && [[ -t 0 ]]; then
  export FZF_DEFAULT_OPTS='--height=40% --layout=reverse --border --info=inline'
  if (($+commands[fd])); then
    export FZF_DEFAULT_COMMAND='fd --type f --hidden --follow --exclude .git'
    export FZF_CTRL_T_COMMAND=$FZF_DEFAULT_COMMAND
    export FZF_ALT_C_COMMAND='fd --type d --hidden --follow --exclude .git'
  fi
  (($+commands[bat])) \
    && export FZF_CTRL_T_OPTS="--preview 'bat --color=always --style=numbers --line-range=:300 {}'"
  _dotfiles_source_cached fzf --zsh
fi

# zoxide: `z <part of a path>` jumps to the best match, `zi` picks with fzf.
_dotfiles_source_cached zoxide init zsh

# direnv: per-directory environment from an allowed .envrc.
_dotfiles_source_cached direnv hook zsh

# Prompt (config: ~/.config/starship.toml, from the starship module).
_dotfiles_source_cached starship init zsh --print-full-init

unfunction _dotfiles_source_cached
