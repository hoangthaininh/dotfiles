# shellcheck shell=bash
# Module: git — global defaults, SSH commit signing, fail-closed identity.
# Identities themselves come from the identity module. See docs/adr/0004.

# shellcheck disable=SC2034  # read by ./install --list
MODULE_DESC="Git: defaults, SSH commit signing, fail-closed identity, delta as the pager"
# shellcheck disable=SC2034  # read by ./install --list
MODULE_DEPS=(git git-delta)

module_install() {
  local local_cfg=$HOME/.gitconfig tmp
  # Static files: symlinked, so edits in the repo apply immediately.
  link "$DOTFILES/git/config" "$HOME/.config/git/config"
  link "$DOTFILES/git/ignore" "$HOME/.config/git/ignore"
  _git_delta

  # ~/.gitconfig is the machine-local layer and is NEVER tracked. It must
  # exist: without it `git config --global` (and tools such as
  # `gh auth setup-git`) would write straight into the tracked file above.
  tmp=$(mktemp)
  cat >"$tmp" <<'EOF'
# Machine-local git config — NOT tracked by dotfiles.
# `git config --global ...` writes here. It is read after ~/.config/git/config,
# so anything set here wins. Never set user.email here: identities are per
# directory (see dotfiles docs/ssh-git.md).
EOF
  put_file_if_missing "$tmp" "$local_cfg" 644
  rm -f "$tmp"
  if [[ -f $local_cfg ]] && git config -f "$local_cfg" --get user.email >/dev/null 2>&1; then
    # shellcheck disable=SC2088  # literal "~" in a message
    log_warn "~/.gitconfig sets user.email — this defeats the fail-closed identity; remove it"
  fi
}

# delta is the pager only while it is installed: the include in git/config
# points at a link that exists only then (ADR 0019).
_git_delta() {
  local dst=$HOME/.config/git/delta.gitconfig src=$DOTFILES/git/delta.gitconfig
  if command -v delta >/dev/null; then
    link "$src" "$dst"
  elif [[ -L $dst && $(readlink "$dst") == "$src" ]]; then
    remove_file "$dst" # git-delta was uninstalled
  fi
}

module_doctor() {
  # shellcheck source=../lib/check.sh
  source "$DOTFILES/lib/check.sh"
  local tmp n_in n_out pager err
  sec "git: pager (delta)"
  tmp=$(mktemp -d)
  mkdir -p "$tmp/norepo"
  pager=$(GIT_CEILING_DIRECTORIES=$tmp git -C "$tmp/norepo" config --includes --get core.pager 2>/dev/null)
  if ! command -v delta >/dev/null; then
    if [[ $pager == delta* ]]; then
      fail "core.pager is delta but delta is not installed — every paged git command breaks; run ./install git"
    elif [[ -z ${DOCTOR_SKIP_DEPS:-} ]]; then
      warn "delta not installed: diffs page through plain less — sudo apt install git-delta, then ./install git"
    else
      info "delta not installed — skipped"
    fi
  else
    if [[ $pager == delta ]]; then pass "git pages through delta"; else fail "delta is installed but core.pager is '${pager:-unset}' — run ./install git"; fi
    # delta reads its settings from git config; a bad value is reported on stderr.
    if err=$(cd "$tmp/norepo" && GIT_CEILING_DIRECTORIES=$tmp delta --show-config 2>&1 >/dev/null) && [[ -z $err ]]; then
      pass "delta accepts the configuration"
    else
      fail "delta rejects the configuration: ${err//$'\n'/ | }"
    fi
    # `git add -p` rejects a diffFilter that changes the number of lines.
    git init -q "$tmp/r"
    printf 'a\nb\nc\n' >"$tmp/r/f"
    git -C "$tmp/r" add f
    printf 'a\nB\nc\nd\n' >"$tmp/r/f"
    n_in=$(git -C "$tmp/r" diff --color=always | wc -l)
    # The filter is a shell command, run the way git runs it.
    n_out=$(git -C "$tmp/r" diff --color=always \
      | sh -c "$(GIT_CEILING_DIRECTORIES=$tmp git -C "$tmp/norepo" config --includes --get interactive.diffFilter)" | wc -l)
    if [[ $n_in == "$n_out" && $n_in -gt 0 ]]; then
      pass "git add -p filter keeps one line per diff line ($n_in)"
    else
      fail "interactive.diffFilter turns $n_in diff lines into $n_out — git add -p would refuse it"
    fi
  fi
  rm -rf "$tmp"
  check_result
}
