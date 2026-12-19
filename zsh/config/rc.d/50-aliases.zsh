# Aliases. Standard commands keep their standard behaviour (ls, cat, cd):
# pasted commands and muscle memory from other machines must still work.
alias grep='grep --color=auto'
if [[ $OSTYPE == darwin* ]]; then alias ls='ls -G'; else alias ls='ls --color=auto'; fi # BSD ls on macOS

if (($+commands[eza])); then
  alias ll='eza -lah --group-directories-first --git --icons=auto --time-style=long-iso'
  alias la='eza -a --group-directories-first --icons=auto'
  alias lt='eza --tree --level=2 --git-ignore --icons=auto'
else
  alias ll='ls -lah'
  alias la='ls -A'
fi

# Ubuntu ships bat as `batcat`; the zsh module links ~/.local/bin/bat to it.
if (($+commands[bat])); then
  export MANPAGER="sh -c 'col -bx | bat -l man -p'" MANROFFOPT=-c
fi

# tmux module: `tp [dir]` opens or returns to the directory's tmux session.
(($+commands[tmux-project])) && alias tp=tmux-project
