#!/usr/bin/env bash
# Profile layers (ADR 0026): an organisation's layer OUTSIDE the repo adds an
# identity (own forge pin, own local.env name) and a host to the repo's own
# layer; conflicts and bad layers are refused.
# shellcheck disable=SC2088  # literal "~/" values below, as written in profile.conf
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
unset PROFILE_PATH # this test sets it in local.env
org=$(t_tmpdir)
mkdir -p "$org/identity" "$org/ssh/hosts"
hk=$(t_tmpdir)/hostkey
ssh-keygen -q -t ed25519 -N '' -C t -f "$hk"
echo "git.org.test $(cut -d' ' -f1,2 "$hk.pub")" >"$org/ssh/known_hosts.pinned"
printf '[identity]\n\tdir = ~/Workspace/clients/org\n\ttag = org\n\tname = org-dev\n\tkey = id_ed25519_org\n\tpassphrase = required\n\tforge = git.org.test\n' \
  >"$org/identity/org.conf"
printf 'Host orgbox\n    HostName {{ ORGBOX_HOSTNAME }}\n    IdentityFile {{ HOME }}/.ssh/id_ed25519_org\n' >"$org/ssh/hosts/orgbox.conf.tmpl"
printf '# Organisation e-mail\nEMAIL_ORG=you@org.example\n# The org server\nORGBOX_HOSTNAME=box.org.example\n' >"$org/local.env.example"
printf '[key "id_ed25519_orgbox"]\n\tpassphrase = required\n' >"$org/ssh/keys.conf"
ssh-keygen -q -t ed25519 -a 16 -N 'test-pass' -C t -f "$HOME/.ssh/id_ed25519_org"
SSH_ASKPASS=$HOME/.askpass SSH_ASKPASS_REQUIRE=force DISPLAY=:0 ssh-add -q "$HOME/.ssh/id_ed25519_org" </dev/null
printf 'PROFILE_PATH=%s:examples/profile\nEMAIL_ORG=org@test.invalid\nORGBOX_HOSTNAME=box.org.test\nSSH_HOSTS=orgbox\n' "$org" >>"$DOTFILES_LOCAL_ENV"

out=$(t_install 2>&1) || {
  echo "$out"
  fail "install failed with an organisation layer"
}
"$REPO/doctor" --no-systemd --sign >"$T_ROOT/doctor.out" 2>&1 || {
  cat "$T_ROOT/doctor.out"
  fail "doctor failed with an organisation layer"
}
# Both layers' identities, the org's pin and host, all deployed.
for id in personal globex org; do
  [[ -f $HOME/.config/git/identity/$id.gitconfig ]] || fail "identity $id not deployed"
done
grep -q '^git.org.test ' "$HOME/.ssh/known_hosts.pinned" || fail "the layer's forge pin is not deployed"
grep -q '^github.com ssh-ed25519 ' "$HOME/.ssh/known_hosts.pinned" || fail "the engine's pins were lost"
grep -q 'HostName box.org.test' "$HOME/.ssh/config.d/40-orgbox.conf" || fail "the layer's host is not rendered"
mkdir -p "$HOME/Workspace/clients/org/r" && git -C "$HOME/Workspace/clients/org/r" init -q
assert_eq "$(git -C "$HOME/Workspace/clients/org/r" config user.email)" org@test.invalid "the org directory gets the org identity"
grep -q '^stricthostkeychecking true$' < <(ssh -F "$SSH_CONFIG" -G git.org.test </dev/null 2>/dev/null) || fail "the layer's forge is not pinned-only"
assert_contains "$(head -n1 "$HOME/.config/git/identity/org.gitconfig")" "from $org/identity/org.conf" "header names the layer file"

# --- refusals -------------------------------------------------------------------
refuse() { # refuse <expected message> <PROFILE_PATH>
  local out
  out=$(PROFILE_PATH=$2 t_install 2>&1) && fail "install accepted PROFILE_PATH=$2"
  assert_contains "$out" "$1" "refusal for PROFILE_PATH=$2"
}
dup=$(t_tmpdir)
mkdir -p "$dup/identity" && cp "$REPO/examples/profile/identity/globex.conf" "$dup/identity/"
refuse "defined in two profile layers" "$dup:examples/profile"
refuse "is not a directory" "$HOME/no-such-layer:examples/profile"
refuse "listed twice" "examples/profile:$REPO/examples/profile"
refuse "must not contain . or .. components" "examples/profile/../profile"
refuse "must not contain . or .. components" "./examples/profile"
refuse "must not contain quotes" "$HOME/a\"b:examples/profile"

# Dropping the layer (the environment wins over local.env, as for every name)
# offboards its identity; its host must be disabled too, or install refuses it.
out=$(PROFILE_PATH=examples/profile t_install 2>&1) && fail "install kept an enabled host whose layer was dropped"
assert_contains "$out" "unknown host 'orgbox'" "a host of a dropped layer"
out=$(PROFILE_PATH=examples/profile SSH_HOSTS='' t_install 2>&1) || {
  echo "$out"
  fail "install without the org layer failed"
}
assert_contains "$out" "ignored, not used by this repo" "the dropped layer's local.env names are reported"
[[ ! -e $HOME/.config/git/identity/org.gitconfig ]] || fail "an identity whose layer was dropped was not offboarded"
# --- profile.conf: schema and workspace root (ADR 0035) ---------------------------------
lay=$(t_tmpdir)
mkdir -p "$lay/identity"
printf '[profile]\n\tschema = 3\n' >"$lay/profile.conf"
refuse "needs a newer engine" "$lay:examples/profile"
printf '[profile]\n\tschema = 1\n[workspace]\n\troot = ~/Workspace\n\tcolour = blue\n' >"$lay/profile.conf"
refuse "unknown setting 'workspace.colour'" "$lay:examples/profile"
printf '[workspace]\n\troot = ../elsewhere\n' >"$lay/profile.conf"
refuse "workspace.root must be" "$lay:examples/profile"
# The last layer that sets workspace.root wins (your own layer comes last).
printf '[workspace]\n\troot = ~/code\n' >"$lay/profile.conf"
root() { (export DOTFILES=$REPO PROFILE_PATH=$1 && source "$REPO/lib/log.sh" && source "$REPO/lib/validate.sh" && source "$REPO/lib/profile.sh" && profile_workspace_root); }
assert_eq "$(root "examples/profile:$lay")" "~/code" "the last layer's root wins"
assert_eq "$(root "$lay:examples/profile")" "~/Workspace" "the example's root, last"
echo "profile: ok"
