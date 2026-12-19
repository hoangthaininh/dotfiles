# ZLE plugins (apt packages, no plugin manager), loaded at the FIRST PROMPT:
# after the whole ~/.zshrc, including lines installers append below the
# managed block. zsh-syntax-highlighting wraps every widget that exists when
# it loads, so it must load last.
# key: Right / End — accept the grey suggestion (zsh-autosuggestions)
ZSH_AUTOSUGGEST_STRATEGY=(history completion)
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=200
ZSH_AUTOSUGGEST_MANUAL_REBIND=1  # loaded last: no need to re-wrap widgets at every prompt

_dotfiles_load_plugins() {
  add-zsh-hook -d precmd _dotfiles_load_plugins
  local p d
  # The distribution's packages, or Homebrew's (macOS); the first found.
  for p in zsh-autosuggestions zsh-syntax-highlighting; do
    for d in /usr/share /opt/homebrew/share; do
      [[ -r $d/$p/$p.zsh ]] && { source "$d/$p/$p.zsh"; break; }
    done
  done
  (($+functions[_zsh_autosuggest_start])) && _zsh_autosuggest_start
  return 0
}
add-zsh-hook precmd _dotfiles_load_plugins
