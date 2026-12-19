# Key bindings: Emacs style. A comment beginning with "key:" names a binding
# and what it does, for docs/reference.md (tools/gen-reference); every
# bindkey below has one (tests/reference.test.sh).
bindkey -e

autoload -Uz up-line-or-beginning-search down-line-or-beginning-search edit-command-line
zle -N up-line-or-beginning-search
zle -N down-line-or-beginning-search
zle -N edit-command-line

# key: Up / Down — previous / next command that starts with what is typed
# Up/Down search history by what is already typed. Bind BOTH sequences:
# Ubuntu's /etc/zsh/zshrc switches the terminal to application mode, where
# the arrows send terminfo's kcuu1/kcud1 (\eOA, \eOB), not \e[A / \e[B.
() {
  local k
  for k in '^[[A' '^[OA' ${terminfo[kcuu1]}; do bindkey "$k" up-line-or-beginning-search; done
  for k in '^[[B' '^[OB' ${terminfo[kcud1]}; do bindkey "$k" down-line-or-beginning-search; done
}

bindkey '^[[1;5C' forward-word        # key: Ctrl-Right — next word (stops at / . - =)
bindkey '^[[1;5D' backward-word       # key: Ctrl-Left — previous word
bindkey '^[[3;5~' kill-word           # key: Ctrl-Delete — delete the next word
bindkey '^H' backward-kill-word       # key: Ctrl-Backspace — delete the previous word (VTE sends ^H)
bindkey '^X^E' edit-command-line      # key: Ctrl-X Ctrl-E — edit the command in $EDITOR
bindkey '^[[Z' reverse-menu-complete  # key: Shift-Tab — previous completion in the menu

# Word motions stop at / . - = (path and option segments).
WORDCHARS=${WORDCHARS//[\/.=-]/}
