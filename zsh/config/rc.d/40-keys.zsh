# Key bindings: Emacs style.
bindkey -e

autoload -Uz up-line-or-beginning-search down-line-or-beginning-search edit-command-line
zle -N up-line-or-beginning-search
zle -N down-line-or-beginning-search
zle -N edit-command-line

# Up/Down search history by what is already typed. Bind BOTH sequences:
# Ubuntu's /etc/zsh/zshrc switches the terminal to application mode, where
# the arrows send terminfo's kcuu1/kcud1 (\eOA, \eOB), not \e[A / \e[B.
() {
  local k
  for k in '^[[A' '^[OA' ${terminfo[kcuu1]}; do bindkey "$k" up-line-or-beginning-search; done
  for k in '^[[B' '^[OB' ${terminfo[kcud1]}; do bindkey "$k" down-line-or-beginning-search; done
}

bindkey '^[[1;5C' forward-word        # Ctrl-Right
bindkey '^[[1;5D' backward-word       # Ctrl-Left
bindkey '^[[3;5~' kill-word           # Ctrl-Delete
bindkey '^H' backward-kill-word       # Ctrl-Backspace (VTE sends ^H)
bindkey '^X^E' edit-command-line      # edit the command in $EDITOR
bindkey '^[[Z' reverse-menu-complete  # Shift-Tab

# Word motions stop at / . - = (path and option segments).
WORDCHARS=${WORDCHARS//[\/.=-]/}
