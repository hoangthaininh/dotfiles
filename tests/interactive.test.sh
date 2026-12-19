#!/usr/bin/env bash
# The shell as a person uses it: keys typed into a real interactive zsh on a
# pseudo-terminal (zpty), with the deployed configuration. Each step ends with
# a command whose OUTPUT differs from what was typed (arithmetic: $((40+2))
# prints 42), so the check reads results, never the echo of the input line.
# shellcheck disable=SC2016  # zsh code in single quotes is run by zsh
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
t_install >/dev/null 2>&1 || fail "install failed"
drv=$(t_tmpdir)/drive.zsh
cat >"$drv" <<'ZSH'
zmodload zsh/zpty
zpty z env -i HOME=$HOME TERM=xterm-256color PATH=$HOME/.local/bin:/usr/bin:/bin zsh -i
# wait <glob> — read the terminal until its output matches (blocks; the
# caller's timeout ends a step that never matches).
wait_for() { local out; zpty -r -m z out "*$1*" >/dev/null; }
# step <name> <keys> <expected output>
step() {
  print -u2 "step: $1"
  zpty -w -n z "$2"
  # A shell that exited makes zpty -r return at once: that is a failure.
  wait_for "$3" || { print -u2 "no match for '$3' (the shell has gone?)"; exit 1; }
  print "ok $1"
}
step ready $'print -r -- ready-$((40+2))\r' 'ready-42'
# History, then Up searches it by what is typed (both arrow encodings).
step hist1 $'print -r -- alpha-$((40+2))\r' 'alpha-42'
step hist2 $'print -r -- beta-$((1+1))\r' 'beta-2'
step up-prefix $'print -r -- al\e[A\r' 'alpha-42'
step up-app-mode $'print -r -- al\eOA\r' 'alpha-42'
# Ctrl-Backspace (^H) deletes one path segment: WORDCHARS without / . - =
step ctrl-backspace $'print -r -- /usr/share\blib-$((1))\r' '/usr/lib-1'
# Tab completes the engine's command; Ctrl-A, then print what was completed.
step complete $'dotfiles upd\t\x01print -r -- C$((7*6)): \r' 'C42: dotfiles update'
step complete-identity $'dotfiles identity reg\t\x01print -r -- I$((7*6)): \r' 'I42: dotfiles identity register'
# A line that looks like it holds a secret: usable in this session, never written.
step secret $'print -r -- token=abc$((1+1))\r' 'token=abc2'
step secret-recall $'print -r -- tok\e[A\r' 'token=abc2'
step secret-file $'print -r -- H$(grep -c token=abc ~/.zsh_history)-$((0))\r' 'H0-0'
step plain-file $'print -r -- P$(grep -c \'bet[a]-\' ~/.zsh_history)-$((0))\r' 'P1-0' # [a]: not matching itself
# The tp alias opens tmux-project's help (no tmux needed).
step tp-alias $'tp --help | grep -q \'^tmux-project\' && print -r -- T$((6*7))\r' 'T42' # T42 only from tp's own help
zpty -d z
ZSH
out=$(t_timeout 60 zsh -f "$drv" 2>"$T_ROOT/steps") || fail "interactive shell stopped at $(tail -n1 "$T_ROOT/steps"); passed: $(grep -c '^ok' <<<"$out")"
for s in ready hist1 hist2 up-prefix up-app-mode ctrl-backspace complete complete-identity secret secret-recall secret-file plain-file tp-alias; do
  grep -qx "ok $s" <<<"$out" || fail "interactive step '$s' did not pass"
done
echo "interactive: ok"
