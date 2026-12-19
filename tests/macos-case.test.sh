#!/usr/bin/env bash
# Facts about identity directories on a disk that ignores case (macOS APFS),
# measured, not assumed, for the decision in ADR 0045: what git's includeIf
# sees when a directory is reached with another case. macOS only; it prints
# what it finds and checks that the disk ignores case.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

if [[ $(uname -s) != Darwin ]]; then
  echo "macos-case: skipped (not macOS)"
  exit 0
fi
t_home
mkdir -p "$HOME/Workspace/Acme/repo"
[[ -d $HOME/workspace/acme/repo ]] || fail "this disk is case-sensitive: the facts below do not apply"
git -C "$HOME/Workspace/Acme/repo" init -q
printf '[user]\n\temail = exact@test.invalid\n' >"$HOME/exact.inc"
printf '[user]\n\temail = icase@test.invalid\n' >"$HOME/icase.inc"
fact() { # fact <how the directory is reached> <includeIf condition>
  local cfg=$HOME/.gitconfig got
  printf '[includeIf "%s"]\n\tpath = %s\n' "$2" "$3" >"$cfg"
  got=$(cd "$1" && git config user.email 2>/dev/null || echo "(none)")
  printf 'FACT  cd %-40s %-40s → %s\n' "${1#"$HOME"/}" "$2" "$got"
}
for dir in "$HOME/Workspace/Acme/repo" "$HOME/workspace/acme/repo" "$HOME/WORKSPACE/ACME/repo"; do
  fact "$dir" "gitdir:~/Workspace/Acme/" "$HOME/exact.inc"
  fact "$dir" "gitdir/i:~/Workspace/Acme/" "$HOME/icase.inc"
  fact "$dir" "gitdir:~/workspace/acme/" "$HOME/exact.inc"
done
printf 'FACT  pwd -P from ~/workspace/acme/repo: %s\n' "$(cd "$HOME/workspace/acme/repo" && pwd -P)"
printf 'FACT  git rev-parse --show-toplevel there: %s\n' "$(cd "$HOME/workspace/acme/repo" && git rev-parse --show-toplevel)"
# How this OpenSSH reads `Match !tagged` without a tag (ADR 0046).
printf 'Match host x.test !tagged *\n  User star\nMatch host x.test !tagged ?*\n  Port 2222\n' >"$HOME/tagcfg"
printf 'FACT  %s, no tag: !tagged * → user %s; !tagged ?* → port %s\n' "$(ssh -V 2>&1 | cut -d, -f1)" \
  "$(ssh -F "$HOME/tagcfg" -G x.test 2>/dev/null | awk '$1=="user"{print $2}')" "$(ssh -F "$HOME/tagcfg" -G x.test 2>/dev/null | awk '$1=="port"{print $2}')"

# What ssh -G reports for the Keychain options (the doctor reads them there).
printf 'Host *\n  IgnoreUnknown UseKeychain\n  UseKeychain yes\n  AddKeysToAgent yes\n' >"$HOME/kccfg"
printf 'FACT  ssh -G with UseKeychain yes, AddKeysToAgent yes: %s\n' "$(ssh -F "$HOME/kccfg" -G x.test 2>&1 | grep -iE '^(usekeychain|addkeystoagent) ' | paste -sd';' -)"

# The gh wrapper (bin/gh-identity) finds the directory's account however its
# case was typed (pwd keeps the typed case; ADR 0045).
mkdir -p "$HOME/.config/dotfiles" "$HOME/bin"
printf '%s\tacme\tacme-login\n' "$HOME/Workspace/Acme" >"$HOME/.config/dotfiles/identities.tsv"
printf '#!/bin/sh\nexit 0\n' >"$HOME/bin/gh" && chmod +x "$HOME/bin/gh"
out=$(cd "$HOME/workspace/acme" && PATH="$HOME/bin:$PATH" DOTFILES_GH_EXPLAIN=1 "$REPO/bin/gh-identity" repo clone x 2>&1) || true
assert_contains "$out" "account: acme-login" "gh-identity: the account of ~/Workspace/Acme from ~/workspace/acme"
echo "macos-case: ok (facts above)"
