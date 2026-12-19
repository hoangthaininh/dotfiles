# ~/.config/zsh/rc.zsh — interactive shells, via the managed block in ~/.zshrc.
# Loads rc.d/*.zsh in name order, then your profile's zsh/rc.d (ADR 0040).
# Machine-local lines live in ~/.zshrc, BELOW the block, and therefore run
# after everything here except the ZLE plugins (rc.d/90-plugins.zsh defers
# them to the first prompt). So: engine, then profile, then this machine.

autoload -Uz add-zsh-hook
# After /etc/zprofile: macOS's path_helper reorders PATH in login shells.
(($+functions[_dotfiles_path])) && _dotfiles_path

() {
  local f
  for f in ${${(%):-%x}:A:h}/rc.d/*.zsh(N); do
    source "$f"
  done
}
[[ -r $HOME/.config/dotfiles/zsh/rc.zsh ]] && source "$HOME/.config/dotfiles/zsh/rc.zsh"
