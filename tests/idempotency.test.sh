#!/usr/bin/env bash
# A second install changes nothing; --check detects drift; offboarding removes
# generated files of identities that left the registry. (Hosts: ssh-hosts.test.sh)
# shellcheck disable=SC2016  # module sources and expected messages below are literal
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
t_install >/dev/null 2>&1

out=$(t_install 2>&1)
assert_contains "$out" "done: 0 changed" "second install must be a no-op"
"$REPO/install" --no-systemd --check >/dev/null 2>&1 || fail "--check reports drift right after install"
[[ ! -d $HOME/.local/state/dotfiles/backup ]] || fail "a no-op run must not create backups"

# Hand-edit a rendered file → drift is detected, re-install restores it with a backup.
echo "# hand edit" >>"$HOME/.ssh/config"
if "$REPO/install" --no-systemd --check >/dev/null 2>&1; then fail "--check missed a hand edit"; fi
t_install >/dev/null 2>&1
"$REPO/install" --no-systemd --check >/dev/null 2>&1 || fail "re-install did not restore the file"
ls "$HOME"/.local/state/dotfiles/backup/*/.ssh/config >/dev/null 2>&1 || fail "no backup of the hand-edited file"

# Offboarding: drop an identity from (a copy of) the registry → its files go away.
repo=$(t_tmpdir)
cp -a "$REPO"/. "$repo"
rm -f "$repo/examples/profile/identity/globex.conf"
REPO=$repo t_install >/dev/null 2>&1
[[ ! -e $HOME/.ssh/config.d/20-identity-globex.conf ]] || fail "stale ssh route not removed"
[[ ! -e $HOME/.config/git/identity/globex.gitconfig ]] || fail "stale git identity not removed"
grep -q work@test.invalid "$HOME/.config/git/allowed_signers" && fail "stale signer kept"
# An unknown module stops the run before any module changes anything.
h=$HOME
HOME=$(t_tmpdir)
out=$("$REPO/install" --no-systemd ssh no-such-module 2>&1) && fail "install accepted an unknown module"
assert_contains "$out" "unknown module: no-such-module" "unknown module message"
[[ ! -e $HOME/.ssh/config ]] || fail "a module ran before the unknown name was rejected"
"$REPO/doctor" --no-systemd ssh no-such-module >/dev/null 2>&1 && fail "doctor accepted an unknown module"
HOME=$h
# An unexpected failure inside a module names its place, once; die does not.
h=$HOME
HOME=$(t_tmpdir)
r=$(t_tmpdir)
cp -a "$REPO"/. "$r"
mkdir "$r/boom"
printf 'MODULE_DESC=x\nMODULE_DEPS=()\n_step() { cp /nonexistent/file "$HOME/x"; }\nmodule_install() {\n  _step\n}\n' >"$r/boom/module.sh"
out=$("$r/install" --no-systemd boom 2>&1) && fail "install ignored a failing module"
assert_contains "$out" "unexpected failure (exit 1) at boom/module.sh:3 in _step ← module_install" "failure location"
assert_contains "$out" 'command: cp /nonexistent/file "$HOME/x"' "failed command"
printf 'MODULE_DESC=x\nMODULE_DEPS=()\nmodule_install() {\n  local v\n  v=$(false)\n}\n' >"$r/boom/module.sh"
out=$("$r/install" --no-systemd boom 2>&1) && fail "install ignored a failing substitution"
assert_eq "$(grep -c 'unexpected failure' <<<"$out")" 1 "a failure inside \$( ) is reported once"
# A helper that fails half-way inside $( ) must stop the install (inherit_errexit):
# otherwise bash runs the rest of it with set -e off and the value looks fine.
printf 'MODULE_DESC=x\nMODULE_DEPS=()\n_get() {\n  false\n  echo value\n}\nmodule_install() {\n  local v\n  v=$(_get)\n  log_info "got $v"\n}\n' >"$r/boom/module.sh"
out=$("$r/install" --no-systemd boom 2>&1) && fail "a failure inside \$( ) was ignored: $out"
[[ $out != *"got value"* ]] || fail "install carried on after a failure inside \$( )"
printf 'MODULE_DESC=x\nMODULE_DEPS=()\nmodule_install() {\n  die "on purpose"\n}\n' >"$r/boom/module.sh"
out=$("$r/install" --no-systemd boom 2>&1) && fail "install ignored die"
[[ $out != *"unexpected failure"* ]] || fail "die was reported as an unexpected failure"
HOME=$h
# A normal run reports no unexpected failure.
[[ $(t_install 2>&1) != *"unexpected failure"* ]] || fail "a clean install reported an unexpected failure"
echo "idempotency: ok"
