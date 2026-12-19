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
  local i x y re='^[0-9]+(\.[0-9]+)*$'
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
version_max() {
  local v max=''
  while IFS= read -r v; do
    [[ -n $v ]] || continue
    if [[ -z $max ]] || version_gt "$v" "$max"; then max=$v; fi
  done
  [[ -z $max ]] || printf '%s\n' "$max"
}

# semver_gt <a> <b> — release versions (vX.Y.Z); kept for its callers.
semver_gt() { version_gt "$@"; }
