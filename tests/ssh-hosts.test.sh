#!/usr/bin/env bash
# Extra SSH hosts (ADR 0012, 0021): repo templates are opt-in per machine and
# linted at install; config.d/40-* belongs to the repo (orphans are removed);
# the machine's own 50-* files are never touched; the doctor checks every host.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
repo=$(t_tmpdir)
cp -a "$REPO"/. "$repo"
t_ssh_host "$repo" # template "box": HostName {{ BOX_HOSTNAME }}, key id_ed25519_box
inst() { "$repo/install" --no-systemd "$@" 2>&1; }
doc() { "$repo/doctor" --no-systemd ssh git identity 2>&1; }
D=$HOME/.ssh/config.d

# --- opt-in ------------------------------------------------------------------------
inst >/dev/null || fail "install needs host variables although no host is enabled"
[[ ! -e $D/40-box.conf ]] || fail "a disabled host was rendered"
printf 'SSH_HOSTS=box\nBOX_HOSTNAME=box.test.invalid\n' >>"$DOTFILES_LOCAL_ENV"
out=$(inst --check) && fail "--check missed a newly enabled host"
assert_contains "$out" "drift: 1 item(s)" "enabling a host must be reported as drift, not as an error"
inst >/dev/null || fail "install failed with an enabled host"
grep -q '^    HostName box.test.invalid$' "$D/40-box.conf" || fail "host not rendered from local.env"
assert_eq "$(stat -c %a "$D/40-box.conf")" "600" "host file mode"

# --- doctor: one existing key per host ---------------------------------------------
out=$(doc) && fail "doctor accepted a host whose key does not exist"
assert_contains "$out" "ssh box offers no key" "missing key message"
ssh-keygen -q -t ed25519 -N '' -C t -f "$HOME/.ssh/id_ed25519_box"
out=$(doc) || {
  printf '%s\n' "$out"
  fail "doctor fails with an enabled host and its key"
}
assert_contains "$out" "box: IdentitiesOnly=yes ForwardAgent=no" "safe defaults checked for the host"
assert_contains "$out" "ssh box → exactly one key (id_ed25519_box)" "key checked for the host"

# --- the machine's own host file: kept, checked --------------------------------------
printf 'Host mine\n    HostName mine.test.invalid\n    IdentityFile %s/.ssh/id_ed25519_box\n' "$HOME" >"$D/50-mine.conf"
chmod 600 "$D/50-mine.conf"
assert_contains "$(inst)" "done: 0 changed" "a local host file is not the repo's business"
[[ -e $D/50-mine.conf ]] || fail "install removed a local host file"
assert_contains "$(doc)" "ssh mine → exactly one key" "doctor must check local host files too"
printf '    ForwardAgent yes\n    StrictHostKeyChecking no\n' >>"$D/50-mine.conf"
out=$(doc) && fail "doctor accepted agent forwarding / no host key check in a local file"
assert_contains "$out" "mine: IdentitiesOnly=yes ForwardAgent=yes" "agent forwarding reported"
assert_contains "$out" "mine: host key not verified" "disabled host key check reported"
rm -f "$D/50-mine.conf"
# An alias of a forge escapes the forge's pinned host keys: refused by the doctor.
printf 'Host gh-work\n    HostName github.com\n    IdentityFile %s/.ssh/id_ed25519_box\n' "$HOME" >"$D/50-alias.conf"
out=$(doc) && fail "doctor accepted an alias of a forge"
assert_contains "$out" "gh-work is an alias of forge github.com but not pinned" "forge alias reported"
rm -f "$D/50-alias.conf"

# --- orphans: a 40-* file whose host is not enabled is removed -------------------------
printf '# GENERATED\nHost gone\n' >"$D/40-gone.conf"
inst >/dev/null
[[ ! -e $D/40-gone.conf ]] || fail "orphan 40-gone.conf (template left the repo) not removed"
sed -i '/^SSH_HOSTS=/d; /^BOX_HOSTNAME=/d' "$DOTFILES_LOCAL_ENV"
inst >/dev/null
[[ ! -e $D/40-box.conf ]] || fail "disabled host file not removed"
echo "SSH_HOSTS=no-such-host" >>"$DOTFILES_LOCAL_ENV"
out=$(inst) && fail "unknown host in SSH_HOSTS accepted"
assert_contains "$out" "unknown host 'no-such-host'" "unknown host message"
sed -i '/^SSH_HOSTS=/d' "$DOTFILES_LOCAL_ENV"

# --- unsafe templates are refused at install, before anything is written ---------------
refuse() { # refuse <expected message> <template line>
  mkdir -p "$repo/examples/profile/ssh/hosts"
  printf 'Host bad\n    HostName {{ BOX_HOSTNAME }}\n%s\n' "$2" >"$repo/examples/profile/ssh/hosts/bad.conf.tmpl"
  out=$(inst) && fail "install accepted a template with: $2"
  assert_contains "$out" "$1" "lint message for: $2"
  rm -f "$repo/examples/profile/ssh/hosts/bad.conf.tmpl"
}
refuse "ForwardAgent" "    ForwardAgent yes"
refuse "StrictHostKeyChecking no" "    StrictHostKeyChecking=no"
refuse "IdentitiesOnly must stay yes" "    IdentitiesOnly no"
refuse "UserKnownHostsFile /dev/null" "    UserKnownHostsFile /dev/null"
refuse "templates name hosts literally" "Host *"
refuse "templates name hosts literally" 'Host "*"'
refuse "templates name hosts literally" "Host *.example.org"
refuse "templates name hosts literally" "Host ?*"
refuse "is not allowed in a host template" "Match all"
refuse "is not allowed in a host template" "Match exec true"
refuse "is not allowed in a host template" "Include /tmp/other.conf"
refuse "StrictHostKeyChecking" "    StrictHostKeyChecking FALSE"
printf 'Host bad\n    HostName server.acme.test\n' >"$repo/examples/profile/ssh/hosts/bad.conf.tmpl"
out=$(inst) && fail "install accepted a real hostname in a template"
assert_contains "$out" "HostName must be a {{ VARIABLE }}" "hostname lint message"
rm -f "$repo/examples/profile/ssh/hosts/bad.conf.tmpl"
echo "ssh-hosts: ok"
