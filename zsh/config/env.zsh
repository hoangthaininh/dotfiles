# ~/.config/zsh/env.zsh — read by EVERY zsh (scripts included), via the
# managed block in ~/.zshenv. Environment only: no output, no subprocesses.

# Ubuntu's /etc/zsh/zshrc runs compinit; rc.d/30-completion.zsh runs it once,
# cached. Without this, every interactive shell scans $fpath twice.
skip_global_compinit=1

# Unique entries: nested shells (tmux, subshells, IDE terminals) re-read this
# file; prepending again must move an entry to the front, not duplicate it.
# ~/.local/bin first (the gh wrapper), then Homebrew's on macOS (without a
# `brew shellenv` fork per shell). rc.zsh calls it again: on macOS a login
# shell's /etc/zprofile (path_helper) puts the system's directories first.
typeset -U path PATH
_dotfiles_path() {
  [[ -d /opt/homebrew/bin ]] && path=(/opt/homebrew/bin /opt/homebrew/sbin $path)
  path=("$HOME/.local/bin" $path)
  export PATH
}
_dotfiles_path

# Your profile's environment (zsh/env.d, ADR 0040), listed by ./install zsh.
[[ -r $HOME/.config/dotfiles/zsh/env.zsh ]] && source "$HOME/.config/dotfiles/zsh/env.zsh"
