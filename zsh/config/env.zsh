# ~/.config/zsh/env.zsh — read by EVERY zsh (scripts included), via the
# managed block in ~/.zshenv. Environment only: no output, no subprocesses.

# Ubuntu's /etc/zsh/zshrc runs compinit; rc.d/30-completion.zsh runs it once,
# cached. Without this, every interactive shell scans $fpath twice.
skip_global_compinit=1

# Unique entries: nested shells (tmux, subshells, IDE terminals) re-read this
# file; prepending again must move an entry to the front, not duplicate it.
typeset -U path PATH
path=("$HOME/.local/bin" $path)
export PATH

# Your profile's environment (zsh/env.d, ADR 0040), listed by ./install zsh.
[[ -r $HOME/.config/dotfiles/zsh/env.zsh ]] && source "$HOME/.config/dotfiles/zsh/env.zsh"
