#!/usr/bin/env bash
# dotfiles update (ADR 0041): fast-forward to the latest release whose tag a
# key in the RUNNING engine's .github/allowed_signers signed, then install and
# check; refuse a development checkout; breaking changes need a yes.
# The origin is this tree, re-signed with a test key that its own
# .github/allowed_signers lists — no test hook: the real trust anchor decides.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

origin=$(t_tmpdir)/origin
mkdir -p "$origin"
git -C "$REPO" ls-files -z --cached --others --exclude-standard \
  | (cd "$REPO" && xargs -0 cp --parents -a -t "$origin")
t_home
export NO_SYSTEMD=1
key=$(t_tmpdir)/release
ssh-keygen -q -t ed25519 -N '' -C t -f "$key"
evil=$(t_tmpdir)/evil
ssh-keygen -q -t ed25519 -N '' -C t -f "$evil"
echo "rel@test.invalid namespaces=\"git\" $(cut -d' ' -f1,2 "$key.pub")" >"$origin/.github/allowed_signers"
g() { git -C "$origin" -c user.name=R -c user.email=rel@test.invalid -c gpg.format=ssh -c user.signingkey="$key.pub" "$@"; }
release() { # release <version> [changelog line] — a signed commit and tag on origin/main
  [[ -z ${2:-} ]] || printf '\n- %s\n' "$2" >>"$origin/CHANGELOG.md"
  echo "$1" >"$origin/.release"
  g add -A
  g -c commit.gpgsign=true commit -q -m "release $1"
  g -c tag.gpgsign=true tag -a "$1" -m "$1"
}
g init -q -b main
release v9.9.8
E=$HOME/engine
git clone -q "$origin" "$E"
(cd "$E" && "$E/install" >/dev/null 2>&1) || fail "install from the clone failed"
up() { "$E/bin/dotfiles" update "$@" 2>&1 </dev/null; }
at() { git -C "$E" describe --tags; }

# --- nothing new -------------------------------------------------------------------------
out=$(up) || fail "update failed: $out"
assert_contains "$out" "Already up to date: v9.9.8" "nothing new"

# --- a new release: verified, fast-forwarded, installed, checked --------------------------
release v9.9.9 "Added: something new"
out=$(up --dry-run) || fail "dry run failed: $out"
assert_contains "$out" "Update: v9.9.8 → v9.9.9 (1 commits" "dry run: the plan"
assert_eq "$(at)" v9.9.8 "dry run: nothing changed"
out=$(up) || true # the doctor's result is its own
assert_contains "$out" "v9.9.9: signature verified" "the release is verified"
assert_eq "$(at)" v9.9.9 "updated"
assert_contains "$out" "==> drift" "install and doctor ran"

# --- a release no known key signed: refused, nothing changes -----------------------------
echo foreign >"$origin/.release" && g add -A && g -c commit.gpgsign=false commit -q -m foreign
g -c tag.gpgsign=true -c user.signingkey="$evil.pub" tag -a v9.9.10 -m v9.9.10
out=$(up) && fail "a release signed by an unknown key was taken"
assert_contains "$out" "release v9.9.10 is NOT signed by a key in .github/allowed_signers" "foreign signature refused"
assert_eq "$(at)" v9.9.9 "nothing changed"
g tag -d v9.9.10 >/dev/null
git -C "$E" tag -d v9.9.10 >/dev/null

# --- breaking changes need a yes -----------------------------------------------------------
release v9.10.0 "**Breaking:** something changed"
out=$(up) && fail "a breaking update ran without a yes"
assert_contains "$out" "breaking changes: read CHANGELOG.md, then run dotfiles update --yes" "breaking: asks for --yes"
assert_eq "$(at)" v9.9.9 "breaking: nothing changed without --yes"
up --yes >/dev/null || true
assert_eq "$(at)" v9.10.0 "breaking: updated with --yes"

# --- a development checkout is refused -------------------------------------------------------
release v9.10.1
echo dirty >>"$E/README.md"
out=$(up) && fail "updated over uncommitted changes"
assert_contains "$out" "uncommitted changes" "dirty: refused"
git -C "$E" checkout -q README.md
git -C "$E" switch -q -c feature
out=$(up) && fail "updated another branch"
assert_contains "$out" "the engine is on feature, not main" "another branch: refused"
git -C "$E" switch -q main
git -C "$E" -c user.name=D -c user.email=d@test.invalid -c commit.gpgsign=false commit -q --allow-empty -m "local work"
out=$(up) && fail "updated over local commits"
assert_contains "$out" "has commits that v9.10.1 does not: a development checkout" "local commits: refused"
assert_eq "$(git -C "$E" log -1 --format=%s)" "local work" "the local commit is untouched"
git -C "$E" reset -q --hard HEAD~1

# --- --edge: main, unreleased, said so -----------------------------------------------------
echo edge >"$origin/.release" && g add -A && g -c commit.gpgsign=false commit -q -m "unreleased work"
out=$(up --edge) || true
assert_contains "$out" "--edge: main is not a release, and is not verified" "edge: said so"
assert_eq "$(git -C "$E" log -1 --format=%s)" "unreleased work" "edge: at origin/main"
echo "update: ok"
