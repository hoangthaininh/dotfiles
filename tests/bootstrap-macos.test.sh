#!/usr/bin/env bash
# The bootstrap on macOS (ADR 0043), run as a person would: piped, under
# macOS's own bash 3.2, which must hand over to bash 5 (Homebrew) through a
# copy of its own functions. A dry run: nothing is installed. macOS only.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

if [[ $(uname -s) != Darwin ]]; then
  echo "bootstrap-macos: skipped (not macOS)"
  exit 0
fi
[[ ${BASH_VERSINFO[0]} -ge 5 ]] || fail "the tests run under bash 5"
/bin/bash -c '((BASH_VERSINFO[0] < 5))' || fail "test setup: /bin/bash should be macOS's bash 3.2"
t_home
# Without the opt-in: refused at once, by bash 3.2 itself.
out=$(DOTFILES_EXPERIMENTAL_MACOS='' /bin/bash <(cat "$REPO/bootstrap") --dry-run --yes --no-sudo --profile example --dir "$HOME/engine" 2>&1) && fail "macOS ran without the opt-in"
assert_contains "$out" "macOS support is experimental" "no opt-in: refused"
# --help under bash 3.2 prints the help, the header itself, and installs nothing.
out=$(DOTFILES_EXPERIMENTAL_MACOS=1 /bin/bash <(cat "$REPO/bootstrap") --help 2>&1) || fail "--help failed under bash 3.2: $out"
assert_eq "$out" "$(awk 'NR > 1 && !/^#/ { exit } NR > 1 && !/^# shellcheck / { sub(/^# ?/, ""); print }' "$REPO/bootstrap")" "--help under bash 3.2 is the header"
# With it: bash 3.2 hands over to bash 5, which prints the plan.
out=$(DOTFILES_EXPERIMENTAL_MACOS=1 /bin/bash <(cat "$REPO/bootstrap") --dry-run --yes --no-sudo --profile example --dir "$HOME/engine" 2>&1) \
  || fail "the piped bootstrap failed under bash 3.2: $out"
assert_contains "$out" "dotfiles bootstrap — engine in $HOME/engine" "bash 3.2 handed over to bash 5"
assert_contains "$out" "machine: desktop (macOS)" "a Mac is a desktop"
assert_contains "$out" "macOS: experimental (ADR 0043)" "the experiment says so"
[[ ! -e $HOME/engine ]] || fail "a dry run created the engine"
# The engine under macOS's bash 3.2 (Homebrew's not first on PATH): a clear
# message, from every entry point, not a parse error.
for e in install doctor restore bin/dotfiles bin/git-ssh-doctor; do
  out=$(/bin/bash "$REPO/$e" --help 2>&1) && fail "$e ran under bash 3.2"
  assert_contains "$out" "needs bash 5 or later" "$e under bash 3.2: said so"
done
# The packages a Mac gets are Homebrew's names.
deps=$("$REPO/install" --deps)
[[ " $deps " == *" fd "* && " $deps " != *" fd-find "* && " $deps " != *" systemd "* ]] || fail "install --deps on macOS: $deps"
echo "bootstrap-macos: ok"
