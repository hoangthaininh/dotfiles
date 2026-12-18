# shellcheck shell=bash
# The engine's version, from git (ADR 0032): the nearest release tag, plus
# "-<n>-g<hash>" when HEAD is past it and "-dirty" with uncommitted changes —
# e.g. v0.1.1, v0.1.1-3-gab12cd3, v0.1.1-dirty. "unknown" outside a clone.
dotfiles_version() {
  git -C "$DOTFILES" describe --tags --match 'v[0-9]*.[0-9]*.[0-9]*' --dirty 2>/dev/null || echo unknown
}

# semver_gt <a> <b> — true when release version a (vX.Y.Z) is newer than b.
semver_gt() {
  local a=${1#v} b=${2#v}
  [[ $a != "$b" && $(printf '%s\n%s\n' "$a" "$b" | sort -V | tail -n1) == "$a" ]]
}
