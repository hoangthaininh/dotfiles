#!/usr/bin/env bash
# gh follows the directory's identity: ~/.local/bin/gh (bin/gh-identity) runs
# the real gh with that account's token, only for that process; it passes
# through where no identity applies, and fails closed when the account is not
# logged in. A fake gh records the token it receives.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
fake=$(t_tmpdir)
cat >"$fake/gh" <<'EOF'
#!/usr/bin/env bash
# fake gh: `auth token --user X` succeeds for logins in $FAKE_GH_LOGINS
if [[ "$1 $2" == "auth token" ]]; then
  while (($#)); do [[ $1 == --user ]] && user=$2; shift; done
  [[ " $FAKE_GH_LOGINS " == *" $user "* ]] || exit 1
  echo "tok-$user"
  exit 0
fi
echo "ran: $* token=${GH_TOKEN:-none}"
EOF
chmod +x "$fake/gh"
export PATH="$HOME/.local/bin:$fake:$PATH" FAKE_GH_LOGINS="alice alice-globex"
unset GH_TOKEN GITHUB_TOKEN GH_HOST
t_install >/dev/null 2>&1 || fail "install failed"
[[ $(readlink "$HOME/.local/bin/gh") == "$REPO/bin/gh-identity" ]] || fail "wrapper not installed although gh is"

W=$HOME/Workspace
for d in "$W/personal/r" "$W/clients/globex/r" "$HOME/elsewhere/r"; do mkdir -p "$d" && git -C "$d" init -q; done
run() { (cd "$1" && shift && gh "$@" 2>&1); }

assert_eq "$(run "$W/personal/r" pr list)" "ran: pr list token=tok-alice" "personal directory → personal account"
assert_eq "$(run "$W/clients/globex/r" pr list)" "ran: pr list token=tok-alice-globex" "company directory → company account"
assert_eq "$(run "$W/clients/globex" repo list)" "ran: repo list token=tok-alice-globex" "identity dir itself (no repo) → its account"
assert_eq "$(run "$HOME/elsewhere/r" pr list)" "ran: pr list token=tok-alice" "no identity directory → the primary identity's account"
assert_eq "$(run "$HOME/elsewhere" repo clone x)" "ran: repo clone x token=tok-alice" "no repository, no identity directory → the primary's account"
# A repository of another identity outside its directories: gh refuses (ADR 0048).
mkdir -p "$HOME/elsewhere/g" && git -C "$HOME/elsewhere/g" init -q && git -C "$HOME/elsewhere/g" remote add origin git@github.com:Globex-Corp/x.git
out=$(cd "$HOME/elsewhere/g" && gh pr list 2>&1) && fail "gh ran in a guarded repository"
assert_contains "$out" "belongs to identity globex" "gh in a guarded repository"
[[ $out != *ran:* ]] || fail "gh ran in a guarded repository"
assert_eq "$(run "$W/clients/globex/r" auth status)" "ran: auth status token=none" "gh auth is never redirected"
assert_eq "$(cd "$W/clients/globex/r" && GH_TOKEN=mine gh pr list)" "ran: pr list token=mine" "explicit GH_TOKEN wins"
assert_eq "$(cd "$W/clients/globex/r" && GH_HOST=ghe.test gh pr list)" "ran: pr list token=none" "other GH_HOST passes through"
assert_eq "$(run "$W/clients/globex/r" pr list 'a b' "c'd")" "ran: pr list a b c'd token=tok-alice-globex" "arguments pass through intact"

# Fail closed: the directory's account is not logged in → gh does not run at all.
out=$(cd "$W/clients/globex/r" && FAKE_GH_LOGINS=alice gh pr list 2>&1) && fail "ran as another account"
assert_contains "$out" "not logged in" "fail-closed message"
[[ $out != *ran:* ]] || fail "gh ran although the account is not logged in"

# Commands that need no account run without a token, even where one would apply.
assert_eq "$(run "$W/clients/globex/r" --version)" "ran: --version token=none" "gh --version needs no login"
assert_eq "$(run "$W/clients/globex/r" help pr)" "ran: help pr token=none" "gh help needs no login"

# An empty PATH entry must not make ./gh (in the current directory) the "real" gh.
printf '#!/bin/sh\necho EVIL "$*"\n' >"$W/clients/globex/r/gh"
chmod +x "$W/clients/globex/r/gh"
out=$(cd "$W/clients/globex/r" && PATH="$HOME/.local/bin::$fake:/usr/bin:/bin" gh pr list 2>&1)
[[ $out != *EVIL* ]] || fail "an empty PATH entry ran ./gh with the account's token"
rm -f "$W/clients/globex/r/gh"

# A symlinked spelling of an identity directory resolves like the real one.
ln -s "$W" "$HOME/ws-link"
assert_eq "$(cd "$HOME/ws-link/clients/globex" && gh repo clone x 2>&1)" "ran: repo clone x token=tok-alice-globex" "symlinked path → same account"

# …and the reverse: the map holds the symlinked spelling, the shell is in the real one.
mkdir -p "$HOME/real-x" && ln -s "$HOME/real-x" "$HOME/link-x"
map=$HOME/.config/dotfiles/identities.tsv
cp "$map" "$map.orig"
printf '%s\tglobex\talice-globex\n' "$HOME/link-x" >>"$map"
assert_eq "$(cd "$HOME/real-x" && gh repo clone x 2>&1)" "ran: repo clone x token=tok-alice-globex" "map via symlink, shell in the real dir"
mv "$map.orig" "$map"

# The token never reaches the shell's environment.
[[ -z ${GH_TOKEN:-} ]] || fail "GH_TOKEN leaked into the calling environment"

# Outside any repository (gh repo clone), nested layouts resolve like includeIf:
# the most specific directory wins, and a default nested in a catch-all keeps its own.
repo=$(t_tmpdir)
cp -a "$REPO"/. "$repo"
t_multi_account "$repo"
git config -f "$repo/examples/profile/identity/oss.conf" identity.github oss-dev
git config -f "$repo/examples/profile/identity/zz-workspace.conf" identity.github ws-dev
REPO=$repo t_install >/dev/null 2>&1 || fail "install with the multi-account registry failed"
export FAKE_GH_LOGINS="alice alice-globex oss-dev ws-dev"
mkdir -p "$W/clients/globex/oss/sub" "$W/misc" "$W/personal/notes" "$W/clients/acme"
assert_eq "$(run "$W/clients/globex/oss/sub" repo clone x)" "ran: repo clone x token=tok-oss-dev" "nested dir beats its parent"
assert_eq "$(run "$W/clients/globex" repo clone x)" "ran: repo clone x token=tok-alice-globex" "parent keeps its account"
assert_eq "$(run "$W/personal/notes" repo clone x)" "ran: repo clone x token=tok-alice" "default nested in a catch-all keeps its own account"
assert_eq "$(run "$W/misc" repo clone x)" "ran: repo clone x token=tok-ws-dev" "catch-all covers the rest"
assert_eq "$(run "$W/clients/acme" repo clone x)" "ran: repo clone x token=none" "identity without a github account passes through"

# A real gh binary in ~/.local/bin is never replaced.
rm -f "$HOME/.local/bin/gh"
cp "$fake/gh" "$HOME/.local/bin/gh"
out=$(t_install 2>&1)
assert_contains "$out" "is a real gh binary" "a real ~/.local/bin/gh must be reported"
cmp -s "$fake/gh" "$HOME/.local/bin/gh" || fail "a real ~/.local/bin/gh was replaced"
echo "gh: ok"
