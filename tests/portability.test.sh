#!/usr/bin/env bash
# Portability seams (ADR 0039): engine code calls lib/platform.sh (or a form
# that is the same on GNU and BSD) instead of a tool whose flags differ between
# Linux and macOS. Outside lib/platform.sh none of these may appear.
# The bootstrap is scanned too: it runs on macOS (ADR 0043). Not scanned:
# tools/ and .github/ (maintainers' Linux CI). The tests and their harness ARE
# scanned: the macOS job runs them all (ADR 0043, 0046).
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

# One rule per index: the pattern (bash ERE), why it is not portable, what to use.
PATS=(
  '(^|[^[:alnum:]_-])stat( +-{1,2}[a-zA-Z-]+)* +(-[a-zA-Z]*c|--format|--printf)'
  '(^|[^[:alnum:]_-])date( +-[a-zA-Z]+)* +(-[a-zA-Z]*[dI]|--date|--iso)'
  'getent '
  '(^|[^[:alnum:]_-])flock([^[:alnum:]_-]|$)'
  'sha256sum'
  '(^|[^[:alnum:]_-])sort( +-[a-zA-Z]+)* +(-[a-zA-Z]*V|--version-sort)'
  'find .*-printf'
  '(^|[^[:alnum:]_-])readlink( +-[a-zA-Z]+)* +-[a-zA-Z]*[em]'
  '(^|[^[:alnum:]_-])sed( +-[a-zA-Z]+)* +(-[a-zA-Z]*i|--in-place)([^.a-zA-Z]|$)'
  '(^|[^[:alnum:]_-])(cp|mv|ln) ([^|;&]* )?-[a-zA-Z]*T'
  '(^|[^[:alnum:]_-])timeout '
  '(^|[^[:alnum:]_-])nproc([^[:alnum:]_-]|$)'
  '(^|[^[:alnum:]_-])xargs( +[^ |;&]+)* +(-[a-zA-Z]*r|--no-run-if-empty)'
  '(^|[^[:alnum:]_-])sed .*\\[|]' # a GNU BRE alternation, \| (BSD sed has none: sed -E with |)
  'paste -s'                      # special: the call must end with the operand -, or name a file
  '(^|[^[:alnum:]_-])grep( +-[a-zA-Z]+)* +(-[a-zA-Z]*P|--perl-regexp)'
  '(^|[^[:alnum:]_-])cp ([^|;&]* )?(--parents|-t )'
  '(^|[^[:alnum:]_-])touch( +-[a-zA-Z]+)* +(-[a-zA-Z]*d|--date)'
)
WHYS=('GNU stat (BSD: stat -f)' 'GNU date (BSD: date -j -f)' 'not on macOS' 'util-linux only'
  'GNU coreutils (macOS: shasum -a 256)' 'GNU sort' 'GNU find' 'GNU readlink'
  'GNU sed (BSD needs a suffix)' 'GNU cp/mv/ln (-T)' 'GNU coreutils (not on macOS)' 'GNU coreutils (not on macOS)' 'GNU xargs' 'GNU sed (\| in a basic regex)'
  'BSD paste needs a file operand' 'GNU grep (BSD has no -P)' 'GNU cp' 'GNU touch (BSD: touch -t)')
# shellcheck disable=SC2016  # literal code, shown to the reader
USES=('file_mode, file_owner' 'epoch_format' 'login_shell' 'lock_fd' 'sha256_stdin, or git hash-object'
  'version_gt, version_ge, version_max' 'find … | sed' '(cd -- "$d" && pwd -P)'
  'sed -i.bak, or a temporary file' 'copy_exact, move_into_place' 'a bounded wait in bash (wait -n)' 'getconf _NPROCESSORS_ONLN'
  'a guard on the input' 'sed -E with |' 'paste -sd X -' 'perl, or grep -E' 'tar (t_copy_tree in tests)' 'touch -t CCYYMMDDhhmm')

# scan <file...> — print "file:line: why — use instead" for every violation.
scan() {
  local f n line i code seg q
  for f; do
    n=0
    while IFS= read -r line || [[ -n $line ]]; do
      n=$((n + 1))
      [[ $line =~ ^[[:space:]]*(#|$) ]] && continue # a comment explains; it is not code
      # Said on the line itself (data, or the other system's branch): in tests
      # and the standalone bootstrap only, never in engine code.
      [[ ($f == */tests/*.test.sh || $f == */bootstrap) && $line == *'# portability: '* ]] && continue
      code=${line%%[[:space:]]#*} # nor is a trailing one…
      q=${code//[!\'\"]/}
      ((${#q} % 2 == 0)) || code=$line # …unless that # is inside quotes
      for i in "${!PATS[@]}"; do
        [[ $code =~ ${PATS[i]} ]] || continue
        if [[ ${PATS[i]} == 'paste -s' ]]; then
          [[ $code =~ (paste -s[^|\)]*) ]] # the call, up to a pipe or a closing parenthesis
          seg=${BASH_REMATCH[1]%"${BASH_REMATCH[1]##*[! ]}"}
          [[ $seg == *' -' || ${seg##* } != -* && ${seg% *} == *' -d'?* ]] && continue # - or a file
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
cp -P -p -T -- a b
timeout 5 true
n=$(nproc)
xargs -r echo <f
sed -n 's/\(a\|b\)//p' f
grep -qP 'x' f
cp --parents -a f d
touch -d 2026-01-01 f
EOF
assert_eq "$(scan "$fx" | grep -c .)" "${#PATS[@]}" "the scanner catches each forbidden form once"
cat >"$fx" <<'EOF'
m=$(file_mode f) # not stat -c here: a comment
sed -i.bak 's/a/b/' f
l=$(printf 'a\nb\n' | paste -sd, -)
x=$(printf '%s\n' a b | paste -sd' ' -)
# sort -V in a comment is fine
p=$(paste -s -d, file)
touch -t 202601010000 f
grep -E 'a|b' f
EOF
# A GNU option after another option is still found (stat -L -c hid in lib/env.sh).
# shellcheck disable=SC2016  # literal code for the scanner
printf '%s\n' 'o=$(stat -L -c %u f)' 'd=$(date -u -d @0)' 's=$(sort -u -V f)' 'r=$(readlink -n -e x)' 'sed -E -i "s/a/b/" f' >"$fx.3"
# shellcheck disable=SC2016  # literal code for the scanner
printf '%s\n' 'o=$(stat --dereference -c %u f)' 'xargs -n 1 -r echo <f' 'd=$(date -Is)' "sed -n 's|a|b|;s/\\(x\\|y\\)//p' f" >>"$fx.3"
assert_eq "$(scan "$fx.3" | grep -c .)" 9 "GNU options after other options, long ones, options with values, date -I"
# The data marker works in tests only: in engine code it hides nothing.
# shellcheck disable=SC2016  # literal code for the scanner
printf '%s\n' 'm=$(stat -c %a f) # portability: trying to hide it' >"$fx.4"
assert_eq "$(scan "$fx.4" | grep -c .)" 1 "the marker is not honoured outside tests"
# A " #" inside quotes does not hide the code after it.
printf '%s\n' 'echo " #"; stat -c %a f' >"$fx.2"
assert_eq "$(scan "$fx.2" | grep -c .)" 1 "a # in quotes does not end the code"
assert_eq "$(scan "$fx")" "" "portable forms and comments pass"

mapfile -t files < <(cd "$REPO" && git ls-files bootstrap install doctor restore 'lib/*.sh' '*/module.sh' 'bin/*' 'tmux/bin/*' 'secrets/*.sh' identity/doctor secrets/age-env tests/run tests/helpers.sh \
  | grep -vx 'lib/platform.sh' | sed "s|^|$REPO/|")
# And every test: the macOS job runs them all (Makefile ci-macos), on BSD tools.
for t in "$REPO"/tests/*.test.sh; do [[ $t == */portability.test.sh ]] || files+=("$t"); done # not this file: its fixtures are the forbidden forms
((${#files[@]} > 20)) || fail "the file list looks wrong: ${#files[@]} files"
out=$(scan "${files[@]}")
[[ -z $out ]] || fail "non-portable calls outside lib/platform.sh (ADR 0039):"$'\n'"$out"
echo "portability: ok (${#files[@]} files, ${#PATS[@]} rules)"
