#!/usr/bin/env bash
# dotfiles identity add|list|remove (ADR 0036): questions or flags, defaults
# derived and learned (never a preset name), every answer validated, the file
# checked by the engine before it is kept, and offboarding that keeps old
# signatures verifiable. Runs on a COPY of the example profile.
# shellcheck disable=SC2088  # literal "~/" values, as written in identity files
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
L=$(t_tmpdir)
cp -a "$REPO/examples/profile/." "$L"
touch -t 202601010000 "$L/identity/personal.conf"
touch -t 202602010000 "$L/identity/globex.conf" # the most recent: its directory teaches the default
export PROFILE_PATH=$L
D=$REPO/bin/dotfiles
t_install >/dev/null 2>&1 || fail "install failed" # git, ssh, … in place, as on a real machine

# A fake gh: logged in to alice-acme; knows its profile; records key uploads.
fake=$(t_tmpdir)
cat >"$fake/gh" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
  "auth token") for a; do [[ $prev == --user ]] && user=$a; prev=$a; done
    [[ $user == alice-acme ]] && echo tok-acme && exit 0; exit 1 ;;
  "api users/alice-acme") for a; do [[ $prev == -q ]] && q=$a; prev=$a; done
    [[ $q == .id ]] && echo 4242 || echo "Alice Acme"; exit 0 ;;
  "ssh-key add") echo "ssh-key add $* token=$GH_TOKEN" >>"$FAKE_GH_LOG"; exit 0 ;;
esac
exit 1
EOF
chmod +x "$fake/gh"
export PATH="$fake:$PATH" FAKE_GH_LOG=$T_ROOT/gh.log

# --- an id from a name, in any language -------------------------------------------------
out=$("$D" identity add --dry-run --yes --name "Công ty Á Châu" --email a@test.invalid 2>&1) || fail "dry run failed: $out"
assert_contains "$out" "identity/cong-ty-a-chau.conf" "id derived from a Vietnamese name"
assert_contains "$out" "dir = ~/Workspace/clients/cong-ty-a-chau" "directory learned from the last identity"
[[ ! -e $L/identity/cong-ty-a-chau.conf ]] || fail "--dry-run wrote a file"

# --- non-interactive, with the account's facts -----------------------------------------
ssh-keygen -q -t ed25519 -a 16 -N 'test-pass' -C t -f "$HOME/.ssh/id_ed25519_acme-corp"
out=$("$D" identity add --yes --name "Acme Corp" --github alice-acme --org Acme-Inc --register 2>&1) || fail "add failed: $out"
f=$L/identity/acme-corp.conf
[[ -f $f ]] || fail "no identity file written"
assert_eq "$(git config -f "$f" identity.tag)" acme-corp "tagged: a default identity exists already"
assert_eq "$(git config -f "$f" identity.name)" "Alice Acme" "commit name from the GitHub profile"
assert_eq "$(git config -f "$f" identity.email)" "4242+alice-acme@users.noreply.github.com" "noreply address suggested from the account"
assert_eq "$(git config -f "$f" identity.passphrase)" required "passphrase required by default"
assert_eq "$(git config -f "$f" identity.org)" Acme-Inc "organisation kept"
mkdir -p "$HOME/Workspace/clients/acme-corp/r" && git -C "$HOME/Workspace/clients/acme-corp/r" init -q
assert_eq "$(git -C "$HOME/Workspace/clients/acme-corp/r" config user.email)" "4242+alice-acme@users.noreply.github.com" "installed: the directory commits as the new identity"
assert_eq "$(grep -c 'ssh-key add' "$FAKE_GH_LOG")" 2 "key registered for authentication and signing"
grep -q -- '--type signing' "$FAKE_GH_LOG" || fail "no signing key registered"
grep -q 'token=tok-acme' "$FAKE_GH_LOG" || fail "registration did not use the account's own token"

# --- interactive: the answers on stdin -----------------------------------------------
# name, id (default), directory (default), GitHub (none), commit name (default),
# e-mail, organisations (none), key (default), write? (default yes)
printf '%s\n' "Initech" "" "" "" "" "me@initech.test" "" "" "" \
  | "$D" identity add --no-install >/dev/null 2>&1 || fail "interactive add failed"
f=$L/identity/initech.conf
assert_eq "$(git config -f "$f" identity.dir)" "~/Workspace/clients/initech" "interactive: learned directory"
assert_eq "$(git config -f "$f" identity.email)" me@initech.test "interactive: e-mail"
# A bad answer is asked again, not accepted.
printf '%s\n' "Hooli" "1bad" "hooli" "" "" "" "not-an-email" "x@hooli.test" "" "" "" \
  | "$D" identity add --no-install >/dev/null 2>&1 || fail "re-asking after bad answers failed"
assert_eq "$(git config -f "$L/identity/hooli.conf" identity.email)" x@hooli.test "bad answers were re-asked"

# --- refusals -----------------------------------------------------------------------
refuse() { # refuse <expected text> <args...>
  local msg=$1 out
  shift
  out=$("$D" identity add --yes --no-install "$@" 2>&1) && fail "identity add accepted: $*"
  assert_contains "$out" "$msg" "refusal of $*"
}
refuse "--name is required with --yes" --email x@test.invalid
refuse "the default for --id ('q') is not valid" --name Q --email x@test.invalid
refuse "--id 'personal'" --name Pete --id personal --email x@test.invalid
refuse "--dir '~/Workspace/personal'" --name Quinn --dir '~/Workspace/personal' --email x@test.invalid
refuse "--email 'nope'" --name Rhea --email nope
refuse "has no pinned host key" --name Sven --email s@test.invalid --forge git.unpinned.test
refuse "primary identity is 'personal' already" --name Tess --email t@test.invalid --primary
refuse "primary identity is 'personal' already" --name Tess --email t@test.invalid --default
# The engine's own rules still apply; a refused file is not kept.
refuse "the engine refused this identity" --name Ulla --email u@test.invalid --forge gitlab.com --github alice
[[ ! -e $L/identity/ulla.conf ]] || fail "a file the engine refused was kept"

# --- the e-mail can stay out of the profile ---------------------------------------------
"$D" identity add --yes --no-install --name Vandelay --email v@test.invalid --email-in local >/dev/null 2>&1 || fail "--email-in local failed"
[[ -z $(git config -f "$L/identity/vandelay.conf" identity.email) ]] || fail "--email-in local wrote the e-mail to the profile"
grep -qx 'EMAIL_VANDELAY=v@test.invalid' "$DOTFILES_LOCAL_ENV" || fail "--email-in local did not write local.env"

# --- register an existing identity (bootstrap, a new machine) ----------------------
: >"$FAKE_GH_LOG"
"$D" identity register acme-corp >/dev/null 2>&1 || fail "identity register failed"
assert_eq "$(grep -c 'ssh-key add' "$FAKE_GH_LOG")" 2 "register adds authentication + signing"
out=$("$D" identity register personal 2>&1) && fail "register accepted an account gh is not logged in to"
assert_contains "$out" "gh is not logged in to alice" "register needs the account's login"

# --- list -------------------------------------------------------------------------
out=$("$D" identity list 2>&1)
assert_contains "$out" "acme-corp" "list shows the new identity"
assert_contains "$out" "id_ed25519_acme-corp (ok)" "list shows the key status"
assert_contains "$out" "personal       primary" "list shows the primary identity"
assert_contains "$out" "globex         dir" "list shows a directory identity"
assert_contains "$out" "primary identity: personal" "list says which identity is this machine's"

# --- remove: offboarding keeps old signatures verifiable -----------------------------
ssh-keygen -q -t ed25519 -N '' -C t -f "$HOME/.ssh/id_ed25519_wayne"
"$D" identity add --yes --name Wayne --email w@test.invalid --passphrase-optional >/dev/null 2>&1 || fail "add wayne failed"
repo=$HOME/Workspace/clients/wayne/r
mkdir -p "$repo" && git -C "$repo" init -q
git -C "$repo" commit -q --allow-empty -m signed || fail "signed commit as wayne failed"
git -C "$repo" verify-commit HEAD 2>/dev/null || fail "the signature did not verify before removal"
sleep 1 # valid-before has a resolution of one second, and must be after the signature
out=$("$D" identity remove wayne --yes 2>&1) || fail "remove failed: $out"
[[ ! -e $L/identity/wayne.conf && ! -e $HOME/.config/git/identity/wayne.gitconfig ]] || fail "remove left the identity behind"
grep -q '^w@test.invalid namespaces="git",valid-before="' "$HOME/.config/git/allowed_signers.history" || fail "no retired signer kept"
out=$(git -C "$repo" verify-commit HEAD 2>&1) || fail "a signature made before removal no longer verifies: $out ($(grep -c . "$HOME/.config/git/allowed_signers") signers; history: $(cat "$HOME/.config/git/allowed_signers.history"); commit time: $(git -C "$repo" log -1 --format=%cI))"
"$D" identity remove nobody --yes >/dev/null 2>&1 && fail "remove accepted an unknown id"

# --- the command itself --------------------------------------------------------------
assert_eq "$("$D" version)" "$("$REPO/install" --version)" "dotfiles version"
[[ -L $HOME/.local/bin/dotfiles ]] || fail "~/.local/bin/dotfiles not linked"
"$D" bogus >/dev/null 2>&1 && fail "an unknown command was accepted"
echo "identity-cli: ok"
