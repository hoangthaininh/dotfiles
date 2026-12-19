#!/usr/bin/env bash
# One command, dotfiles (ADR 0047): the retired commands' links go on the next
# install (and are drift until then); a user's own file of the same name stays;
# `dotfiles <engine command>` passes on the exit status and leaves no scratch
# directory behind. Needs neither age nor direnv.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
t_install >/dev/null 2>&1 || fail "install failed"
B=$HOME/.local/bin
[[ ! -e $B/git-ssh-doctor && ! -e $B/age-env ]] || fail "a retired command was installed"

# An engine before 0.3.0 left these links; a person may own a file of that name.
ln -s "$REPO/bin/git-ssh-doctor" "$B/git-ssh-doctor"
printf '#!/bin/sh\necho mine\n' >"$B/age-env" && chmod +x "$B/age-env"
out=$("$REPO/install" --check --no-systemd 2>&1) && fail "the old link was not reported as drift"
assert_contains "$out" "git-ssh-doctor" "the old link is drift until the next install"
t_install >/dev/null 2>&1 || fail "install failed over the retired links"
[[ ! -e $B/git-ssh-doctor && ! -L $B/git-ssh-doctor ]] || fail "the old git-ssh-doctor link was left behind"
assert_eq "$("$B/age-env")" mine "a file of the user's own named age-env is left alone"
out=$("$REPO/install" --check --no-systemd 2>&1) || fail "drift after retiring the links: $out"

# dotfiles passes on the command's status, and its scratch directory goes
# (tests/run also fails the test on anything left in its TMPDIR).
"$B/dotfiles" doctor --no-systemd identity >/dev/null 2>&1 || fail "dotfiles doctor identity failed on a clean install"
rm "$HOME/.ssh/config"
rc=0
"$B/dotfiles" doctor --no-systemd identity >/dev/null 2>&1 || rc=$?
((rc != 0)) || fail "dotfiles doctor hid the doctor's failure (exit 0)"
[[ -z $(find "${TMPDIR:-/tmp}" -maxdepth 1 -name 'dotfiles-cli.*' 2>/dev/null) ]] || fail "dotfiles left its scratch directory behind"
echo "one-command: ok"
