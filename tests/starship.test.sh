#!/usr/bin/env bash
# starship module: the prompt renders in any font and shows the git identity
# that the identity module resolves for the current directory.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

cfg=$REPO/starship/starship.toml
# Nerd Font icons live in Unicode private-use areas; they render as boxes elsewhere.
# perl decodes the file as UTF-8 (any locale, GNU or BSD); a file that is not
# valid UTF-8 fails the check instead of passing it unread.
pua=$(perl -CSD -ne 'BEGIN { $SIG{__WARN__} = sub { die @_ } } print "$.: $_" if /[\x{E000}-\x{F8FF}\x{F0000}-\x{FFFFD}\x{100000}-\x{10FFFD}]/' "$cfg") \
  || fail "starship.toml could not be read as UTF-8"
[[ -z $pua ]] || fail "starship.toml uses private-use (Nerd Font) code points: $pua"
# The check itself sees such a code point.
[[ -n $(printf '\xee\x80\x80\n' | perl -CSD -ne 'print if /[\x{E000}-\x{F8FF}]/') ]] || fail "the Nerd Font check sees nothing"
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
assert_contains "$(prompt "$HOME/elsewhere/r")" "as personal*" "the primary identity, marked, outside every identity directory"
[[ $(prompt "$HOME/Workspace/personal/r") != *"as personal*"* ]] || fail "the primary is marked in its own directory"
mkdir -p "$HOME/elsewhere/g" && git -C "$HOME/elsewhere/g" init -q && git -C "$HOME/elsewhere/g" remote add origin git@github.com:Globex-Corp/x.git
out=$(prompt "$HOME/elsewhere/g")
assert_contains "$out" "blocked: belongs to globex" "a guarded repository"
[[ $out != *"as "* ]] || fail "an identity is shown in a guarded repository"
# Strict (no primary): a repository outside has no identity.
PRIMARY_IDENTITY=none t_install >/dev/null 2>&1 || fail "install with PRIMARY_IDENTITY=none failed"
out=$(prompt "$HOME/elsewhere/r")
assert_contains "$out" "no identity" "warning outside every identity directory (strict)"
[[ $out != *"as "* ]] || fail "an identity is shown where none applies"
[[ $(prompt "$HOME") != *"identity"* ]] || fail "identity segment shown outside a repository"
[[ $(prompt "$HOME") != *WARN* && $(prompt "$HOME") != *ERROR* ]] || fail "starship logged a config problem"
echo "starship: ok"
