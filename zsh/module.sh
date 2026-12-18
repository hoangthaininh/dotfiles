# shellcheck shell=bash
# shellcheck disable=SC2016  # zsh code in single quotes is expanded by zsh, not here
# shellcheck disable=SC2088  # messages print literal "~/…" paths on purpose
# Module: zsh — layered configuration. See docs/zsh.md and docs/adr/0014.
#
#   ~/.config/zsh/      → symlink to zsh/config (env.zsh, rc.zsh, rc.d/)
#   ~/.zshenv, ~/.zshrc   machine-local layer: a managed block at the top
#                         sources the config above; everything below it
#                         (including what installers append) stays local
#   ~/.local/bin/{fd,bat} upstream names for Ubuntu's fdfind / batcat

# shellcheck disable=SC2034  # read by ./install --list
MODULE_DESC="Zsh: layered config, lazy nvm, fzf/zoxide/direnv/eza/bat, deferred ZLE plugins"
# shellcheck disable=SC2034  # read by ./install --list
MODULE_DEPS=(zsh zsh-autosuggestions zsh-syntax-highlighting fzf zoxide direnv eza bat fd-find)

ZSH_BLOCK_BEGIN='# >>> dotfiles: managed block, edit the repo instead (./install zsh) >>>'
ZSH_BLOCK_END='# <<< dotfiles <<<'
# Ubuntu renames these binaries; the upstream names are what fzf, scripts and
# docs expect. name:target
ZSH_SHIMS=(fd:/usr/bin/fdfind bat:/usr/bin/batcat)

# _zsh_block <env|rc> — print the managed block for ~/.zsh<kind>.
_zsh_block() {
  local file=$1.zsh
  printf '%s\n' "$ZSH_BLOCK_BEGIN"
  if [[ $1 == env ]]; then
    printf '[[ -r $HOME/.config/zsh/%s ]] && source "$HOME/.config/zsh/%s"\n' "$file" "$file"
  else
    printf 'if [[ -r $HOME/.config/zsh/%s ]]; then source "$HOME/.config/zsh/%s"\n' "$file" "$file"
    printf 'else print -u2 "dotfiles: ~/.config/zsh/%s is missing; run ./install zsh"; fi\n' "$file"
  fi
  printf '%s\n' "$ZSH_BLOCK_END"
}

module_install() {
  local tmp kind dst pair name target shim
  link "$DOTFILES/zsh/config" "$HOME/.config/zsh"

  tmp=$(mktemp -d)
  printf '%s\n' '# Machine-local settings for THIS machine (not tracked by dotfiles).' \
    '# Installers append here too. Shared settings belong in the dotfiles repo.' >"$tmp/seed"
  for kind in env rc; do
    dst=$HOME/.zsh$kind
    _zsh_block "$kind" >"$tmp/$kind"
    if [[ -f $dst ]] && ! grep -qxF "$ZSH_BLOCK_BEGIN" "$dst"; then
      log_warn "$(tildify "$dst") predates dotfiles: its content is kept BELOW the managed block;" \
        "remove what the zsh module now provides (see docs/zsh.md#migrate-an-existing-zshrc)"
    fi
    put_block "$tmp/$kind" "$tmp/seed" "$dst" 644
  done
  rm -rf "$tmp"

  for pair in "${ZSH_SHIMS[@]}"; do
    name=${pair%%:*} target=${pair#*:} shim=$HOME/.local/bin/$name
    if [[ -x $target && ! -x /usr/bin/$name ]]; then
      link "$target" "$shim"
    elif [[ -L $shim && $(readlink "$shim") == "$target" ]]; then
      remove_file "$shim" # package removed, or now ships the upstream name
    fi
  done
}

# Run zsh as a fresh terminal would: clean environment, this $HOME. stdin is
# NOT the terminal: an interactive zsh on a tty takes over the terminal's
# foreground process group, and the doctor (a job of the user's shell) is then
# stopped by SIGTTIN on its next terminal read.
_zsh() {
  env -i HOME="$HOME" USER="${USER:-$(id -un)}" LANG=C.UTF-8 TERM=xterm-256color \
    PATH=/usr/local/bin:/usr/bin:/bin zsh "$@" </dev/null
}

module_doctor() {
  # shellcheck source=../lib/check.sh
  source "$DOTFILES/lib/check.sh"
  local f err out ms t0 i budget=${ZSH_STARTUP_BUDGET_MS:-150} cfg=$HOME/.config/zsh
  local -a times=() missing=()

  sec "zsh: files"
  for f in "$HOME/.zshenv" "$HOME/.zshrc"; do
    if [[ $(head -n1 "$f" 2>/dev/null) == "$ZSH_BLOCK_BEGIN" ]]; then
      pass "$(tildify "$f") starts with the managed block"
    else
      fail "$(tildify "$f") does not start with the managed block — run ./install zsh"
    fi
  done
  err=$(for f in "$cfg"/env.zsh "$cfg"/rc.zsh "$cfg"/rc.d/*.zsh; do zsh -n "$f" 2>&1; done)
  if [[ -z $err ]]; then pass "managed files parse (zsh -n)"; else fail "syntax: $err"; fi

  sec "zsh: interactive startup"
  err=$(_zsh -i -c exit 2>&1 >/dev/null)
  if [[ -z $err ]]; then pass "starts silently, no errors"; else fail "startup prints: ${err//$'\n'/ | }"; fi
  # Count the compinit calls a real startup makes (xtrace: "+file:line> compinit …").
  out=$(_zsh -x -i -c exit 2>&1 | grep -cE '^\+[^>]*> compinit( |$)')
  if [[ $out == 1 ]]; then pass "compinit runs once per startup"; else fail "compinit runs $out times per startup (each costs a full \$fpath scan) — remove extra calls from ~/.zshrc"; fi
  f=${XDG_CACHE_HOME:-$HOME/.cache}/zsh
  if [[ ! -e $f || -w $f ]] && [[ -w ${f%/*} || -w $f ]]; then pass "zsh cache is writable ($(tildify "$f"))"; else fail "$(tildify "$f") is not writable: no completion dump, no cached tool init — sudo chown -R $(id -un): ~/.cache"; fi
  out=$(_zsh -i -c 'zsh -i -c "print -l -- \$path"' 2>/dev/null)
  if [[ -z $(sort <<<"$out" | uniq -d) ]]; then pass "PATH has no duplicates (nested shell)"; else fail "duplicate PATH entries: $(sort <<<"$out" | uniq -d | tr '\n' ' ')"; fi
  # Local lines may prepend their own directories; ~/.local/bin must still
  # shadow the system ones.
  if awk -v u="$HOME/.local/bin" '$0==u{print "ok";exit} $0~/^\/(usr\/(local\/)?)?s?bin$/{exit}' <<<"$out" | grep -q ok; then
    pass "~/.local/bin precedes the system directories in PATH"
  else
    fail "~/.local/bin does not precede /usr/bin in PATH"
  fi
  out=$(_zsh -i -c 'compaudit' 2>&1)
  if [[ -z $out ]]; then pass "completion directories are secure (compaudit)"; else fail "compaudit: ${out//$'\n'/ | }"; fi
  if [[ -f $HOME/.zsh_history ]]; then
    if [[ $(stat -c %a "$HOME/.zsh_history") == 600 ]]; then pass "~/.zsh_history is 600"; else fail "~/.zsh_history is $(stat -c %a "$HOME/.zsh_history") — chmod 600 ~/.zsh_history"; fi
  else
    fail "~/.zsh_history was not created by an interactive shell"
  fi

  for i in 1 2 3 4 5; do
    t0=$EPOCHREALTIME
    _zsh -i -c exit >/dev/null 2>&1
    times+=($((${EPOCHREALTIME/./} / 1000 - ${t0/./} / 1000)))
  done
  ms=$(printf '%s\n' "${times[@]}" | sort -n | sed -n 3p)
  if ((ms <= budget)); then pass "startup ${ms} ms (median of 5, budget ${budget} ms)"; else warn "startup ${ms} ms exceeds the ${budget} ms budget — profile: zsh -i -c 'zmodload zsh/zprof; source ~/.zshrc; zprof'"; fi

  sec "zsh: machine"
  if [[ -z ${DOCTOR_SKIP_LOGIN_SHELL:-} ]]; then
    f=$(getent passwd "$(id -un)" | cut -d: -f7)
    if [[ ${f##*/} == zsh ]]; then pass "login shell is $f"; else warn "login shell is $f — chsh -s /usr/bin/zsh"; fi
  fi
  if [[ -z ${DOCTOR_SKIP_DEPS:-} ]]; then
    for f in zsh:zsh fzf:fzf zoxide:zoxide direnv:direnv eza:eza batcat:bat fdfind:fd-find; do
      command -v "${f%%:*}" >/dev/null || missing+=("${f#*:}")
    done
    for f in zsh-autosuggestions zsh-syntax-highlighting; do
      [[ -r /usr/share/$f/$f.zsh ]] || missing+=("$f")
    done
    if ((${#missing[@]} == 0)); then pass "all packages installed"; else warn "missing packages: sudo apt install ${missing[*]}"; fi
  fi
  check_result
}
