#!/usr/bin/env bash
# lib/platform.sh (ADR 0039): the system-specific primitives, and the refusal
# of a system that is not supported yet — before anything is installed.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"
# shellcheck source=../lib/log.sh
source "$REPO/lib/log.sh"
# shellcheck source=../lib/platform.sh
source "$REPO/lib/platform.sh"
# shellcheck source=../lib/version.sh
source "$REPO/lib/version.sh"
t_home

# --- primitives ---------------------------------------------------------------------------
f=$(t_tmpdir)/f
: >"$f" && chmod 640 "$f"
assert_eq "$(file_mode "$f")" 640 "file_mode"
assert_eq "$(file_owner "$f")" "$(id -u)" "file_owner"
assert_eq "$(file_mode "$f.missing")" "" "file_mode of a missing file is empty"
sh=$(login_shell)
if [[ ! -x $sh ]] || ! grep -qxF "$sh" /etc/shells; then fail "login_shell: '$sh' is not a shell listed in /etc/shells"; fi
case $(uname -s) in                                                                             # and the account database's own answer
  Linux) assert_eq "$sh" "$(getent passwd "$(id -un)" | cut -d: -f7)" "login_shell = getent" ;; # portability: per system
  Darwin) assert_eq "$sh" "$(dscacheutil -q user -a name "$(id -un)" | sed -n 's/^shell: //p' | head -n 1)" "login_shell = dscacheutil" ;;
  *) ;;
esac
# The special bits are part of the mode, as GNU %a shows them (BSD %Lp alone drops them).
d=$(t_tmpdir)/special
mkdir "$d" && chmod 2750 "$d"
assert_eq "$(file_mode "$d")" 2750 "file_mode keeps setgid"
d=$(t_tmpdir)/sticky # a new one: chmod 1700 keeps a directory's setgid on Linux
mkdir "$d" && chmod 1700 "$d"
assert_eq "$(file_mode "$d")" 1700 "file_mode keeps the sticky bit"
assert_eq "$(file_owner_mode "$d")" "$(id -u) 1700" "file_owner_mode keeps them too"
assert_eq "$(printf abc | sha256_stdin)" ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad "sha256_stdin"
assert_eq "$(TZ=UTC epoch_format 86400 '%Y-%m-%d %H:%M')" "1970-01-02 00:00" "epoch_format"
assert_contains "$(pkg_hint tmux wl-clipboard)" "tmux wl-clipboard" "pkg_hint names the packages"
case $(uname -s) in
  Linux) assert_eq "$(platform_os)" linux "platform_os on Linux" ;;
  Darwin) assert_eq "$(platform_os)" darwin "platform_os on macOS" ;;
  *) ;;
esac

# lock_fd: a second exclusive lock waits, then times out (1); free, it is taken (0).
lock=$(t_tmpdir)/lock
(
  exec 8>>"$lock"
  lock_fd exclusive 8 1
  sleep 3
) &
holder=$!
sleep 0.5
rc=0
(
  exec 9>>"$lock"
  lock_fd exclusive 9 1
) || rc=$?
assert_eq "$rc" 1 "a held lock times out"
wait "$holder"
(
  exec 9>>"$lock"
  lock_fd shared 9 1
) || fail "a free lock was not taken"

# --- the install lock fails closed: only "no flock at all" runs unlocked -------------------
fk=$(t_tmpdir)
# The lock tool fails (65: e.g. a bad descriptor; 71: no locks on this file
# system): flock on Linux, perl's flock(2) on macOS.
for tool in flock perl; do # portability: tool names to stub, not calls
  printf '#!/bin/sh\nexit 65\n' >"$fk/$tool"
  chmod +x "$fk/$tool"
done
out=$(PATH="$fk:$PATH" DOTFILES_EXPERIMENTAL_MACOS=1 "$REPO/install" --dry-run 2>&1) && fail "install ran without its lock (lock tool exit 65)"
assert_contains "$out" "cannot lock" "a lock that cannot be taken stops the run"
version_gt 1 9223372036854775808 && fail "a field beyond 64-bit arithmetic was compared"
rc=0 && version_gt 1 9223372036854775808 || rc=$?
assert_eq "$rc" 2 "a field beyond 18 digits is not a version"

# --- versions: numeric, not string order; the same on every system -------------------------
version_gt v2.0.10 v2.0.9 || fail "2.0.10 > 2.0.9"
version_gt 3.6 3.5.9 || fail "3.6 > 3.5.9"
! version_gt 3.6 3.6.0 || fail "3.6 = 3.6.0 is not newer"
version_ge 3.6 3.6.0 || fail "3.6 >= 3.6.0"
! version_ge 3.3 3.6 || fail "3.3 < 3.6"
rc=0 && version_gt 3.x 1 || rc=$?
assert_eq "$rc" 2 "a non-version is refused"
! version_ge 1 x || fail "version_ge is false for a non-version"
assert_eq "$(printf 'v0.2.10\nv0.2.9\nv0.10.0\nv0.9.9\n' | version_max)" v0.10.0 "version_max"

# --- another system is refused, with the reason, before anything runs -----------------------
fake=$(t_tmpdir)
for os in Darwin FreeBSD; do
  printf '#!/bin/sh\necho %s\n' "$os" >"$fake/uname"
  chmod +x "$fake/uname"
  out=$(PATH="$fake:$PATH" DOTFILES_EXPERIMENTAL_MACOS='' "$REPO/install" 2>&1) && fail "install ran on $os"
  case $os in
    Darwin) assert_contains "$out" "macOS support is experimental" "macOS: refused unless the experiment is asked for" ;;
    *) assert_contains "$out" "unsupported system: FreeBSD" "another system: refused" ;;
  esac
  [[ ! -e $HOME/.ssh/config ]] || fail "install changed something on $os"
  out=$(PATH="$fake:$PATH" DOTFILES_EXPERIMENTAL_MACOS='' "$REPO/doctor" 2>&1) && fail "doctor ran on $os"
done
# The experiment is opt-in: on macOS, DOTFILES_EXPERIMENTAL_MACOS=1 lets it run.
printf '#!/bin/sh\necho Darwin\n' >"$fake/uname"
out=$(PATH="$fake:$PATH" DOTFILES_EXPERIMENTAL_MACOS=1 bash -c 'source "$1/lib/log.sh"; source "$1/lib/platform.sh"; platform_require read && echo allowed' _ "$REPO" 2>&1)
assert_eq "$out" allowed "macOS with DOTFILES_EXPERIMENTAL_MACOS=1: reading"
# The modules are ported (ADR 0046): with the opt-in, writing too; without it, nothing.
out=$(PATH="$fake:$PATH" DOTFILES_EXPERIMENTAL_MACOS=1 bash -c 'source "$1/lib/log.sh"; source "$1/lib/platform.sh"; platform_require write && echo wrote' _ "$REPO" 2>&1)
assert_eq "$out" wrote "macOS with DOTFILES_EXPERIMENTAL_MACOS=1: writing"
out=$(PATH="$fake:$PATH" DOTFILES_EXPERIMENTAL_MACOS='' bash -c 'source "$1/lib/log.sh"; source "$1/lib/platform.sh"; platform_require write && echo wrote' _ "$REPO" 2>&1) || true
assert_contains "$out" "macOS support is experimental" "macOS without the opt-in: writing refused"
echo "platform: ok"
