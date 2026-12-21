# shellcheck shell=bash
# Shared test helpers. Every test runs against an isolated, throwaway $HOME
# unless E2E_REAL_HOME=1 (CI container only — see tests/e2e.test.sh).
set -euo pipefail

REPO=${REPO:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}
export REPO

# Everything a test creates lives under ONE root made here, in the parent
# shell. Helpers are often called from subshells — `$(t_tmpdir)`, `( t_home )`
# — where variable updates are lost and EXIT traps are reset, so per-item
# bookkeeping in variables leaks. A root directory plus a pid file does not.
_t_tmp=${TMPDIR:-/tmp}
# No //, and no link on the way: macOS's $TMPDIR ends in / and lies under
# /var, a link to /private/var — a real $HOME (/Users/…) has neither.
T_ROOT=$(mktemp -d "${_t_tmp%/}/dotfiles-test.XXXXXX")
T_ROOT=$(cd -- "$T_ROOT" && pwd -P)
export T_ROOT
# _t_sockdir — where this test's sockets live (tmux, gpg-agent): $T_ROOT, or
# on macOS a short directory in /tmp — $TMPDIR is long there, and a socket's
# path has 104 bytes. Named in $T_ROOT/sockdir, removed with $T_ROOT.
_t_sockdir() {
  if [[ $_PLATFORM_OS != darwin ]]; then
    printf '%s\n' "$T_ROOT"
    return
  fi
  [[ -f $T_ROOT/sockdir ]] || mktemp -d /tmp/dft.XXXXXX >"$T_ROOT/sockdir"
  cat "$T_ROOT/sockdir"
}
_t_cleanup() {
  local rc=$? pid sock
  # Stopped by set -e inside a function (the ERR trap below sees only the
  # top level): at least say so, with the status.
  ((rc == 0)) || [[ -n ${T_FAILED:-} ]] || echo "not ok: the test stopped with status $rc (a command failed under set -e)" >&2
  # tmux servers started by tests (TMUX_TMPDIR, set by t_home, points here).
  local sd=$T_ROOT
  [[ ! -f $T_ROOT/sockdir ]] || sd=$(<"$T_ROOT/sockdir")
  for sock in "$sd"/tmux/tmux-*/* "$sd"/*.tmux; do
    # Already gone is fine; under `set -e` a failing kill would end the cleanup.
    if [[ -S $sock ]]; then tmux -S "$sock" kill-server 2>/dev/null || true; fi
  done
  if [[ -f $T_ROOT/agents ]]; then
    while read -r pid; do kill "$pid" 2>/dev/null || true; done <"$T_ROOT/agents"
  fi
  # gpg-agent started for a t_gpg key.
  if [[ -d $sd/gnupg ]]; then GNUPGHOME=$sd/gnupg gpgconf --kill all 2>/dev/null || true; fi
  [[ $sd == "$T_ROOT" ]] || rm -rf -- "$sd"
  rm -rf -- "$T_ROOT"
}

# t_gpg — a throwaway OpenPGP signing key in <sockdir>/gnupg: exports GNUPGHOME
# (git and gpg use it) and sets T_GPG_KEY to its key id. Not in $( ):
# the export must reach the caller. Its gpg-agent is stopped by the cleanup.
t_gpg() {
  GNUPGHOME=$(_t_sockdir)/gnupg
  export GNUPGHOME
  mkdir -p "$GNUPGHOME" && chmod 700 "$GNUPGHOME"
  gpg --batch --quiet --pinentry-mode loopback --passphrase '' \
    --quick-gen-key 'pgp <pgp@test.invalid>' ed25519 sign never 2>/dev/null
  T_GPG_KEY=$(gpg --batch --list-secret-keys --with-colons 2>/dev/null | awk -F: '$1 == "sec" { print $5; exit }')
  [[ -n $T_GPG_KEY ]] || fail "t_gpg: no key was made"
}
trap _t_cleanup EXIT
# A test that set -e stops says where, instead of failing without a word.
_t_rc=0
trap '_t_rc=$?; T_FAILED=1; echo "not ok: stopped by set -e: ${BASH_SOURCE[0]:-${0##*/}}:$LINENO: $BASH_COMMAND (exit $_t_rc)" >&2' ERR

fail() {
  printf 'not ok: %s\n' "$*" >&2
  T_FAILED=1
  exit 1
}
assert_eq() { [[ $1 == "$2" ]] || fail "${3:-assert_eq}: expected '$2', got '$1'"; }
assert_contains() { [[ $1 == *"$2"* ]] || fail "${3:-assert_contains}: '$2' not in output"; }

t_tmpdir() { mktemp -d "$T_ROOT/tmp.XXXXXX"; }

# The engine's own seams (ADR 0039): the tests run on macOS too (ADR 0046).
# shellcheck source=../lib/log.sh
source "$REPO/lib/log.sh"
# shellcheck source=../lib/platform.sh
source "$REPO/lib/platform.sh"
# On macOS the engine runs only when asked (ADR 0043): the test run asks. A
# test of that refusal clears it for its own command.
[[ $_PLATFORM_OS != darwin ]] || export DOTFILES_EXPERIMENTAL_MACOS=1

# Portable forms of what GNU tools do in one flag (tests/portability.test.sh).
t_mode() { file_mode "$1"; } # permission bits, e.g. 600
# t_sed_i <sed script> <file> — edit in place (BSD sed needs a suffix).
t_sed_i() { sed -i.t_bak -e "$1" "$2" && rm -f -- "$2.t_bak"; }
# t_copy_tree <dst> — the repository's files (tracked and new, not ignored),
# with their modes, into <dst>.
t_copy_tree() {
  mkdir -p "$1"
  (cd "$REPO" && git ls-files -z --cached --others --exclude-standard | tar --null -T - -cf -) | tar -xpf - -C "$1"
}
# t_timeout <seconds> <command…> — the command, killed after <seconds> (exit 142).
t_timeout() { perl -e 'alarm shift; exec @ARGV or die "exec: $!"' "$@"; }

# t_home — isolated HOME with test identities, P1 keys and a private agent.
#   personal, globex: passphrase "test-pass" (both loaded in the agent; ADR 0025)
t_home() {
  if [[ -n ${E2E_REAL_HOME:-} ]]; then
    [[ ${CI:-} == true ]] || fail "E2E_REAL_HOME=1 is only allowed in CI (it writes to the real \$HOME)"
    unset SSH_CONFIG
  else
    HOME=$(t_tmpdir)
    # Host packages and the user's login shell are machine state, not repo
    # state: only the real-HOME CI run (which installs everything) checks them.
    export HOME SSH_CONFIG=$HOME/.ssh/config DOTFILES_ALLOW_ROOT=1 DOCTOR_SKIP_DEPS=1 DOCTOR_SKIP_LOGIN_SHELL=1
  fi
  # Startup time is a WARN on a real machine; shared CI runners are too noisy for it.
  export GIT_CONFIG_NOSYSTEM=1 DOCTOR_SKIP_AGENT=1 ZSH_STARTUP_BUDGET_MS=5000
  # The fictional example profile, never the user's own (relative: it follows
  # $DOTFILES, so a test's copy of the repo uses its copy of the example).
  export PROFILE_PATH=examples/profile
  # Never talk to the user's tmux server: its own socket directory, no $TMUX.
  TMUX_TMPDIR=$(_t_sockdir)/tmux
  export TMUX_TMPDIR
  mkdir -p "$TMUX_TMPDIR"
  unset TMUX TMUX_PANE
  export DOTFILES_LOCAL_ENV=$HOME/.config/dotfiles/local.env
  unset XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME ZDOTDIR NVM_DIR STARSHIP_CONFIG EMAIL GIT_AUTHOR_EMAIL GIT_COMMITTER_EMAIL \
    GIT_AUTHOR_NAME GIT_COMMITTER_NAME EMAIL_PERSONAL EMAIL_GLOBEX SSH_HOSTS PRIMARY_IDENTITY
  mkdir -p "$HOME/.config/dotfiles" "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  # AI agents "installed": the agents module manages only agents it finds.
  mkdir -p "$HOME/.claude" "$HOME/.codex"
  cat >"$DOTFILES_LOCAL_ENV" <<'EOF'
EMAIL_PERSONAL=personal@test.invalid
EMAIL_GLOBEX=work@test.invalid
PRIMARY_IDENTITY=personal
EOF
  chmod 600 "$DOTFILES_LOCAL_ENV"
  ssh-keygen -q -t ed25519 -a 16 -N 'test-pass' -C t -f "$HOME/.ssh/id_ed25519_personal"
  ssh-keygen -q -t ed25519 -a 16 -N 'test-pass' -C t -f "$HOME/.ssh/id_ed25519_globex"
  # A stray key under an OpenSSH default name: it must never be offered (ADR 0023).
  ssh-keygen -q -t ed25519 -a 16 -N '' -C stray -f "$HOME/.ssh/id_ed25519"
  eval "$(ssh-agent -s)" >/dev/null
  echo "$SSH_AGENT_PID" >>"$T_ROOT/agents"
  printf '#!/bin/sh\necho test-pass\n' >"$HOME/.askpass"
  chmod +x "$HOME/.askpass"
  SSH_ASKPASS=$HOME/.askpass SSH_ASKPASS_REQUIRE=force DISPLAY=:0 \
    ssh-add -q "$HOME/.ssh/id_ed25519_personal" "$HOME/.ssh/id_ed25519_globex" </dev/null
}

# t_ssh_host <repo-copy> — add an optional SSH host "box" (examples/profile/ssh/hosts/, ADR 0012)
# that needs BOX_HOSTNAME from local.env. The repo itself ships none.
t_ssh_host() {
  mkdir -p "$1/examples/profile/ssh/hosts"
  printf 'Host box\n    HostName {{ BOX_HOSTNAME }}\n    IdentityFile {{ HOME }}/.ssh/id_ed25519_box\n' \
    >"$1/examples/profile/ssh/hosts/box.conf.tmpl"
}

# t_install — run the installer from $REPO (tests never touch systemd).
t_install() { "$REPO/install" --no-systemd; }

# t_fake_managers <state dir> — fake `systemctl --user` and `launchctl`, first
# on PATH, with their state in <state dir>: the service paths that --no-systemd
# skips run, and the real user manager / launchd are never touched.
# systemctl: enabled/<unit>, active/<unit>, reload/<unit>, env, gcr (the
# gcr-ssh-agent.socket is installed); every call in <dir>/log.
# launchctl: loaded (bootstrap makes it, bootout removes it); calls in
# <dir>/launchctl.log.
t_fake_managers() {
  local S=$1 fake
  fake=$(t_tmpdir)
  cat >"$fake/systemctl" <<'EOF'
#!/usr/bin/env bash
# A fake `systemctl --user` with state in $FAKE_SD: enabled/<unit>, active/<unit>,
# reload/<unit>, env, gcr (gcr-ssh-agent.socket installed). Every call is logged.
S=$FAKE_SD
[[ $1 == --user ]] && shift
echo "$*" >>"$S/log"
mkdir -p "$S/enabled" "$S/active" "$S/reload"
case $1 in
  cat) [[ $2 == gcr-ssh-agent.socket && -e $S/gcr ]] ;;
  is-enabled) cat "$S/enabled/$2" 2>/dev/null || { echo disabled; exit 1; } ;;
  is-active) if [[ -e $S/active/$2 ]]; then echo active; else echo inactive; exit 3; fi ;;
  disable) shift; [[ $1 == --now ]] && shift; for u; do echo disabled >"$S/enabled/$u"; rm -f "$S/active/$u"; done ;;
  enable) shift; [[ $1 == --now ]] && shift; for u; do echo enabled >"$S/enabled/$u"; : >"$S/active/$u"; done ;;
  mask) echo masked >"$S/enabled/$2"; rm -f "$S/active/$2" ;;
  show-environment) cat "$S/env" 2>/dev/null; true ;;
  set-environment) shift; for kv; do grep -v "^${kv%%=*}=" "$S/env" 2>/dev/null >"$S/env.new"; echo "$kv" >>"$S/env.new"; mv "$S/env.new" "$S/env"; done ;;
  show)
    case "$4 $5" in # show <unit> -p <property> --value
      "NeedDaemonReload --value") cat "$S/reload/$2" 2>/dev/null || echo no ;;
      "NextElapseUSecRealtime --value") echo "Mon 2027-01-04 10:00:00" ;;
    esac ;;
  daemon-reload) rm -f "$S"/reload/* ;;
esac
EOF
  cat >"$fake/launchctl" <<'EOF'
#!/bin/sh
echo "$*" >>"$FAKE_SD/launchctl.log"
case "$1" in
  print) [ -e "$FAKE_SD/loaded" ] ;;
  bootstrap) : >"$FAKE_SD/loaded" ;;
  bootout) rm -f "$FAKE_SD/loaded" ;;
esac
EOF
  chmod +x "$fake/systemctl" "$fake/launchctl"
  mkdir -p "$S/enabled" "$S/active" "$S/reload" "$S/run"
  export PATH="$fake:$PATH" FAKE_SD=$S XDG_RUNTIME_DIR=$S/run
  unset NO_SYSTEMD
}

# t_multi_account <repo-copy> — add identities that exercise every multi-account
# path, on top of the real registry (personal = default, globex = tagged):
#   acme          tagged, passphrase = optional; GitLab + a self-hosted forge (pinned with a throwaway
#                 host key); two directories; extra git settings
#   oss           tagged; directory NESTED inside globex
#   zz-workspace  tagged catch-all ~/Workspace whose file name sorts LAST —
#                 personal (the untagged default) is nested inside it
t_multi_account() {
  local r=$1 hk
  hk=$(t_tmpdir)/hostkey
  ssh-keygen -q -t ed25519 -N '' -C t -f "$hk"
  echo "git.acme.test $(cut -d' ' -f1,2 "$hk.pub")" >>"$r/examples/profile/ssh/known_hosts.pinned"
  cat >"$r/examples/profile/identity/acme.conf" <<'EOF'
[identity]
	dir = ~/Workspace/clients/acme
	dir = ~/src/acme
	tag = acme
	name = acme-dev
	key = id_ed25519_acme
	passphrase = optional
	forge = gitlab.com
	forge = git.acme.test
	org = acme-group
[core]
	autocrlf = input
[pull]
	rebase = true
EOF
  printf '[identity]\n\tdir = ~/Workspace/clients/globex/oss\n\ttag = oss\n\tname = oss-dev\n\tkey = id_ed25519_oss\n\tforge = github.com\n' \
    >"$r/examples/profile/identity/oss.conf"
  printf '[identity]\n\tdir = ~/Workspace\n\ttag = ws\n\tname = ws-dev\n\tkey = id_ed25519_ws\n\tforge = github.com\n' \
    >"$r/examples/profile/identity/zz-workspace.conf"
  # acme says `passphrase = optional`; oss and ws say nothing, which means
  # required (ADR 0035): their keys are encrypted and loaded in the agent.
  ssh-keygen -q -t ed25519 -N '' -C t -f "$HOME/.ssh/id_ed25519_acme"
  for k in oss ws; do ssh-keygen -q -t ed25519 -a 16 -N 'test-pass' -C t -f "$HOME/.ssh/id_ed25519_$k"; done
  SSH_ASKPASS=$HOME/.askpass SSH_ASKPASS_REQUIRE=force DISPLAY=:0 \
    ssh-add -q "$HOME/.ssh/id_ed25519_oss" "$HOME/.ssh/id_ed25519_ws" </dev/null
  printf 'EMAIL_ACME=acme@test.invalid\nEMAIL_OSS=oss@test.invalid\nEMAIL_ZZ_WORKSPACE=ws@test.invalid\n' \
    >>"$DOTFILES_LOCAL_ENV"
}
