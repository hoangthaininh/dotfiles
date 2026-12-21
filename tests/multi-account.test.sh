#!/usr/bin/env bash
# Many accounts: several forges (one self-hosted), several directories per
# identity, nested directories (most specific wins, regardless of file names),
# an untagged default nested inside a tagged catch-all, per-identity extras.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
repo=$(t_tmpdir)
cp -a "$REPO"/. "$repo"
t_multi_account "$repo"

REPO=$repo t_install >/dev/null 2>&1 || fail "install failed with the multi-account registry"
"$repo/doctor" --no-systemd --sign >"$T_ROOT/doctor.out" 2>&1 || {
  cat "$T_ROOT/doctor.out"
  fail "doctor failed with the multi-account registry"
}

# probe <dir> — "email|sshCommand|autocrlf" of a fresh repo in <dir>
probe() {
  mkdir -p "$1"
  git -C "$1" init -q
  printf '%s|%s|%s' "$(git -C "$1" config user.email)" "$(git -C "$1" config core.sshCommand)" \
    "$(git -C "$1" config core.autocrlf)"
}
W=$HOME/Workspace
assert_eq "$(probe "$W/clients/globex/oss/r")" "oss@test.invalid|ssh -P oss|" "nested dir beats its parent"
assert_eq "$(probe "$W/clients/globex/r")" "work@test.invalid|ssh -P globex|" "parent dir keeps its identity"
assert_eq "$(probe "$W/personal/r")" "personal@test.invalid|ssh -P personal|" "an identity nested in a tagged catch-all must NOT inherit its tag"
assert_eq "$(probe "$W/misc/r")" "ws@test.invalid|ssh -P ws|" "catch-all covers the rest of ~/Workspace"
assert_eq "$(probe "$HOME/src/acme/r")" "acme@test.invalid|ssh -P acme|input" "second dir + extra git settings"
assert_eq "$(probe "$W/clients/acme/r")" "acme@test.invalid|ssh -P acme|input" "first dir + extra git settings"
# oss has no GitHub account; its parent globex has one: gh must not run as it.
assert_eq "$(git -C "$W/clients/globex/oss/r" config dotfiles.github)" "" "nested identity without github inherits no account"
assert_eq "$(cd "$W/clients/globex/oss/r" && DOTFILES_GH_EXPLAIN=1 "$repo/bin/gh-identity" pr list)" \
  "passthrough: identity oss has no github account" "gh in a nested identity without github"

# Self-hosted forge: routed by tag, host key only from the pinned file.
grep -q "^identityfile $HOME/.ssh/id_ed25519_acme$" < <(ssh -F "$SSH_CONFIG" -G -P acme git.acme.test </dev/null 2>/dev/null) \
  || fail "self-hosted forge not routed to the acme key"
grep -q '^stricthostkeychecking true$' < <(ssh -F "$SSH_CONFIG" -G git.acme.test </dev/null 2>/dev/null) \
  || fail "self-hosted forge is not pinned-only"

# --- the registry must refuse what would break an invariant ---
refuse() { # refuse <expected message> <setup command...>
  local msg=$1 r out
  shift
  r=$(t_tmpdir)
  cp -a "$repo"/. "$r"
  (cd "$r" && "$@")
  out=$(REPO=$r t_install 2>&1) && fail "install accepted: $msg"
  assert_contains "$out" "$msg" "refusal message"
}
refuse "has no pinned host key" t_sed_i 's/git.acme.test/git.unpinned.test/' examples/profile/identity/acme.conf
refuse "is managed by the registry" git config -f examples/profile/identity/acme.conf user.email x@test.invalid
refuse "is managed by the registry" git config -f examples/profile/identity/acme.conf core.sshCommand "ssh -P globex"
# shellcheck disable=SC2088  # a literal "~/" path, as written in the registry
refuse "already claimed by another identity" git config -f examples/profile/identity/oss.conf identity.dir '~/Workspace/clients/acme'
refuse "may appear only once" git config -f examples/profile/identity/oss.conf --add identity.key id_ed25519_x
refuse "not a valid GitHub login" git config -f examples/profile/identity/oss.conf identity.github 'bad_login!'
refuse "github.com is not one of its forges" git config -f examples/profile/identity/acme.conf identity.github acme-dev
# shellcheck disable=SC2088  # a literal "~/" path, as written in the registry
refuse "must not contain quotes" git config -f examples/profile/identity/oss.conf identity.dir '~/Workspace/o"ss'

# --- values are escaped by git, never spliced raw into a config file ---
r=$(t_tmpdir)
cp -a "$repo"/. "$r"
git config -f "$r/examples/profile/identity/oss.conf" identity.name 'Team #1 "oss"; dev'
REPO=$r t_install >/dev/null 2>&1 || fail "install refused a name with # \" ;"
assert_eq "$(git config -f "$HOME/.config/git/identity/oss.gitconfig" user.name)" 'Team #1 "oss"; dev' \
  "a name with # \" ; survives the generated config"
# A newline in an e-mail (from the environment, which wins over local.env)
# must not inject config lines.
out=$(EMAIL_OSS=$'o@test.invalid\n[core]\n\tsshCommand = ssh -P globex' REPO=$r t_install 2>&1) \
  && fail "install accepted an e-mail with a newline"
assert_contains "$out" "control character" "newline in an e-mail"
grep -q 'ssh -P globex' "$HOME/.config/git/identity/oss.gitconfig" && fail "a newline injected a config line"
# Fields that reach paths, git config keys or commit headers are validated too.
refuse "must be a file name in ~/.ssh" git config -f examples/profile/identity/oss.conf identity.key ../../tmp/evil
refuse "name must not contain control characters" git config -f examples/profile/identity/oss.conf identity.name $'oss\ndev'
refuse "is not a valid organisation" git config -f examples/profile/identity/acme.conf --add identity.org 'acme group'
# --- ids, passphrase policy, e-mail from the profile (ADR 0035) ---------------------------
refuse "the file name (the id) must be" cp examples/profile/identity/oss.conf examples/profile/identity/1oss.conf
refuse "the file name (the id) must be" cp examples/profile/identity/oss.conf examples/profile/identity/default.conf
refuse "passphrase must be 'required' or 'optional'" git config -f examples/profile/identity/oss.conf identity.passphrase maybe
refuse "is not an e-mail address" git config -f examples/profile/identity/oss.conf identity.email not-an-address

# No passphrase field means required: an unencrypted key fails the doctor.
r=$(t_tmpdir)
cp -a "$repo"/. "$r"
printf '[identity]\n\tdir = ~/Workspace/plain\n\ttag = plain\n\tname = Plain\n\tkey = id_ed25519_plain\n\tforge = github.com\n' \
  >"$r/examples/profile/identity/plain.conf"
ssh-keygen -q -t ed25519 -N '' -C t -f "$HOME/.ssh/id_ed25519_plain"
echo "EMAIL_PLAIN=plain@test.invalid" >>"$DOTFILES_LOCAL_ENV"
REPO=$r t_install >/dev/null 2>&1 || fail "install failed with an identity without a passphrase field"
out=$("$r/identity/doctor" 2>&1) && fail "an unencrypted key passed although no passphrase policy was given"
assert_contains "$out" "id_ed25519_plain has NO passphrase" "absent passphrase means required"

# The e-mail can live in the (private) profile; local.env still wins.
t_sed_i '/^EMAIL_OSS=/d' "$DOTFILES_LOCAL_ENV"
git config -f "$r/examples/profile/identity/oss.conf" identity.email from-profile@test.invalid
REPO=$r t_install >/dev/null 2>&1 || fail "install failed with the e-mail in the profile"
assert_eq "$(git config -f "$HOME/.config/git/identity/oss.gitconfig" user.email)" from-profile@test.invalid "e-mail from the profile"
echo "EMAIL_OSS=from-local@test.invalid" >>"$DOTFILES_LOCAL_ENV"
REPO=$r t_install >/dev/null 2>&1 || fail "install failed with both e-mails"
assert_eq "$(git config -f "$HOME/.config/git/identity/oss.gitconfig" user.email)" from-local@test.invalid "local.env wins over the profile"
# Two identity directories that differ only in case are one on macOS (ADR 0045):
# refused on every system, as a profile is shared between machines.
r=$(t_tmpdir)/case
cp -a "$REPO/." "$r"
# personal.conf has ~/Workspace/personal; this one spells it ~/Workspace/Personal.
printf '[identity]\n\tdir = ~/Workspace/Personal\n\tname = p2\n\tkey = id_ed25519_p2\n\ttag = p2\n\tforge = github.com\n\tpassphrase = optional\n' >"$r/examples/profile/identity/p2.conf"
echo "EMAIL_P2=p2@test.invalid" >>"$DOTFILES_LOCAL_ENV"
grep -q '^	dir = ~/Workspace/personal$' "$r/examples/profile/identity/personal.conf" || fail "test setup: personal's directory changed"
out=$(REPO=$r t_install 2>&1) && fail "directories differing only in case were accepted"
assert_contains "$out" "differs only in case" "case-only duplicates are refused"
# Written another way (absolute, not ~/): still the same directory.
t_sed_i "s|^	dir = ~/Workspace/Personal\$|	dir = $HOME/Workspace/Personal|" "$r/examples/profile/identity/p2.conf"
grep -q "dir = $HOME/Workspace/Personal" "$r/examples/profile/identity/p2.conf" || fail "test setup: p2's directory not rewritten"
out=$(REPO=$r t_install 2>&1) && fail "an absolute spelling differing only in case was accepted"
assert_contains "$out" "differs only in case" "case-only duplicates are refused, ~/ or absolute"
echo "multi-account: ok"
