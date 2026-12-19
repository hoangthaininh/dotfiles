# shellcheck shell=bash
# The engine's version, from git (ADR 0032): the nearest release tag, plus
# "-<n>-g<hash>" when HEAD is past it and "-dirty" with uncommitted changes —
# e.g. v0.1.1, v0.1.1-3-gab12cd3, v0.1.1-dirty. "unknown" outside a clone.
dotfiles_version() {
  git -C "$DOTFILES" describe --tags --match 'v[0-9]*.[0-9]*.[0-9]*' --dirty 2>/dev/null || echo unknown
}

# version_gt <a> <b> — true when version a is newer than b: dot-separated
# numbers with an optional leading v (v0.2.5, 2.53.0, 3.6). Missing fields
# count as 0 (3.6 = 3.6.0). Returns 2 when either is not such a version.
# Pure bash, no `sort -V`: the same on every system (ADR 0039).
version_gt() {
  local i x y re='^[0-9]{1,18}(\.[0-9]{1,18})*$' # 18 digits: bash's 64-bit arithmetic
  local -a a b
  [[ ${1#v} =~ $re && ${2#v} =~ $re ]] || return 2 # the whole string, before any field
  IFS=. read -ra a <<<"${1#v}"
  IFS=. read -ra b <<<"${2#v}"
  for ((i = 0; i < ${#a[@]} || i < ${#b[@]}; i++)); do
    x=${a[i]:-0} y=${b[i]:-0}
    if ((10#$x != 10#$y)); then
      ((10#$x > 10#$y))
      return
    fi
  done
  return 1
}

# version_ge <a> <b> — true when a is b or newer (false, too, when either is not a version).
version_ge() {
  local rc=0
  version_gt "$2" "$1" || rc=$?
  ((rc == 1))
}

# version_max — the newest of the versions on standard input, one per line.
# Lines that are not versions are skipped: one must never become the maximum.
version_max() {
  local v max=''
  while IFS= read -r v; do
    version_ge "$v" 0 || continue
    if [[ -z $max ]] || version_gt "$v" "$max"; then max=$v; fi
  done
  [[ -z $max ]] || printf '%s\n' "$max"
}

# RELEASE_TAG_RE — a release tag name, exactly (ADR 0032).
# shellcheck disable=SC2034  # used by callers
RELEASE_TAG_RE='^v[0-9]+\.[0-9]+\.[0-9]+$'

# verify_release_tag <repo> <tag> <allowed_signers file> — true only for an
# annotated tag that names itself <tag> (a renamed tag object is not a
# release), points to a commit, and carries an SSH signature by a key in the
# file. OpenPGP and X.509 are switched off: for such a signature git would ask
# the user's gpg keyring, and never read the file at all.
verify_release_tag() {
  local repo=$1 tag=$2 signers=$3 obj
  [[ $tag =~ $RELEASE_TAG_RE ]] || return 1
  [[ $(git -C "$repo" cat-file -t "refs/tags/$tag" 2>/dev/null) == tag ]] || return 1
  obj=$(git -C "$repo" cat-file tag "refs/tags/$tag" 2>/dev/null) || return 1
  grep -qx 'type commit' <<<"$obj" || return 1
  grep -qxF "tag $tag" <<<"$obj" || return 1
  grep -qx -- '-----BEGIN SSH SIGNATURE-----' <<<"$obj" || return 1
  git -C "$repo" -c gpg.program=false -c gpg.openpgp.program=false -c gpg.x509.program=false \
    -c gpg.ssh.allowedSignersFile="$signers" verify-tag "refs/tags/$tag" >/dev/null 2>&1
}

# semver_gt <a> <b> — release versions (vX.Y.Z); kept for its callers.
semver_gt() { version_gt "$@"; }
