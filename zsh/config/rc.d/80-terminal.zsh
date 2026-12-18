# Terminal integration.

# VTE terminals (Ptyxis, GNOME Terminal): report the working directory
# (OSC 7) so new tabs and splits open in it. The script supports zsh, but
# zsh never reads /etc/profile.d, where Ubuntu installs it.
[[ -n ${VTE_VERSION:-} && -r /etc/profile.d/vte-2.91.sh ]] && source /etc/profile.d/vte-2.91.sh

# Window/tab title: the directory at the prompt, the command while it runs.
_dotfiles_title_precmd() { print -Pn '\e]2;%~\a'; }
_dotfiles_title_preexec() { print -rn -- $'\e]2;'"${(V)1[1,80]}"$'\a'; }
if [[ $TERM != (dumb|linux) ]]; then
  add-zsh-hook precmd _dotfiles_title_precmd
  add-zsh-hook preexec _dotfiles_title_preexec
fi

# Unknown command: suggest the apt package that provides it (Ubuntu).
[[ -r /etc/zsh_command_not_found ]] && source /etc/zsh_command_not_found
