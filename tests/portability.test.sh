#!/usr/bin/env bash
# Portability seams (ADR 0039): engine code calls lib/platform.sh (or a form
# that is the same on GNU and BSD) instead of a tool whose flags differ between
# Linux and macOS. Outside lib/platform.sh none of these may appear.
# Not scanned: bootstrap (it runs before the engine exists, on a bare system:
# its own start is Phase 4's), tools/ and .github/ (maintainers' Linux CI),
# tests/.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

# One rule per index: the pattern (bash ERE), why it is not portable, what to use.
PATS=(
  'stat -c'
  'date -d'
  'getent '
  '(^|[^[:alnum:]_-])flock([^[:alnum:]_-]|$)'
  'sha256sum'
  'sort -V'
  'find .*-printf'
  'readlink -m'
  'sed -i([^.]|$)'
  'paste -s' # special: the call must end with the operand -
)
WHYS=('GNU stat (BSD: stat -f)' 'GNU date (BSD: date -j -f)' 'not on macOS' 'util-linux only'
  'GNU coreutils (macOS: shasum -a 256)' 'GNU sort' 'GNU find' 'GNU readlink'
  'GNU sed (BSD needs a suffix)' 'BSD paste needs a file operand')
# shellcheck disable=SC2016  # literal code, shown to the reader
USES=('file_mode, file_owner' 'epoch_format' 'login_shell' 'lock_fd' 'sha256_stdin, or git hash-object'
  'version_gt, version_ge, version_max' 'find … | sed' '(cd -- "$d" && pwd -P)'
  'sed -i.bak, or a temporary file' 'paste -sd X -')

# scan <file...> — print "file:line: why — use instead" for every violation.
scan() {
  local f n line i code seg
  for f; do
    n=0
    while IFS= read -r line || [[ -n $line ]]; do
      n=$((n + 1))
      [[ $line =~ ^[[:space:]]*(#|$) ]] && continue # a comment explains; it is not code
      code=${line%%[[:space:]]#*}                   # nor is a trailing one
      for i in "${!PATS[@]}"; do
        [[ $code =~ ${PATS[i]} ]] || continue
        if [[ ${PATS[i]} == 'paste -s' ]]; then
          [[ $code =~ (paste -s[^|\)]*) ]] # the call, up to a pipe or a closing parenthesis
          seg=${BASH_REMATCH[1]%"${BASH_REMATCH[1]##*[! ]}"}
          [[ $seg == *' -' ]] && continue
        fi
        echo "${f#"$REPO"/}:$n: ${WHYS[i]} — use ${USES[i]}"
      done
    done <"$f"
  done
}

# The scanner itself: every rule catches its pattern, and the portable forms pass.
fx=$(t_tmpdir)/fixture.sh
cat >"$fx" <<'EOF'
m=$(stat -c %a f)
d=$(date -d @0 +%F)
s=$(getent passwd me)
flock -x 9
h=$(sha256sum <f)
v=$(sort -V <f)
find . -printf '%f\n'
p=$(readlink -m x)
sed -i 's/a/b/' f
l=$(printf 'a\nb\n' | paste -sd,)
EOF
assert_eq "$(scan "$fx" | wc -l)" "${#PATS[@]}" "the scanner catches each forbidden form once"
cat >"$fx" <<'EOF'
m=$(file_mode f) # not stat -c here: a comment
sed -i.bak 's/a/b/' f
l=$(printf 'a\nb\n' | paste -sd, -)
x=$(printf '%s\n' a b | paste -sd' ' -)
# sort -V in a comment is fine
EOF
assert_eq "$(scan "$fx")" "" "portable forms and comments pass"

mapfile -t files < <(cd "$REPO" && git ls-files install doctor restore 'lib/*.sh' '*/module.sh' 'bin/*' 'tmux/bin/*' 'secrets/*.sh' \
  | grep -vx 'lib/platform.sh' | sed "s|^|$REPO/|")
((${#files[@]} > 20)) || fail "the file list looks wrong: ${#files[@]} files"
out=$(scan "${files[@]}")
[[ -z $out ]] || fail "non-portable calls outside lib/platform.sh (ADR 0039):"$'\n'"$out"
echo "portability: ok (${#files[@]} files, ${#PATS[@]} rules)"
