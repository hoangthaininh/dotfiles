#!/usr/bin/env bash
# tools/release (ADR 0032): the version comes from CHANGELOG.md, commits must
# agree with it, the release commit and tag are signed, and the changelog is
# rewritten correctly. Runs in a throwaway repository with a throwaway key.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

HOME=$(t_tmpdir)
export HOME GIT_CONFIG_NOSYSTEM=1 RELEASE_SKIP_REMOTE=1 RELEASE_DATE=2027-01-02
R=$REPO/tools/release
key=$(t_tmpdir)/k
ssh-keygen -q -t ed25519 -N '' -C t -f "$key"
echo "t@test.invalid $(cut -d' ' -f1,2 "$key.pub")" >"$HOME/allowed_signers"

# repo <unreleased body> [commit subject...] — a released $START (default
# v1.2.3; START= for a repository with no release yet), then commits.
repo() {
  local r body=$1 s start=${START-v1.2.3}
  shift
  r=$(t_tmpdir)
  git -C "$r" init -q -b main
  git -C "$r" config user.name T
  git -C "$r" config user.email t@test.invalid
  git -C "$r" config gpg.format ssh
  git -C "$r" config user.signingkey "$key.pub"
  git -C "$r" config gpg.ssh.allowedSignersFile "$HOME/allowed_signers"
  git -C "$r" config commit.gpgsign true
  git -C "$r" config tag.gpgsign true
  if [[ -n $start ]]; then
    printf '# Changelog\n\n## [Unreleased]\n\n%s\n\n## [%s] - 2026-01-01\n\n### Fixed\n\n- Old fix.\n\n[Unreleased]: https://github.com/o/r/compare/%s...HEAD\n[%s]: https://github.com/o/r/releases/tag/%s\n' \
      "$body" "${start#v}" "$start" "${start#v}" "$start" >"$r/CHANGELOG.md"
  else
    printf '# Changelog\n\n## [Unreleased]\n\n%s\n\n[Unreleased]: https://github.com/o/r/commits/main\n' "$body" >"$r/CHANGELOG.md"
  fi
  git -C "$r" add -A
  git -C "$r" commit -q -m "chore: start"
  [[ -z $start ]] || git -C "$r" tag -a "$start" -m "$start"
  for s; do git -C "$r" commit -q --allow-empty -m "$s"; done
  echo "$r"
}
rel() { (cd "$1" && shift && "$R" "$@") 2>&1; }

# --- the three kinds of release -------------------------------------------------------
r=$(repo $'### Fixed\n\n- Fix a thing.' "fix: a thing")
out=$(rel "$r") || fail "patch release failed: $out"
assert_eq "$(git -C "$r" describe --tags)" v1.2.4 "Fixed only → patch"
r=$(repo $'### Added\n\n- A feature.\n\n### Fixed\n\n- A fix.' "feat: a feature" "fix: a fix")
rel "$r" >/dev/null || fail "minor release failed"
assert_eq "$(git -C "$r" describe --tags)" v1.3.0 "Added → minor"
r=$(repo $'### Changed\n\n- **Breaking:** the format changed.\n\n### Upgrading\n\nRun the migration.' "feat!: new format")
r2=$r
out=$(rel "$r") && fail "a feat commit without Added was accepted"
assert_contains "$out" "no '### Added' entry" "feat commit needs Added"
r=$(repo $'### Changed\n\n- **Breaking:** the format changed.\n\n### Upgrading\n\nRun the migration.' "refactor!: new format")
rel "$r" >/dev/null || fail "major release failed"
assert_eq "$(git -C "$r" describe --tags)" v2.0.0 "Breaking → major"
rmajor=$r

# --- 0.y.z, initial development: breaking → minor, everything else → patch ---------------
r=$(START=v0.1.4 repo $'### Added\n\n- A feature.' "feat: a feature")
rel "$r" >/dev/null || fail "0.x feature release failed"
assert_eq "$(git -C "$r" describe --tags)" v0.1.5 "0.x: Added → patch"
r=$(START=v0.1.4 repo $'### Fixed\n\n- A fix.' "fix: x")
rel "$r" >/dev/null || fail "0.x fix release failed"
assert_eq "$(git -C "$r" describe --tags)" v0.1.5 "0.x: Fixed → patch"
r=$(START=v0.1.4 repo $'### Changed\n\n- **Breaking:** new format.\n\n### Upgrading\n\nMigrate.' "refactor!: new format")
rel "$r" >/dev/null || fail "0.x breaking release failed"
assert_eq "$(git -C "$r" describe --tags)" v0.2.0 "0.x: Breaking → minor, never 1.0.0"

# --- the first release, and leaving 0.y.z on purpose -------------------------------------
r=$(START='' repo $'### Added\n\n- Everything.' "feat: everything" "feat!: a break before any release")
out=$(rel "$r") || fail "first release failed: $out"
assert_eq "$(git -C "$r" describe --tags)" v0.1.0 "no tag yet → 0.1.0"
assert_contains "$(cat "$r/CHANGELOG.md")" "[0.1.0]: https://github.com/o/r/releases/tag/v0.1.0" "first release links to its tag"
assert_contains "$(cat "$r/CHANGELOG.md")" "[Unreleased]: https://github.com/o/r/compare/v0.1.0...HEAD" "Unreleased compares from the first tag"
r=$(START=v0.3.2 repo $'### Changed\n\n- Declare the contract stable.' "docs: stable")
rel "$r" --to 1.0.0 >/dev/null || fail "--to 1.0.0 failed"
assert_eq "$(git -C "$r" describe --tags)" v1.0.0 "1.0.0 only by choice"
r=$(START=v0.3.2 repo $'### Fixed\n\n- A fix.' "fix: x")
out=$(rel "$r" --to 0.3.1) && fail "--to accepted an older version"
assert_contains "$out" "is not newer than v0.3.2" "--to refuses going back"

# --- what the release looks like ---------------------------------------------------
r=$rmajor
cl=$(cat "$r/CHANGELOG.md")
assert_contains "$cl" $'## [Unreleased]\n\n## [2.0.0] - 2027-01-02\n\n### Changed' "a dated section under an empty Unreleased"
assert_contains "$cl" "[Unreleased]: https://github.com/o/r/compare/v2.0.0...HEAD" "Unreleased link moves on"
assert_contains "$cl" "[2.0.0]: https://github.com/o/r/compare/v1.2.3...v2.0.0" "a compare link for the release"
assert_eq "$(git -C "$r" log -1 --format=%s)" "chore(release): v2.0.0" "release commit subject"
git -C "$r" verify-commit HEAD 2>/dev/null || fail "release commit not signed"
git -C "$r" verify-tag v2.0.0 2>/dev/null || fail "release tag not signed"
assert_eq "$(git -C "$r" cat-file -t v2.0.0)" tag "the tag is annotated"
assert_contains "$(git -C "$r" tag -l --format='%(contents)' v2.0.0)" "Run the migration." "tag message carries the notes"
(cd "$r" && RELEASE_MAIN_REF=main "$R" --check-tag v2.0.0) >/dev/null || fail "--check-tag rejected a good release"

# --- refusals -----------------------------------------------------------------------
refuse() { # refuse <message> <repo> [args...]
  local msg=$1 r=$2 out
  shift 2
  out=$(rel "$r" "$@") && fail "release accepted: $msg"
  assert_contains "$out" "$msg" "refusal"
}
refuse "needs an '### Upgrading' subsection" "$(repo $'### Changed\n\n- **Breaking:** gone.' "refactor!: x")"
refuse "no '- **Breaking:**' entry" "$(repo $'### Fixed\n\n- A fix.' "fix: x" $'refactor: y\n\nBREAKING CHANGE: z')"
refuse "nothing to release" "$(repo '' "fix: x")"
r=$(repo $'### Fixed\n\n- A fix.' "fix: x")
echo dirt >"$r/x"
refuse "uncommitted changes" "$r"
rm -f "$r/x"
git -C "$r" switch -q -c topic
refuse "not on main" "$r"
git -C "$r" switch -q main
git -C "$r" config --unset tag.gpgsign
refuse "the tag is not signed" "$r"
[[ -z $(git -C "$r" tag -l v1.2.4) ]] || fail "an unsigned tag was left behind"
(cd "$r" && RELEASE_MAIN_REF=main "$R" --check-tag v9.9.9) >/dev/null 2>&1 && fail "--check-tag accepted an unknown tag"

# --- --dry-run changes nothing ---------------------------------------------------------
r=$(repo $'### Fixed\n\n- A fix.' "fix: x")
before=$(git -C "$r" rev-parse HEAD)
out=$(rel "$r" --dry-run) || fail "dry run failed"
assert_contains "$out" "v1.2.3 → v1.2.4 (patch)" "dry run shows the next version"
assert_eq "$(git -C "$r" rev-parse HEAD)" "$before" "dry run made a commit"
[[ -z $(git -C "$r" status --porcelain) && -z $(git -C "$r" tag -l v1.2.4) ]] || fail "dry run changed the repository"
# --- the version the engine reports (lib/version.sh) -------------------------------------
# shellcheck source=../lib/version.sh
source "$REPO/lib/version.sh"
DOTFILES=$r
assert_eq "$(dotfiles_version)" v1.2.3-1-g"$(git -C "$r" rev-parse --short HEAD)" "version past a tag"
git -C "$r" tag -a v1.2.4 -m v1.2.4 2>/dev/null || git -C "$r" -c tag.gpgsign=false tag -a v1.2.4 -m v1.2.4
assert_eq "$(dotfiles_version)" v1.2.4 "version on a tag"
echo x >>"$r/CHANGELOG.md" # describe --dirty counts tracked files only
assert_eq "$(dotfiles_version)" v1.2.4-dirty "uncommitted changes show"
DOTFILES=$(t_tmpdir)
assert_eq "$(dotfiles_version)" unknown "outside a clone"
semver_gt v2.0.10 v2.0.9 || fail "2.0.10 is newer than 2.0.9 (not a string compare)"
semver_gt v3.0.0 v2.9.9 || fail "3.0.0 is newer than 2.9.9"
! semver_gt v2.0.1 v2.0.1 || fail "a version is not newer than itself"
! semver_gt v1.9.9 v2.0.0 || fail "1.9.9 is not newer than 2.0.0"
assert_eq "$("$REPO/install" --version)" "$(DOTFILES=$REPO dotfiles_version)" "./install --version"
# --- publish: one atomic push of main and the tag --------------------------------------
r=$(repo $'### Fixed\n\n- A fix.' "fix: x")
origin=$(t_tmpdir)
git init -q --bare "$origin"
git -C "$r" remote add origin "$origin"
git -C "$r" push -q origin main v1.2.3 2>/dev/null
out=$(rel "$r" --publish) && fail "--publish accepted a HEAD that is not a release"
assert_contains "$out" "not a release tag" "publish needs a prepared release"
rel "$r" >/dev/null || fail "prepare before publish failed"
out=$(rel "$r" --publish) || fail "publish failed: $out"
assert_eq "$(git -C "$origin" rev-parse main)" "$(git -C "$r" rev-parse main)" "main pushed"
assert_eq "$(git -C "$origin" rev-parse "v1.2.4^{commit}")" "$(git -C "$r" rev-parse HEAD)" "tag pushed with it"
: "$r2"
# --- a number is never reused (ADR 0044) ----------------------------------------------------
r=$(repo $'### Fixed\n\n- A fix.')
(cd "$r" && "$R") >/dev/null 2>&1 || fail "prepare failed"
assert_eq "$(git -C "$r" describe --tags)" v1.2.4 "the candidate is v1.2.4"
out=$(cd "$r" && "$R" --abandon "acceptance failed" 2>&1) || fail "abandon failed: $out"
assert_contains "$out" "v1.2.4 abandoned" "abandoned, said"
git -C "$r" rev-parse -q --verify refs/tags/v1.2.4 >/dev/null && fail "the abandoned tag is still there"
assert_eq "$(git -C "$r" log -1 --format=%s)" "chore(release): v1.2.4 abandoned — acceptance failed" "the record is committed"
git -C "$r" verify-commit HEAD 2>/dev/null || fail "the record commit is not signed"
grep -qx 'v1.2.4 2027-01-02 acceptance failed' "$r/.github/release-skipped" || fail "the number is not recorded"
if grep -q '^## \[1.2.4\]' "$r/CHANGELOG.md"; then fail "the changelog still holds the abandoned release"; fi
out=$(cd "$r" && "$R" 2>&1) || fail "the next prepare failed: $out"
assert_contains "$out" "v1.2.3 → v1.2.5 (patch, after an abandoned number)" "the next release skips the number"
assert_eq "$(git -C "$r" describe --tags)" v1.2.5 "released as v1.2.5"
out=$(cd "$r" && "$R" --abandon "" 2>&1) && fail "abandon without a reason was accepted"
assert_contains "$out" "needs a reason" "a reason is required"
git -C "$r" commit -q --allow-empty -m "fix: after"
out=$(cd "$r" && "$R" --abandon "x" 2>&1) && fail "abandoned something that is not a candidate"
assert_contains "$out" "HEAD is not a release candidate" "only a candidate at HEAD"
r=$(repo $'### Fixed\n\n- A fix.')
mkdir -p "$r/.github" && printf 'v1.3.0 2027-01-01 test\n' >"$r/.github/release-skipped" && git -C "$r" add -A && git -C "$r" commit -q -m "chore: skip"
out=$(cd "$r" && "$R" --to 1.3.0 2>&1) && fail "--to an abandoned number was accepted"
assert_contains "$out" "v1.3.0 was abandoned" "--to cannot reuse a number"
echo "release: ok"
