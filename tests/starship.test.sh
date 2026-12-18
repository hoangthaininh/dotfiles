#!/usr/bin/env bash
# starship module: the prompt renders in any font and shows the git identity
# that the identity module resolves for the current directory.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

cfg=$REPO/starship/starship.toml
# Nerd Font icons live in Unicode private-use areas; they render as boxes elsewhere.
# UTF-8 locale: in C (CI containers) grep -P cannot express these code points,
# errors out, and the check used to pass without running.
if LC_ALL=C.UTF-8 grep -nP '[\x{E000}-\x{F8FF}\x{F0000}-\x{FFFFD}\x{100000}-\x{10FFFD}]' "$cfg"; then
  fail "starship.toml uses private-use (Nerd Font) code points"
fi
rc=0
LC_ALL=C.UTF-8 grep -qP '[\x{E000}]' /dev/null 2>/dev/null || rc=$?
((rc == 1)) || fail "grep -P cannot check code points here (rc $rc): the Nerd Font check would not run"
if ! command -v starship >/dev/null; then
  echo "starship: not installed — prompt rendering skipped"
  exit 0
fi

t_home
t_install >/dev/null 2>&1 || fail "install failed"
# prompt <dir> — the rendered prompt, colours and zsh %{ %} markers removed
prompt() {
  (cd "$1" && env -u STARSHIP_CONFIG starship prompt 2>&1) | sed -e 's/%{[^}]*%}//g' -e 's/\x1b\[[0-9;]*m//g'
}
for d in "$HOME/Workspace/personal/r" "$HOME/Workspace/clients/globex/r" "$HOME/elsewhere/r"; do
  mkdir -p "$d" && git -C "$d" init -q
done
assert_contains "$(prompt "$HOME/Workspace/personal/r")" "as personal" "identity in the personal directory"
assert_contains "$(prompt "$HOME/Workspace/clients/globex/r")" "as globex" "identity in the company directory"
out=$(prompt "$HOME/elsewhere/r")
assert_contains "$out" "no identity" "warning outside every identity directory"
[[ $out != *"as "* ]] || fail "an identity is shown where none applies"
[[ $(prompt "$HOME") != *"identity"* ]] || fail "identity segment shown outside a repository"
[[ $(prompt "$HOME") != *WARN* && $(prompt "$HOME") != *ERROR* ]] || fail "starship logged a config problem"
echo "starship: ok"
