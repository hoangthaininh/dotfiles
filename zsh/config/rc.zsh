# ~/.config/zsh/rc.zsh — interactive shells, via the managed block in ~/.zshrc.
# Loads rc.d/*.zsh in name order. Machine-local lines live in ~/.zshrc, BELOW
# the block, and therefore run after everything here except the ZLE plugins
# (rc.d/90-plugins.zsh defers them to the first prompt).

autoload -Uz add-zsh-hook

() {
  local f
  for f in ${${(%):-%x}:A:h}/rc.d/*.zsh(N); do
    source "$f"
  done
}
