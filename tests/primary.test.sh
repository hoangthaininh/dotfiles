#!/usr/bin/env bash
# This machine's primary identity (ADR 0048): every repository outside the
# identity directories commits as it — or, with `none` / unset, as nobody;
# another identity's repository outside its directories is blocked (a guard).
# The same example profile on a personal machine (primary personal), a
# company's (primary globex), a strict one (none) and one not set up yet.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
D=$REPO/bin/dotfiles
W=$HOME/Workspace
out_dir=$(t_tmpdir) # outside $HOME: like /tmp, another disk
# probe <dir> — "email|sshCommand|scope" of a fresh repository in <dir>
probe() {
  mkdir -p "$1"
  git -C "$1" init -q
  printf '%s|%s|%s' "$(git -C "$1" config user.email)" "$(git -C "$1" config core.sshCommand)" "$(git -C "$1" config dotfiles.scope)"
}
# guarded <dir> <url> — a repository in <dir> whose remote is <url>
guarded() {
  mkdir -p "$1"
  git -C "$1" init -q
  git -C "$1" remote add origin "$2"
}
# plain_key — the key a plain `ssh github.com` offers (the route owner's)
plain_key() {
  ssh -F "$SSH_CONFIG" -G github.com </dev/null 2>/dev/null | awk '$1 == "identityfile" && $2 != "none" { sub(/.*\//, "", $2); print $2 }' | paste -sd ' ' -
}

# --- a personal machine: PRIMARY_IDENTITY=personal (the test default) --------------------
t_install >/dev/null 2>&1 || fail "install failed"
assert_eq "$(probe "$out_dir/r")" "personal@test.invalid|ssh -P personal|primary" "outside \$HOME: the primary"
assert_eq "$(probe "$HOME/elsewhere/r")" "personal@test.invalid|ssh -P personal|primary" "under \$HOME, no identity directory: the primary"
assert_eq "$(probe "$W/personal/r")" "personal@test.invalid|ssh -P personal|directory" "the primary's own directory"
assert_eq "$(probe "$W/clients/globex/r")" "work@test.invalid|ssh -P globex|directory" "another identity's directory: that identity, not the primary"
git -C "$out_dir/r" commit -q --allow-empty -m signed || fail "the primary cannot commit (signed) outside the directories"
git -C "$out_dir/r" verify-commit HEAD 2>/dev/null || fail "the primary's commit outside the directories does not verify"
assert_eq "$(plain_key)" id_ed25519_personal "plain route: the primary's key"
# Outside any repository: no e-mail at all, even in a client's directory.
mkdir -p "$W/clients/globex/new-project"
assert_eq "$(cd "$W/clients/globex/new-project" && GIT_CEILING_DIRECTORIES=$W git config user.email || true)" "" "no e-mail outside a repository"
# The primary's organisation rewrites and extras stay in its directories.
grep -q 'insteadOf' "$HOME/.config/git/primary.gitconfig" && fail "the primary's insteadOf rewrites reach every repository"

# --- the guard: globex's repositories outside globex's directory --------------------------
n=0
AT=@ # URLs with a user name, built: written out they read as e-mail addresses (tests/privacy.test.sh)
for u in git@github.com:Globex-Corp/x.git git@github.com:/Globex-Corp/x.git https://github.com//globex-corp/x github.com:globex-corp/x "ssh://git${AT}GitHub.com:2222/GLOBEX-CORP/x" \
  "https://alice${AT}github.com/Globex-Corp/x.git" http://github.com/globex-corp/x "git+ssh://git${AT}github.com/Globex-corp/a/b" \
  git@github.com:alice-globex/x.git; do
  n=$((n + 1))
  g=$out_dir/g$n
  guarded "$g" "$u"
  assert_eq "$(git -C "$g" config dotfiles.blocked)" globex "guard for $u"
  out=$(git -C "$g" commit -q --allow-empty -m x 2>&1) && fail "a guarded repository committed ($u)"
  assert_contains "$out" "belongs-to-identity-globex--move-it-under-~/Workspace/clients/globex" "the refusal says why ($u)"
done
# Even --no-gpg-sign records neither the primary's name nor its e-mail.
git -C "$out_dir/g1" commit -q --no-gpg-sign --allow-empty -m x
assert_eq "$(git -C "$out_dir/g1" log -1 --format='%an <%ae>')" \
  "blocked: a repository of identity globex <globex.repository-outside-its-directory@blocked.invalid>" "no primary name or e-mail in a guarded repository"
# No key either: the guard's tag has no route.
[[ -z $(ssh -F "$SSH_CONFIG" -G -P dotfiles.blocked github.com </dev/null 2>/dev/null | awk '$1 == "identityfile" && $2 != "none"') ]] \
  || fail "a guarded repository is offered a key"
# Not a guard: other owners, and globex's repository in its own directory.
guarded "$out_dir/other" git@github.com:Globex-Corp-other/x.git
assert_eq "$(git -C "$out_dir/other" config dotfiles.blocked)" "" "an owner whose name only starts like globex's"
guarded "$W/clients/globex/api" git@github.com:Globex-Corp/api.git
git -C "$W/clients/globex/api" commit -q --allow-empty -m x || fail "a globex repository in its own directory cannot commit"
assert_eq "$(git -C "$W/clients/globex/api" log -1 --format=%ae)" work@test.invalid "globex in its own directory"

# --- dotfiles identity which / primary -----------------------------------------------------
assert_contains "$("$D" identity which "$out_dir/r")" "this machine's primary identity" "which: the primary"
assert_contains "$("$D" identity which "$out_dir/g1")" "BLOCKED: its remote belongs to identity 'globex'" "which: a guard"
assert_contains "$("$D" identity which "$W/clients/globex/api")" "from its directory ~/Workspace/clients/globex" "which: a directory"
assert_contains "$("$D" identity which "$W/clients/globex/new-project")" "identity 'globex' (its directory)" "which: outside a repository"
assert_contains "$("$D" identity primary)" "personal — every repository" "primary: shown"
out=$("$D" identity primary nobody 2>&1) && fail "identity primary accepted an unknown id"
assert_contains "$out" "no identity 'nobody'" "primary: unknown id"

# --- a company machine: the same profile, PRIMARY_IDENTITY=globex ----------------------
"$D" identity primary globex >/dev/null 2>&1 || fail "identity primary globex failed"
grep -qx 'PRIMARY_IDENTITY=globex' "$DOTFILES_LOCAL_ENV" || fail "identity primary did not write local.env"
assert_eq "$(grep -c '^PRIMARY_IDENTITY=' "$DOTFILES_LOCAL_ENV")" 1 "identity primary replaced the line"
assert_eq "$(probe "$out_dir/c")" "work@test.invalid|ssh -P globex|primary" "company machine: globex outside the directories"
assert_eq "$(probe "$W/personal/c")" "personal@test.invalid|ssh -P personal|directory" "company machine: personal in its directory"
assert_eq "$(plain_key)" id_ed25519_globex "company machine: the plain route is globex's"
guarded "$out_dir/mine" git@github.com:alice/dotfiles.git
assert_eq "$(git -C "$out_dir/mine" config dotfiles.blocked)" personal "company machine: a personal repository outside personal's directory is blocked"
[[ ! -e $HOME/.config/git/guard/globex.gitconfig ]] || fail "the primary has a guard"
"$REPO/doctor" --no-systemd identity >"$T_ROOT/doctor.out" 2>&1 || {
  cat "$T_ROOT/doctor.out"
  fail "doctor failed on a company machine"
}

# The primary cannot be removed while it is the primary: its files would stay in force.
out=$("$D" identity remove globex --yes 2>&1) && fail "the primary identity was removed"
assert_contains "$out" "'globex' is this machine's primary identity" "remove refuses the primary"
# The environment and the system's git config: who-commits keys from there are found.
out=$(GIT_AUTHOR_EMAIL=x@test.invalid "$REPO/identity/doctor" 2>&1) && fail "the doctor passed with GIT_AUTHOR_EMAIL set"
assert_contains "$out" "the environment sets GIT_AUTHOR_EMAIL" "GIT_AUTHOR_* in the environment"
sys=$(t_tmpdir)/gitconfig
printf '[credential]\n\thelper = osxkeychain\n' >"$sys"
out=$(env -u GIT_CONFIG_NOSYSTEM GIT_CONFIG_SYSTEM="$sys" "$REPO/identity/doctor" 2>&1) || fail "a system credential helper (macOS) failed the doctor: $out"
assert_contains "$out" "set by the system's git config" "a system helper is reported"
printf '[author]\n\temail = x@test.invalid\n' >>"$sys"
out=$(env -u GIT_CONFIG_NOSYSTEM GIT_CONFIG_SYSTEM="$sys" "$REPO/identity/doctor" 2>&1) && fail "author.email in the system config passed"
assert_contains "$out" "author.email ($sys)" "author.* in the system config"
printf '[user]\n\temail = x@test.invalid\n' >"$HOME/.gitconfig.t" && cat "$HOME/.gitconfig" >>"$HOME/.gitconfig.t" && cp "$HOME/.gitconfig" "$HOME/.gitconfig.orig" && mv "$HOME/.gitconfig.t" "$HOME/.gitconfig"
out=$("$REPO/identity/doctor" 2>&1) && fail "user.email in ~/.gitconfig passed"
assert_contains "$out" "user.email ($HOME/.gitconfig)" "user.* in ~/.gitconfig"
mv "$HOME/.gitconfig.orig" "$HOME/.gitconfig"

# --- strict: PRIMARY_IDENTITY=none ---------------------------------------------------------
"$D" identity primary none >/dev/null 2>&1 || fail "identity primary none failed"
git init -q "$out_dir/s"
git -C "$out_dir/s" -c commit.gpgsign=false commit -q --allow-empty -m x 2>/dev/null && fail "strict: a repository outside committed"
assert_eq "$(plain_key)" "" "strict: no plain route"
[[ ! -e $HOME/.config/git/primary.gitconfig ]] || fail "strict: primary.gitconfig left behind"
[[ -z $(ls -A "$HOME/.config/git/guard") ]] || fail "strict: guards left behind (they would give a repository an e-mail)"
assert_eq "$(probe "$W/personal/s")" "personal@test.invalid|ssh -P personal|directory" "strict: directories unchanged"
"$REPO/doctor" --no-systemd identity >"$T_ROOT/doctor.out" 2>&1 || {
  cat "$T_ROOT/doctor.out"
  fail "doctor failed on a strict machine"
}

# --- not chosen yet: as before ADR 0048, with a warning ------------------------------------
t_sed_i '/^PRIMARY_IDENTITY=/d' "$DOTFILES_LOCAL_ENV"
out=$(t_install 2>&1) || fail "install failed without PRIMARY_IDENTITY: $out"
assert_contains "$out" "PRIMARY_IDENTITY is not set" "unset: warned"
assert_eq "$(plain_key)" id_ed25519_personal "unset: the identity without a tag keeps the plain route"
git init -q "$out_dir/u"
git -C "$out_dir/u" -c commit.gpgsign=false commit -q --allow-empty -m x 2>/dev/null && fail "unset: a repository outside committed"
# The wizard offers the role while none is chosen; the file always names its tag.
L=$(t_tmpdir)
cp -a "$REPO/examples/profile/." "$L"
ssh-keygen -q -t ed25519 -a 16 -N 'test-pass' -C t -f "$HOME/.ssh/id_ed25519_zed"
out=$(PROFILE_PATH=$L "$D" identity add --yes --no-install --name Zed --email z@test.invalid --primary 2>&1) || fail "identity add --primary failed: $out"
grep -qx 'PRIMARY_IDENTITY=zed' "$DOTFILES_LOCAL_ENV" || fail "identity add --primary did not choose it"
assert_eq "$(git config -f "$L/identity/zed.conf" identity.tag)" zed "the wizard writes the tag"
out=$(PROFILE_PATH=$L "$D" identity add --yes --no-install --name Yan --email y@test.invalid --primary 2>&1) && fail "a second --primary was accepted"
assert_contains "$out" "primary identity is 'zed' already" "one primary identity"
t_sed_i '/^PRIMARY_IDENTITY=/d' "$DOTFILES_LOCAL_ENV"

# --- refusals -------------------------------------------------------------------------------
out=$(PRIMARY_IDENTITY=nobody t_install 2>&1) && fail "install accepted an unknown primary identity"
assert_contains "$out" "PRIMARY_IDENTITY='nobody' is not an identity" "unknown primary refused"
r=$(t_tmpdir)
cp -a "$REPO"/. "$r"
git config -f "$r/examples/profile/identity/globex.conf" identity.tag personal
out=$(REPO=$r PRIMARY_IDENTITY=personal t_install 2>&1) && fail "install accepted a tag equal to another identity's id"
assert_contains "$out" "tag 'personal' is already used" "a tag equal to an untagged identity's id"
git config -f "$r/examples/profile/identity/globex.conf" identity.tag globex
git config -f "$r/examples/profile/identity/globex.conf" author.email x@test.invalid
out=$(REPO=$r PRIMARY_IDENTITY=personal t_install 2>&1) && fail "install accepted author.email in extra settings"
assert_contains "$out" "'author.email' is managed by the registry" "author.* is reserved"
echo "primary: ok"
