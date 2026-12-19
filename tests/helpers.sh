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
T_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-test.XXXXXX")
export T_ROOT
_t_cleanup() {
  local pid sock
  # tmux servers started by tests (TMUX_TMPDIR, set by t_home, points here).
  for sock in "$T_ROOT"/tmux/tmux-*/* "$T_ROOT"/*.tmux; do
    # Already gone is fine; under `set -e` a failing kill would end the cleanup.
    if [[ -S $sock ]]; then tmux -S "$sock" kill-server 2>/dev/null || true; fi
  done
  if [[ -f $T_ROOT/agents ]]; then
    while read -r pid; do kill "$pid" 2>/dev/null || true; done <"$T_ROOT/agents"
  fi
  # gpg-agent started for a t_gpg key.
  if [[ -d $T_ROOT/gnupg ]]; then GNUPGHOME=$T_ROOT/gnupg gpgconf --kill all 2>/dev/null || true; fi
  rm -rf -- "$T_ROOT"
}

# t_gpg — a throwaway OpenPGP signing key in $T_ROOT/gnupg: exports GNUPGHOME
# (git and gpg use it) and sets T_GPG_KEY to its key id. Not in $( ):
# the export must reach the caller. Its gpg-agent is stopped by the cleanup.
t_gpg() {
  export GNUPGHOME=$T_ROOT/gnupg
  mkdir -p "$GNUPGHOME" && chmod 700 "$GNUPGHOME"
  gpg --batch --quiet --pinentry-mode loopback --passphrase '' \
    --quick-gen-key 'pgp <pgp@test.invalid>' ed25519 sign never 2>/dev/null
  T_GPG_KEY=$(gpg --batch --list-secret-keys --with-colons 2>/dev/null | awk -F: '$1 == "sec" { print $5; exit }')
  [[ -n $T_GPG_KEY ]] || fail "t_gpg: no key was made"
}
trap _t_cleanup EXIT

fail() {
  printf 'not ok: %s\n' "$*" >&2
  exit 1
}
assert_eq() { [[ $1 == "$2" ]] || fail "${3:-assert_eq}: expected '$2', got '$1'"; }
assert_contains() { [[ $1 == *"$2"* ]] || fail "${3:-assert_contains}: '$2' not in output"; }

t_tmpdir() { mktemp -d "$T_ROOT/tmp.XXXXXX"; }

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
  export TMUX_TMPDIR=$T_ROOT/tmux
  mkdir -p "$TMUX_TMPDIR"
  unset TMUX TMUX_PANE
  export DOTFILES_LOCAL_ENV=$HOME/.config/dotfiles/local.env
  unset XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME ZDOTDIR NVM_DIR STARSHIP_CONFIG EMAIL GIT_AUTHOR_EMAIL GIT_COMMITTER_EMAIL \
    GIT_AUTHOR_NAME GIT_COMMITTER_NAME EMAIL_PERSONAL EMAIL_GLOBEX SSH_HOSTS
  mkdir -p "$HOME/.config/dotfiles" "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  # AI agents "installed": the agents module manages only agents it finds.
  mkdir -p "$HOME/.claude" "$HOME/.codex"
  cat >"$DOTFILES_LOCAL_ENV" <<'EOF'
EMAIL_PERSONAL=personal@test.invalid
EMAIL_GLOBEX=work@test.invalid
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
